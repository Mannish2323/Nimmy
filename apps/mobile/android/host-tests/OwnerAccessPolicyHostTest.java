import ai.nimmy.nimmy.security.OwnerAccessPolicy;

/** Exercises the production policy, without Android credential or UI mocks. */
public final class OwnerAccessPolicyHostTest {
    private static int assertions;
    private static int cases;

    private static final class Store implements OwnerAccessPolicy.Store {
        boolean enabled;
        boolean readFails;
        boolean writeFails;
        boolean writeThrows;
        int writes;
        @Override public boolean readLockEnabled() {
            if (readFails) throw new IllegalStateException("fixture read failure");
            return enabled;
        }
        @Override public boolean writeLockEnabled(boolean value) {
            writes++;
            if (writeThrows) throw new IllegalStateException("fixture write failure");
            if (writeFails) return false;
            enabled = value;
            return true;
        }
    }

    private static void check(boolean condition, String description) {
        assertions++;
        if (!condition) throw new AssertionError(description);
    }

    private static long verify(OwnerAccessPolicy policy, long owner) {
        long revision = policy.beginVerification(owner);
        check(policy.completeVerification(owner, revision, true), "OS verification accepted");
        return revision;
    }

    private static void directEntry() {
        cases++;
        Store store = new Store();
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        check(!policy.isAdmitted(), "Foreground alone cannot admit an unbound owner");
        long owner = policy.openSession();
        check(owner > 0 && policy.isCurrent(owner), "Native session token bound");
        check(!policy.isLockEnabled(), "Absent preference defaults to optional lock off");
        check(policy.isAdmitted(), "Current foreground owner enters directly");
        check(store.writes == 0, "Opening the app does not change lock preference");
        long activeVersion = policy.stateVersion();
        policy.pause(false);
        check(!policy.isAdmitted(), "Background revokes native access");
        check(policy.stateVersion() > activeVersion, "Background advances native state ordering");
        long pausedVersion = policy.stateVersion();
        policy.resume(true);
        check(policy.isAdmitted(), "Same session may return directly when lock is off");
        check(policy.stateVersion() > pausedVersion, "Resume response is distinguishable from stale replies");
    }

    private static void phoneBoundary() {
        cases++;
        OwnerAccessPolicy policy = new OwnerAccessPolicy(new Store());
        policy.resume(false);
        long owner = policy.openSession();
        check(!policy.isAdmitted(), "Locked phone denies direct admission");
        boolean threw = false;
        try { policy.beginVerification(owner); } catch (IllegalStateException expected) { threw = true; }
        check(threw, "A locked/background phone cannot begin a new app verification");
        policy.resume(true);
        check(policy.isAdmitted(), "Unlocked phone can admit direct session");
        policy.observePhoneUnlocked(false);
        check(!policy.isAdmitted(), "A new Keyguard observation revokes access");
        policy.pause(false);
        policy.observePhoneUnlocked(true);
        check(!policy.isAdmitted(), "Phone unlock alone does not make the Activity foreground");
    }

    private static void persistedLock() {
        cases++;
        Store store = new Store();
        store.enabled = true;
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        long owner = policy.openSession();
        check(policy.isLockEnabled() && !policy.isAdmitted(), "Persisted app lock starts locked");
        verify(policy, owner);
        check(policy.isAdmitted(), "Completed OS verification admits current owner");
        policy.pause(false);
        policy.resume(true);
        check(!policy.isAdmitted(), "Returning foreground never reuses old verification");
        long revision = policy.beginVerification(owner);
        check(!policy.completeVerification(owner, revision, false), "Cancelled verification stays denied");
        check(!policy.isAdmitted(), "Cancellation cannot unlock");
    }

    private static void credentialActivityHandoff() {
        cases++;
        Store store = new Store();
        store.enabled = true;
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        long owner = policy.openSession();
        long revision = policy.beginVerification(owner);
        policy.pause(true);
        check(!policy.isAdmitted(), "Credential Activity handoff does not expose the workspace");
        check(policy.completeVerification(owner, revision, true), "Only in-flight OS completion may survive its handoff");
        check(!policy.isAdmitted(), "Completed credential still needs foreground");
        policy.resume(true);
        check(policy.isAdmitted(), "Verified owner can enter after Activity returns");
        revision = policy.beginVerification(owner);
        policy.pause(false);
        check(!policy.completeVerification(owner, revision, true), "Ordinary background revokes stale verification");
    }

    private static void preferenceWrites() {
        cases++;
        Store store = new Store();
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        long owner = policy.openSession();
        check(!policy.changeLockEnabled(owner, 0, true), "Preference mutation requires exact OS verification");
        check(store.writes == 0, "Unverified preference never reaches durable store");
        long revision = verify(policy, owner);
        check(policy.changeLockEnabled(owner, revision, true), "Enable acknowledged after write");
        check(store.enabled && policy.isLockEnabled(), "Accepted lock survives a new runtime");
        long cancelled = policy.beginVerification(owner);
        check(!policy.completeVerification(owner, cancelled, false), "Cancelled setting verification rejected");
        check(policy.isAdmitted(), "Cancelled in-place verification need not revoke an existing foreground unlock");
        check(!policy.changeLockEnabled(owner, cancelled, false), "Old unlocked state is not authority for a new setting change");
        OwnerAccessPolicy restored = new OwnerAccessPolicy(store);
        restored.resume(true);
        long restoredOwner = restored.openSession();
        check(!restored.isAdmitted(), "Restart enforces accepted lock preference");
        long disable = verify(restored, restoredOwner);
        store.writeFails = true;
        check(!restored.changeLockEnabled(restoredOwner, disable, false), "False write acknowledgement rejects disable");
        check(restored.isLockEnabled() && store.enabled, "Failed write keeps prior lock");
        store.writeFails = false;
        store.writeThrows = true;
        boolean threw = false;
        try { restored.changeLockEnabled(restoredOwner, disable, false); } catch (IllegalStateException expected) { threw = true; }
        check(threw && restored.isLockEnabled(), "Throwing write cannot weaken in-memory lock");
        store.writeThrows = false;
        check(restored.changeLockEnabled(restoredOwner, disable, false), "Retry can save after a valid verification");
        restored.pause(false);
        restored.resume(true);
        check(restored.isAdmitted(), "Accepted disable restores direct entry");
    }

    private static void staleOwnerIsolation() {
        cases++;
        Store store = new Store();
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        long a1 = policy.openSession();
        long staleVerification = policy.beginVerification(a1);
        long b = policy.openSession();
        check(a1 != b && policy.isAdmitted(), "Owner replacement has a distinct native token");
        check(!policy.closeSession(a1), "Old close cannot close B");
        check(!policy.lock(a1), "Old lock cannot lock B");
        check(!policy.completeVerification(a1, staleVerification, true), "Old authentication cannot change B");
        check(!policy.changeLockEnabled(a1, staleVerification, true), "Old setting result cannot change B");
        check(policy.isCurrent(b) && policy.isAdmitted(), "B remains admitted");
        long a2 = policy.openSession();
        check(a2 != a1 && a2 != b, "Returning owner still gets a new session");
        check(!policy.closeSession(a1) && !policy.closeSession(b), "A1/B cleanup cannot close A2");
        check(policy.isCurrent(a2) && policy.isAdmitted(), "A2 remains admitted");
    }

    private static void failureAndClose() {
        cases++;
        Store store = new Store();
        OwnerAccessPolicy policy = new OwnerAccessPolicy(store);
        policy.resume(true);
        long owner = policy.openSession();
        store.readFails = true;
        boolean threw = false;
        try { policy.openSession(); } catch (IllegalStateException expected) { threw = true; }
        check(threw && !policy.isAdmitted(), "Read failure closes old authority before failing");
        check(!policy.isCurrent(owner), "Read failure cannot revive previous owner token");
        store.readFails = false;
        owner = policy.openSession();
        long revision = policy.beginVerification(owner);
        check(policy.closeSession(owner), "Current session closes");
        policy.resume(true);
        check(!policy.isAdmitted(), "Foreground return cannot reopen closed session");
        check(!policy.completeVerification(owner, revision, true), "Late credential cannot resurrect a closed owner");
        check(!policy.changeLockEnabled(owner, revision, true), "Late preference cannot affect closed owner");
    }

    private static void activityAndManualLock() {
        cases++;
        OwnerAccessPolicy first = new OwnerAccessPolicy(new Store());
        OwnerAccessPolicy replacement = new OwnerAccessPolicy(new Store());
        first.resume(true);
        replacement.resume(true);
        long old = first.openSession();
        long current = replacement.openSession();
        check(old != current, "Activity recreation cannot reuse an old session token");
        check(!replacement.closeSession(old), "Old Activity token cannot close replacement");
        long revision = replacement.beginVerification(current);
        check(replacement.lock(current), "Explicit lock revokes current admission");
        check(!replacement.completeVerification(current, revision, true), "Explicit lock revokes pending credentials");
        replacement.resume(true);
        check(!replacement.isAdmitted(), "Manual lock is not cleared by foreground return");
        verify(replacement, current);
        check(replacement.isAdmitted(), "Fresh OS verification can clear manual lock");
    }

    public static void main(String[] args) {
        directEntry();
        phoneBoundary();
        persistedLock();
        credentialActivityHandoff();
        preferenceWrites();
        staleOwnerIsolation();
        failureAndClose();
        activityAndManualLock();
        System.out.println("PASS owner access policy: " + cases + " cases; " + assertions + " assertions.");
        System.out.println("Production Java admission policy tested; Android prompts, Activity callbacks and physical phone behavior are not exercised.");
    }
}
