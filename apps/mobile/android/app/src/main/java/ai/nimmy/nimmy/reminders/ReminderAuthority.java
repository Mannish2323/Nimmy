package ai.nimmy.nimmy.reminders;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Durable reminder admission, independent of Android delivery APIs.
 *
 * The store contains digests, scheduling times and revision identifiers only.
 * An accepted schedule survives an owner suspension, but its old delivery
 * epoch does not. Restoration must match that native acceptance exactly; a
 * stale application database row can never recreate a cancelled schedule.
 */
public final class ReminderAuthority {
    public interface Store {
        State read();
        boolean write(State state);
    }

    public static final class Entry {
        public final String ownerKey;
        public final String reminderKey;
        public final String epoch;
        public final String revision;
        public final long triggerAtMillis;

        public Entry(String ownerKey, String reminderKey, String epoch,
                     String revision, long triggerAtMillis) {
            requireDigest(ownerKey);
            requireDigest(reminderKey);
            requireToken(epoch);
            requireToken(revision);
            if (triggerAtMillis <= 0) throw new IllegalArgumentException("Invalid reminder time");
            this.ownerKey = ownerKey;
            this.reminderKey = reminderKey;
            this.epoch = epoch;
            this.revision = revision;
            this.triggerAtMillis = triggerAtMillis;
        }

        public String key() { return ownerKey + ":" + reminderKey; }

        /** Extras do not identify a PendingIntent. Every delivery lease has a URI. */
        public String identity() {
            return "nimmy-reminder://v2/" + ownerKey + "/" + reminderKey + "/" + epoch + "/" + revision;
        }

        public String notificationTag() {
            return "nimmy-reminder:" + key() + ":" + epoch + ":" + revision;
        }
    }

    public static final class State {
        public final String ownerKey;
        public final String epoch;
        public final Map<String, Entry> accepted;

        public State(String ownerKey, String epoch, Map<String, Entry> accepted) {
            if (ownerKey.isEmpty() != epoch.isEmpty()) throw new IllegalArgumentException("Incomplete owner lease");
            if (!ownerKey.isEmpty()) {
                requireDigest(ownerKey);
                requireToken(epoch);
            }
            Map<String, Entry> copy = new LinkedHashMap<>();
            for (Map.Entry<String, Entry> item : accepted.entrySet()) {
                if (!item.getKey().equals(item.getValue().key())) throw new IllegalArgumentException("Invalid reminder key");
                copy.put(item.getKey(), item.getValue());
            }
            this.ownerKey = ownerKey;
            this.epoch = epoch;
            this.accepted = Collections.unmodifiableMap(copy);
        }

        public static State empty() { return new State("", "", Collections.emptyMap()); }
    }

    public static final class Binding {
        public final String epoch;
        public final List<Entry> previous;
        private Binding(String epoch, List<Entry> previous) {
            this.epoch = epoch;
            this.previous = Collections.unmodifiableList(previous);
        }
    }

    public static final class Registration {
        public final Entry entry;
        public final Entry previous;
        private Registration(Entry entry, Entry previous) {
            this.entry = entry;
            this.previous = previous;
        }
    }

    private final Store store;
    // A failed durable write cannot leave this process in a default-permit state.
    private boolean blocked;

    public ReminderAuthority(Store store) { this.store = store; }

    public synchronized Binding activate(String ownerId) {
        String ownerKey = digest(ownerId);
        State previous = read();
        blocked = true;
        String epoch = UUID.randomUUID().toString();
        commit(new State(ownerKey, epoch, previous.accepted));
        blocked = false;
        return new Binding(epoch, new ArrayList<>(previous.accepted.values()));
    }

    public synchronized boolean isCurrent(String ownerId, String epoch) {
        if (blocked) return false;
        State state = read();
        return matches(state, digest(ownerId), epoch);
    }

    public synchronized List<Entry> entries() {
        return new ArrayList<>(read().accepted.values());
    }

    public synchronized boolean isInactive() { return read().ownerKey.isEmpty(); }

    /** Null means this is an old lease; callers must not cancel another owner's artifacts. */
    public synchronized List<Entry> deactivate(String ownerId, String epoch) {
        State state = read();
        if (!matches(state, digest(ownerId), epoch)) return null;
        blocked = true;
        commit(new State("", "", state.accepted));
        return new ArrayList<>(state.accepted.values());
    }

    public synchronized Registration register(String ownerId, String epoch,
                                               String reminderId, long triggerAtMillis,
                                               long now, boolean restoreOnly) {
        String ownerKey = digest(ownerId);
        State state = requireCurrent(ownerKey, epoch);
        if (triggerAtMillis <= now) throw new IllegalArgumentException("Reminder time is no longer in the future");
        String reminderKey = digest(reminderId);
        String key = ownerKey + ":" + reminderKey;
        Entry previous = state.accepted.get(key);
        if (restoreOnly && (previous == null || previous.triggerAtMillis != triggerAtMillis)) {
            return null;
        }
        Entry entry = new Entry(ownerKey, reminderKey, epoch, UUID.randomUUID().toString(), triggerAtMillis);
        Map<String, Entry> accepted = new LinkedHashMap<>(state.accepted);
        accepted.put(key, entry);
        commit(new State(state.ownerKey, state.epoch, accepted));
        return new Registration(entry, previous);
    }

    /** Cancellation removes native acceptance before an OS cancellation is attempted. */
    public synchronized Entry cancel(String ownerId, String epoch, String reminderId) {
        String ownerKey = digest(ownerId);
        State state = requireCurrent(ownerKey, epoch);
        String key = ownerKey + ":" + digest(reminderId);
        Entry previous = state.accepted.get(key);
        if (previous == null) return null;
        Map<String, Entry> accepted = new LinkedHashMap<>(state.accepted);
        accepted.remove(key);
        commit(new State(state.ownerKey, state.epoch, accepted));
        return previous;
    }

    /**
     * The Android adapter holds its shared lock through this call and notify().
     * A consumed revision cannot deliver again, even after process recreation.
     */
    public synchronized Entry consume(String ownerKey, String epoch, String reminderKey,
                                      String revision, long triggerAtMillis, long now) {
        if (blocked) return null;
        State state = read();
        if (!matches(state, ownerKey, epoch)) return null;
        Entry entry = state.accepted.get(ownerKey + ":" + reminderKey);
        if (entry == null || !entry.epoch.equals(epoch) ||
            !entry.revision.equals(revision) || entry.triggerAtMillis != triggerAtMillis ||
            now < triggerAtMillis) return null;
        Map<String, Entry> accepted = new LinkedHashMap<>(state.accepted);
        accepted.remove(entry.key());
        commit(new State(state.ownerKey, state.epoch, accepted));
        return entry;
    }

    private State requireCurrent(String ownerKey, String epoch) {
        State state = read();
        if (blocked || !matches(state, ownerKey, epoch)) throw new IllegalStateException("Reminder owner lease is closed");
        return state;
    }

    private static boolean matches(State state, String ownerKey, String epoch) {
        return !state.ownerKey.isEmpty() && state.ownerKey.equals(ownerKey) && state.epoch.equals(epoch);
    }

    private State read() {
        try {
            State state = store.read();
            return state == null ? State.empty() : state;
        } catch (RuntimeException error) {
            blocked = true;
            throw new IllegalStateException("Reminder registry could not be read");
        }
    }

    private void commit(State state) {
        try {
            if (store.write(state)) return;
        } catch (RuntimeException ignored) {
            // The caller receives the same safe failure for failed writes.
        }
        blocked = true;
        throw new IllegalStateException("Reminder registry could not be persisted");
    }

    public static String digest(String value) {
        if (value == null || value.isEmpty() || value.length() > 512) {
            throw new IllegalArgumentException("Invalid reminder identity");
        }
        try {
            byte[] bytes = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder result = new StringBuilder(64);
            for (byte item : bytes) result.append(String.format(java.util.Locale.ROOT, "%02x", item & 0xff));
            return result.toString();
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException("Reminder identity hashing is unavailable");
        }
    }

    private static void requireDigest(String value) {
        if (value == null || !value.matches("[0-9a-f]{64}")) throw new IllegalArgumentException("Invalid reminder digest");
    }

    private static void requireToken(String value) {
        if (value == null || !value.matches("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")) {
            throw new IllegalArgumentException("Invalid reminder revision");
        }
    }
}
