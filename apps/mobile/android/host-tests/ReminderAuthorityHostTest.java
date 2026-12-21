import ai.nimmy.nimmy.reminders.ReminderAuthority;
import ai.nimmy.nimmy.reminders.ReminderAuthority.Binding;
import ai.nimmy.nimmy.reminders.ReminderAuthority.Entry;
import ai.nimmy.nimmy.reminders.ReminderAuthority.Registration;
import ai.nimmy.nimmy.reminders.ReminderAuthority.State;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/** Executes the production authority with durable, copied in-memory storage. */
public final class ReminderAuthorityHostTest {
    private static final String OWNER_A = "fixture-owner-a";
    private static final String OWNER_B = "fixture-owner-b";
    private static final String REMINDER = "fixture-reminder";
    private static final long NOW = 1_800_000_000_000L;
    private static final long DUE = NOW + 60_000L;
    private static final String OTHER_TOKEN = "00000000-0000-4000-8000-000000000000";
    private static int cases;
    private static int checks;
    private static int failures;

    private ReminderAuthorityHostTest() {}

    public static void main(String[] args) throws Exception {
        run("stable digests and complete delivery identity", ReminderAuthorityHostTest::testIdentity);
        run("reconstructed runtime delivery and durable consumption", ReminderAuthorityHostTest::testReconstructedDelivery);
        run("durable revocation rejects the old epoch", ReminderAuthorityHostTest::testRevocation);
        run("inactive cleanup retry cannot target a newly bound owner", ReminderAuthorityHostTest::testInactiveCleanupGate);
        run("same reminder ID remains owner scoped", ReminderAuthorityHostTest::testOwnerIsolation);
        run("A1 to B to A2 rejects stale cleanup", ReminderAuthorityHostTest::testStaleCleanup);
        run("invalid, early and stale broadcasts cannot consume", ReminderAuthorityHostTest::testInvalidBroadcasts);
        run("rescheduling replaces the delivery revision", ReminderAuthorityHostTest::testReschedule);
        run("restoration requires exact native acceptance", ReminderAuthorityHostTest::testRestoreAcceptance);
        run("cancelled acceptance cannot be restored from stale app data", ReminderAuthorityHostTest::testCancelledRestore);
        run("failed writes block the current runtime", ReminderAuthorityHostTest::testWriteFailures);
        run("failed reads cannot become default permission", ReminderAuthorityHostTest::testReadFailure);
        run("published state and snapshots cannot mutate the registry", ReminderAuthorityHostTest::testImmutableState);
        run("closed leases and non-future schedules are rejected", ReminderAuthorityHostTest::testRegistrationAdmission);
        run("late scheduling after an owner switch is rejected", ReminderAuthorityHostTest::testLateRegistration);
        run("concurrent delivery consumes a revision once", ReminderAuthorityHostTest::testConcurrentConsume);
        if (failures != 0) {
            throw new AssertionError("FAIL " + failures + " of " + cases + " reminder authority cases");
        }
        System.out.println("PASS " + cases + " reminder authority cases; " + checks + " assertions.");
        System.out.println("Production Java registry tested with an in-memory durable Store; no Android delivery APIs executed.");
        System.out.println("NOT VERIFIED: AlarmManager, PendingIntent, notification display/removal, process kill, reboot, Doze or device permissions.");
    }

    private static void testIdentity() {
        check(ReminderAuthority.digest("abc").equals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), "SHA-256 known vector");
        Fixture fixture = new Fixture();
        Entry first = fixture.register(REMINDER, DUE);
        Entry copied = copy(first);
        String expected = "nimmy-reminder://v2/" + ReminderAuthority.digest(OWNER_A) + "/"
                + ReminderAuthority.digest(REMINDER) + "/" + fixture.epoch + "/" + first.revision;
        check(first.identity().equals(expected), "URI binds owner, reminder, epoch and revision");
        check(copied.identity().equals(first.identity()), "Serialized fields reconstruct the same URI");
        check(!first.identity().contains(OWNER_A) && !first.identity().contains(REMINDER), "URI contains digests, not raw identities");
        check(first.notificationTag().contains(first.ownerKey) && first.notificationTag().contains(first.epoch)
                && first.notificationTag().contains(first.revision), "Notification tag scopes cleanup to a delivery lease");
        Entry replacement = fixture.register(REMINDER, DUE);
        check(!first.identity().equals(replacement.identity()), "New revision has a distinct PendingIntent identity");
        check(!first.notificationTag().equals(replacement.notificationTag()), "Old notification cleanup cannot identify replacement");
    }

    private static void testReconstructedDelivery() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        ReminderAuthority restarted = new ReminderAuthority(fixture.store);
        check(restarted.isCurrent(OWNER_A, fixture.epoch), "Active lease survives reconstruction");
        check(consume(restarted, entry, DUE) != null, "Accepted current-owner registration delivers after reconstruction");
        check(consume(restarted, entry, DUE + 1) == null, "Consumed revision cannot replay");
        ReminderAuthority restartedAgain = new ReminderAuthority(fixture.store);
        check(consume(restartedAgain, entry, DUE + 1) == null, "Consumption persists across another reconstruction");
        check(restartedAgain.register(OWNER_A, fixture.epoch, REMINDER, DUE, NOW, true) == null,
                "A consumed registration cannot be recreated by a stale scheduled flag");
    }

    private static void testRevocation() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        List<Entry> cleanup = fixture.authority.deactivate(OWNER_A, fixture.epoch);
        check(cleanup != null && cleanup.size() == 1 && cleanup.get(0).identity().equals(entry.identity()), "Revocation returns original cleanup identity");
        ReminderAuthority restarted = new ReminderAuthority(fixture.store);
        check(!restarted.isCurrent(OWNER_A, fixture.epoch), "Durable inactive lease survives reconstruction");
        check(consume(restarted, entry, DUE) == null, "Revoked delivery remains rejected after reconstruction");
        expect(IllegalStateException.class, () -> restarted.register(OWNER_A, fixture.epoch, REMINDER, DUE, NOW, false), "Revoked lease cannot register");
        check(restarted.deactivate(OWNER_A, fixture.epoch) == null, "Repeated old cleanup is harmless");
    }

    private static void testOwnerIsolation() {
        Fixture fixture = new Fixture();
        Entry a = fixture.register(REMINDER, DUE);
        Binding bLease = fixture.authority.activate(OWNER_B);
        Entry b = fixture.authority.register(OWNER_B, bLease.epoch, REMINDER, DUE, NOW, false).entry;
        check(!a.ownerKey.equals(b.ownerKey) && !a.identity().equals(b.identity()), "Identical record IDs cannot collide across owners");
        check(fixture.authority.entries().size() == 2, "Acceptances remain independently owner keyed");
        check(consume(fixture.authority, a, DUE) == null, "Previous owner cannot deliver in B's session");
        check(fixture.authority.consume(a.ownerKey, bLease.epoch, a.reminderKey, b.revision, DUE, DUE) == null,
                "Mixing an old owner with the current epoch cannot deliver");
        check(consume(fixture.authority, b, DUE) != null, "Current owner retains delivery");
    }

    private static void testInactiveCleanupGate() {
        MemoryStore store = new MemoryStore();
        ReminderAuthority authority = new ReminderAuthority(store);
        check(authority.isInactive(), "Empty durable registry permits inactive cleanup retry");
        Binding first = authority.activate(OWNER_A);
        check(!authority.isInactive(), "Active owner prevents unscoped cleanup retry");
        authority.deactivate(OWNER_A, first.epoch);
        check(authority.isInactive(), "Successful revocation enables incomplete OS cleanup retry");
        ReminderAuthority restarted = new ReminderAuthority(store);
        check(restarted.isInactive(), "Inactive retry state survives reconstruction");
        Binding second = restarted.activate(OWNER_B);
        check(restarted.deactivate(OWNER_A, first.epoch) == null, "Late A cleanup receives no B artifacts");
        check(!restarted.isInactive() && restarted.isCurrent(OWNER_B, second.epoch), "Inactive retry gate closes when B binds");
        store.failReads = true;
        expect(IllegalStateException.class, restarted::isInactive, "Read failure cannot be mistaken for an inactive registry");
    }

    private static void testStaleCleanup() {
        Fixture fixture = new Fixture();
        Entry a1 = fixture.register(REMINDER, DUE);
        Binding bLease = fixture.authority.activate(OWNER_B);
        Entry b = fixture.authority.register(OWNER_B, bLease.epoch, REMINDER, DUE, NOW, false).entry;
        int writes = fixture.store.writes;
        check(fixture.authority.deactivate(OWNER_A, fixture.epoch) == null, "A1 cleanup cannot close B");
        expect(IllegalStateException.class, () -> fixture.authority.cancel(OWNER_A, fixture.epoch, REMINDER), "A1 cancellation cannot touch B");
        check(fixture.store.writes == writes && fixture.authority.isCurrent(OWNER_B, bLease.epoch), "Stale cleanup makes no durable change");

        Binding a2Lease = fixture.authority.activate(OWNER_A);
        Entry a2 = fixture.authority.register(OWNER_A, a2Lease.epoch, REMINDER, DUE, NOW, true).entry;
        check(!a2.epoch.equals(a1.epoch), "Returning owner receives a new epoch");
        check(!a2.revision.equals(a1.revision) && !a2.identity().equals(a1.identity()), "Restored lease is distinct from A1");
        check(fixture.authority.deactivate(OWNER_A, fixture.epoch) == null, "A1 cleanup cannot close A2");
        check(fixture.authority.deactivate(OWNER_B, bLease.epoch) == null, "B cleanup cannot close A2");
        check(consume(fixture.authority, a1, DUE) == null && consume(fixture.authority, b, DUE) == null, "Old A and B broadcasts stay revoked");
        check(consume(fixture.authority, a2, DUE) != null, "A2 remains deliverable");
    }

    private static void testInvalidBroadcasts() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        ReminderAuthority authority = fixture.authority;
        int writes = fixture.store.writes;
        check(authority.consume(ReminderAuthority.digest(OWNER_B), entry.epoch, entry.reminderKey, entry.revision, DUE, DUE) == null, "Wrong owner denied");
        check(authority.consume(entry.ownerKey, OTHER_TOKEN, entry.reminderKey, entry.revision, DUE, DUE) == null, "Wrong epoch denied");
        check(authority.consume(entry.ownerKey, entry.epoch, entry.reminderKey, OTHER_TOKEN, DUE, DUE) == null, "Wrong revision denied");
        check(authority.consume(entry.ownerKey, entry.epoch, entry.reminderKey, entry.revision, DUE + 1, DUE + 1) == null, "Wrong trigger time denied");
        check(consume(authority, entry, DUE - 1) == null, "Early delivery denied");
        check(authority.consume(entry.ownerKey, entry.epoch, ReminderAuthority.digest("unregistered"), entry.revision, DUE, DUE) == null, "Unregistered reminder denied");
        check(authority.consume("", "", "", "", 0, DUE) == null, "Legacy unscoped payload denied");
        check(authority.consume(null, null, null, null, DUE, DUE) == null, "Missing payload fields denied");
        check(fixture.store.writes == writes, "Rejected broadcasts do not consume valid acceptance");
        check(consume(authority, entry, DUE) != null, "Valid delivery remains after rejected broadcasts");
    }

    private static void testReschedule() {
        Fixture fixture = new Fixture();
        Entry old = fixture.register(REMINDER, DUE);
        long newTime = DUE + 90_000L;
        Registration replacement = fixture.authority.register(OWNER_A, fixture.epoch, REMINDER, newTime, NOW, false);
        check(replacement.previous != null && replacement.previous.identity().equals(old.identity()), "Reschedule returns only the replaced delivery lease");
        check(consume(fixture.authority, old, newTime) == null, "Old revision cannot fire after reschedule");
        check(fixture.authority.register(OWNER_A, fixture.epoch, REMINDER, DUE, NOW, true) == null,
                "Stale Hive time cannot restore over a newly accepted time");
        check(consume(fixture.authority, replacement.entry, newTime) != null, "New accepted time delivers");
    }

    private static void testRestoreAcceptance() {
        Fixture fixture = new Fixture();
        int writes = fixture.store.writes;
        check(fixture.authority.register(OWNER_A, fixture.epoch, REMINDER, DUE, NOW, true) == null, "App flag alone cannot create native acceptance");
        check(fixture.store.writes == writes, "Rejected restore does not write");
        Entry old = fixture.register(REMINDER, DUE);
        fixture.authority.deactivate(OWNER_A, fixture.epoch);
        ReminderAuthority restarted = new ReminderAuthority(fixture.store);
        Binding rebound = restarted.activate(OWNER_A);
        check(restarted.register(OWNER_A, rebound.epoch, REMINDER, DUE + 1, NOW, true) == null, "Restoration must match native accepted time exactly");
        Registration restored = restarted.register(OWNER_A, rebound.epoch, REMINDER, DUE, NOW, true);
        check(restored != null && restored.previous != null, "Accepted schedule may restore in a new active session");
        check(!old.identity().equals(restored.entry.identity()), "Restore creates a new delivery identity");
        check(consume(restarted, old, DUE) == null, "Restoration does not reactivate the old broadcast");
        check(consume(restarted, restored.entry, DUE) != null, "Exact restored lease delivers");
    }

    private static void testCancelledRestore() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        Entry cancelled = fixture.authority.cancel(OWNER_A, fixture.epoch, REMINDER);
        check(cancelled != null && cancelled.identity().equals(entry.identity()), "Cancellation retains the precise OS cleanup identity");
        check(consume(fixture.authority, entry, DUE) == null, "Cancellation revokes delivery before OS cleanup");
        check(fixture.authority.cancel(OWNER_A, fixture.epoch, REMINDER) == null, "Cancellation is idempotent");
        ReminderAuthority restarted = new ReminderAuthority(fixture.store);
        Binding rebound = restarted.activate(OWNER_A);
        check(restarted.register(OWNER_A, rebound.epoch, REMINDER, DUE, NOW, true) == null,
                "Failed Hive delete cannot restore removed native acceptance after restart");
        check(restarted.register(OWNER_A, rebound.epoch, REMINDER, DUE, NOW, false) != null,
                "A new explicit scheduling action can create fresh acceptance");
    }

    private static void testWriteFailures() {
        for (boolean throwFailure : new boolean[] {false, true}) {
            for (String operation : new String[] {"activate", "register", "cancel", "consume", "deactivate"}) {
                Fixture fixture = new Fixture();
                Entry accepted = fixture.register(REMINDER, DUE);
                fixture.store.failWrites = true;
                fixture.store.throwOnWrite = throwFailure;
                IllegalStateException failure = expect(IllegalStateException.class, () -> {
                    switch (operation) {
                        case "activate": fixture.authority.activate(OWNER_B); break;
                        case "register": fixture.authority.register(OWNER_A, fixture.epoch, "new-reminder", DUE, NOW, false); break;
                        case "cancel": fixture.authority.cancel(OWNER_A, fixture.epoch, REMINDER); break;
                        case "consume": consume(fixture.authority, accepted, DUE); break;
                        case "deactivate": fixture.authority.deactivate(OWNER_A, fixture.epoch); break;
                        default: throw new AssertionError("Unknown fixture operation");
                    }
                }, operation + " must report durable write failure");
                check(failure.getMessage().equals("Reminder registry could not be persisted"), "Write errors do not expose storage details");
                fixture.store.failWrites = false;
                check(!fixture.authority.isCurrent(OWNER_A, fixture.epoch), "Failed write blocks current runtime authority");
                check(consume(fixture.authority, accepted, DUE) == null, "Blocked runtime cannot silently deliver");
                expect(IllegalStateException.class, () -> fixture.register("new-reminder", DUE), "Recovery requires an explicit new binding");
                check(fixture.store.persisted.accepted.size() == 1, "Failed write does not fabricate persisted changes");
                // We deliberately do not claim that a failed write revoked the
                // old disk state across process death. The Android boundary must
                // report that failure and perform best-effort artifact cleanup.
            }
        }
    }

    private static void testReadFailure() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        fixture.store.failReads = true;
        IllegalStateException failure = expect(IllegalStateException.class, () -> consume(fixture.authority, entry, DUE), "Unreadable registry cannot deliver");
        check(failure.getMessage().equals("Reminder registry could not be read"), "Read errors are sanitized");
        fixture.store.failReads = false;
        check(!fixture.authority.isCurrent(OWNER_A, fixture.epoch), "Recovered storage does not silently reopen blocked runtime");
        check(consume(fixture.authority, entry, DUE) == null, "Old lease remains blocked after read failure");
        Binding rebound = fixture.authority.activate(OWNER_A);
        check(fixture.authority.isCurrent(OWNER_A, rebound.epoch), "Explicit successful binding can recover");
        check(consume(fixture.authority, entry, DUE) == null, "Recovery still rejects old epoch");
        MemoryStore missing = new MemoryStore();
        missing.returnNull = true;
        ReminderAuthority empty = new ReminderAuthority(missing);
        check(!empty.isCurrent(OWNER_A, entry.epoch) && consume(empty, entry, DUE) == null, "Missing registry defaults to no authority");
    }

    private static void testImmutableState() {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        Map<String, Entry> source = new LinkedHashMap<>();
        source.put(entry.key(), entry);
        State state = new State(entry.ownerKey, entry.epoch, source);
        source.clear();
        check(state.accepted.size() == 1, "State copies caller-owned input map");
        expect(UnsupportedOperationException.class, () -> state.accepted.clear(), "Published state cannot be mutated");
        List<Entry> snapshot = fixture.authority.entries();
        snapshot.clear();
        check(fixture.authority.entries().size() == 1, "Mutating a returned entries snapshot cannot alter durable data");
        Binding binding = fixture.authority.activate(OWNER_B);
        expect(UnsupportedOperationException.class, () -> binding.previous.clear(), "Binding cleanup snapshot is immutable");
        fixture.authority.register(OWNER_B, binding.epoch, REMINDER, DUE, NOW, false);
        check(binding.previous.size() == 1 && binding.previous.get(0).identity().equals(entry.identity()), "Later registration cannot change old cleanup snapshot");
        Map<String, Entry> mismatched = new LinkedHashMap<>();
        mismatched.put("wrong-key", entry);
        expect(IllegalArgumentException.class, () -> new State(entry.ownerKey, entry.epoch, mismatched), "Corrupt entry-key mapping is rejected");
    }

    private static void testRegistrationAdmission() {
        Fixture fixture = new Fixture();
        int writes = fixture.store.writes;
        expect(IllegalArgumentException.class, () -> fixture.authority.register(OWNER_A, fixture.epoch, REMINDER, NOW, NOW, false), "Current time is not a future schedule");
        expect(IllegalArgumentException.class, () -> fixture.authority.register(OWNER_A, fixture.epoch, REMINDER, NOW - 1, NOW, false), "Past schedule rejected");
        expect(IllegalStateException.class, () -> fixture.authority.register(OWNER_B, fixture.epoch, REMINDER, DUE, NOW, false), "Other owner cannot borrow current epoch");
        expect(IllegalStateException.class, () -> fixture.authority.register(OWNER_A, OTHER_TOKEN, REMINDER, DUE, NOW, false), "Wrong epoch cannot register");
        expect(IllegalArgumentException.class, () -> ReminderAuthority.digest(null), "Missing identity rejected");
        expect(IllegalArgumentException.class, () -> ReminderAuthority.digest(""), "Empty identity rejected");
        expect(IllegalArgumentException.class, () -> ReminderAuthority.digest("a".repeat(513)), "Oversized identity rejected");
        check(fixture.store.writes == writes, "Invalid inputs cannot modify durable state");
    }

    private static void testLateRegistration() throws Exception {
        Fixture fixture = new Fixture();
        CountDownLatch start = new CountDownLatch(1);
        AtomicReference<Throwable> outcome = new AtomicReference<>();
        Thread late = new Thread(() -> {
            try {
                start.await();
                fixture.register(REMINDER, DUE);
                outcome.set(new AssertionError("Old owner registered after transition"));
            } catch (Throwable error) {
                outcome.set(error);
            }
        }, "reminder-late-registration");
        late.start();
        Binding next = fixture.authority.activate(OWNER_B);
        start.countDown();
        join(late);
        check(outcome.get() instanceof IllegalStateException, "Late old-owner continuation is rejected");
        check(fixture.authority.isCurrent(OWNER_B, next.epoch) && fixture.authority.entries().isEmpty(), "New owner remains unaffected by stale continuation");
    }

    private static void testConcurrentConsume() throws Exception {
        Fixture fixture = new Fixture();
        Entry entry = fixture.register(REMINDER, DUE);
        CountDownLatch start = new CountDownLatch(1);
        AtomicInteger deliveries = new AtomicInteger();
        AtomicReference<Throwable> failure = new AtomicReference<>();
        Runnable deliver = () -> {
            try {
                start.await();
                if (consume(fixture.authority, entry, DUE) != null) deliveries.incrementAndGet();
            } catch (Throwable error) {
                failure.compareAndSet(null, error);
            }
        };
        Thread first = new Thread(deliver, "reminder-delivery-one");
        Thread second = new Thread(deliver, "reminder-delivery-two");
        first.start();
        second.start();
        start.countDown();
        join(first);
        join(second);
        check(failure.get() == null, "Concurrent delivery has no unexpected exception");
        check(deliveries.get() == 1, "One authority instance admits only one delivery for a revision");
        check(consume(new ReminderAuthority(fixture.store), entry, DUE) == null, "Concurrent consume is durably recorded");
    }

    private static Entry consume(ReminderAuthority authority, Entry entry, long now) {
        return authority.consume(entry.ownerKey, entry.epoch, entry.reminderKey,
                entry.revision, entry.triggerAtMillis, now);
    }

    private static Entry copy(Entry entry) {
        return new Entry(entry.ownerKey, entry.reminderKey, entry.epoch, entry.revision, entry.triggerAtMillis);
    }

    private static State copy(State state) {
        Map<String, Entry> entries = new LinkedHashMap<>();
        for (Entry entry : state.accepted.values()) entries.put(entry.key(), copy(entry));
        return new State(state.ownerKey, state.epoch, entries);
    }

    private static final class MemoryStore implements ReminderAuthority.Store {
        private State persisted = State.empty();
        private boolean failReads;
        private boolean returnNull;
        private boolean failWrites;
        private boolean throwOnWrite;
        private int writes;

        @Override public State read() {
            if (failReads) throw new IllegalStateException("fixture-private-storage-detail");
            return returnNull ? null : copy(persisted);
        }

        @Override public boolean write(State state) {
            writes++;
            if (failWrites) {
                if (throwOnWrite) throw new IllegalStateException("fixture-private-storage-detail");
                return false;
            }
            persisted = copy(state);
            return true;
        }
    }

    private static final class Fixture {
        private final MemoryStore store = new MemoryStore();
        private final ReminderAuthority authority = new ReminderAuthority(store);
        private final String epoch = authority.activate(OWNER_A).epoch;

        private Entry register(String id, long time) {
            return authority.register(OWNER_A, epoch, id, time, NOW, false).entry;
        }
    }

    @FunctionalInterface private interface CheckedAction { void run() throws Exception; }

    private static void run(String label, CheckedAction action) {
        cases++;
        try {
            action.run();
            System.out.println("PASS " + label);
        } catch (Throwable error) {
            failures++;
            System.err.println("FAIL " + label + ": " + error);
        }
    }

    private static <T extends Throwable> T expect(Class<T> type, CheckedAction action, String message) {
        checks++;
        try {
            action.run();
        } catch (Throwable error) {
            if (type.isInstance(error)) return type.cast(error);
            throw new AssertionError(message + "; unexpected " + error, error);
        }
        throw new AssertionError(message + "; no exception");
    }

    private static void check(boolean value, String message) {
        checks++;
        if (!value) throw new AssertionError(message);
    }

    private static void join(Thread thread) throws InterruptedException {
        thread.join(3_000L);
        if (thread.isAlive()) {
            thread.interrupt();
            throw new AssertionError("Timed out waiting for " + thread.getName());
        }
    }
}
