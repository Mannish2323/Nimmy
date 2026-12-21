package ai.nimmy.nimmy.security;

import java.util.concurrent.atomic.AtomicLong;

/** Native session admission, independent of Flutter route visibility. */
public final class OwnerAccessPolicy {
    public interface Store {
        boolean readLockEnabled();
        boolean writeLockEnabled(boolean enabled);
    }

    private static final AtomicLong SESSION_IDS = new AtomicLong();
    private final Store store;
    private long sessionId;
    private long revision;
    private long acceptedRevision;
    private long stateVersion;
    private boolean bound;
    private boolean foreground;
    private boolean phoneUnlocked;
    private boolean lockEnabled = true;
    private boolean verified;
    private boolean manuallyLocked;

    public OwnerAccessPolicy(Store store) {
        if (store == null) throw new IllegalArgumentException("Store required");
        this.store = store;
    }

    /** Read failure revokes the old session before propagating the failure. */
    public synchronized long openSession() {
        bound = false;
        verified = false;
        manuallyLocked = false;
        ++revision;
        ++stateVersion;
        sessionId = SESSION_IDS.incrementAndGet();
        if (sessionId <= 0) throw new IllegalStateException("Session exhausted");
        lockEnabled = store.readLockEnabled();
        bound = true;
        return sessionId;
    }

    public synchronized boolean isCurrent(long expectedSession) {
        return bound && expectedSession == sessionId;
    }

    /** The Activity owns this signal; a Dart method cannot claim foreground. */
    public synchronized void resume(boolean unlockedPhone) {
        ++stateVersion;
        foreground = true;
        phoneUnlocked = unlockedPhone;
        if (!phoneUnlocked) verified = false;
    }

    public synchronized void pause(boolean systemVerificationInFlight) {
        ++stateVersion;
        foreground = false;
        verified = false;
        // Android credential activities may return after onPause. Only that
        // exact pending OS verification may survive its own activity handoff.
        if (!systemVerificationInFlight) ++revision;
    }

    public synchronized void observePhoneUnlocked(boolean unlockedPhone) {
        if (phoneUnlocked != unlockedPhone) ++stateVersion;
        phoneUnlocked = unlockedPhone;
        if (!phoneUnlocked) {
            verified = false;
            ++revision;
        }
    }

    public synchronized boolean isAdmitted() {
        return bound && foreground && phoneUnlocked && !manuallyLocked
                && (!lockEnabled || verified);
    }

    public synchronized boolean isLockEnabled() { return lockEnabled; }
    public synchronized boolean isForeground() { return foreground; }
    public synchronized boolean isPhoneUnlocked() { return phoneUnlocked; }
    public synchronized long sessionId() { return sessionId; }
    public synchronized long stateVersion() { return stateVersion; }

    public synchronized long beginVerification(long expectedSession) {
        if (!isCurrent(expectedSession) || !foreground || !phoneUnlocked) {
            throw new IllegalStateException("Foreground owner session required");
        }
        acceptedRevision = 0;
        ++stateVersion;
        return ++revision;
    }

    public synchronized boolean completeVerification(
            long expectedSession, long expectedRevision, boolean accepted) {
        if (!isCurrent(expectedSession) || expectedRevision != revision) return false;
        ++stateVersion;
        acceptedRevision = accepted ? expectedRevision : 0;
        if (accepted) {
            verified = true;
            manuallyLocked = false;
        }
        return accepted;
    }

    /** Persist first. A rejected/failed write cannot silently weaken the lock. */
    public synchronized boolean changeLockEnabled(
            long expectedSession, long expectedRevision, boolean enabled) {
        if (!isCurrent(expectedSession) || expectedRevision != revision
                || acceptedRevision != expectedRevision || !verified) {
            return false;
        }
        if (!store.writeLockEnabled(enabled)) return false;
        lockEnabled = enabled;
        ++stateVersion;
        return true;
    }

    public synchronized boolean lock(long expectedSession) {
        if (!isCurrent(expectedSession)) return false;
        ++revision;
        ++stateVersion;
        verified = false;
        manuallyLocked = true;
        return true;
    }

    public synchronized boolean closeSession(long expectedSession) {
        if (!isCurrent(expectedSession)) return false;
        ++revision;
        ++stateVersion;
        bound = false;
        verified = false;
        manuallyLocked = false;
        return true;
    }
}
