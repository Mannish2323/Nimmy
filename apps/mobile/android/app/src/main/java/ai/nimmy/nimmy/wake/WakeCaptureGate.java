package ai.nimmy.nimmy.wake;

import java.util.HashSet;
import java.util.Set;

/** Authority and audio ownership shared by Activity, bridge and microphone service. */
public final class WakeCaptureGate {
    private long generation;
    private boolean requested;
    private boolean handsFree;
    private boolean foreground;
    private boolean ownerUnlocked;
    private final Set<Object> audioOwners = new HashSet<>();

    public synchronized void setForeground(boolean value) {
        foreground = value;
        if (!value && !handsFree) revoke();
    }

    public synchronized void setOwnerUnlocked(boolean value) {
        ownerUnlocked = value;
        if (!value && !handsFree) revoke();
    }

    public synchronized boolean isAllowed() { return foreground && ownerUnlocked; }
    public synchronized boolean isRequested() { return requested; }

    public synchronized long requestCapture() {
        if (!isAllowed()) throw new IllegalStateException("OWNER_OR_FOREGROUND_REQUIRED");
        requested = true;
        return ++generation;
    }

    // Only the explicit in-app action may extend a run beyond the owner boundary.
    // This grant never confers private assistant or phone-control authority.
    public synchronized long start(boolean continued) {
        long ticket = requestCapture();
        handsFree = continued;
        return ticket;
    }

    public synchronized boolean isHandsFree() { return handsFree; }

    public synchronized long continueHandsFree() {
        if (!handsFree || !isAudioReleased()) throw new IllegalStateException("NO_IDLE_GRANT");
        requested = true;
        return ++generation;
    }

    public synchronized long revoke() {
        handsFree = false;
        return pause();
    }

    public synchronized long pause() {
        requested = false;
        return ++generation;
    }

    public synchronized boolean isCurrent(long candidate) { return candidate == generation; }
    public synchronized long generation() { return generation; }

    public synchronized boolean mayCapture(long candidate) {
        return isCurrent(candidate) && requested && (handsFree || isAllowed());
    }

    /** A revoke cannot interleave between the generation check and the short action. */
    public synchronized boolean runCurrent(long candidate, Runnable action) {
        if (!isCurrent(candidate)) return false;
        action.run();
        return true;
    }

    public synchronized boolean holdAudio(Object owner, long candidate) {
        if (!mayCapture(candidate)) return false;
        if (!audioOwners.isEmpty() && !audioOwners.contains(owner)) return false;
        audioOwners.add(owner);
        return true;
    }

    /** A private command recorder requires both an acknowledged pause and visible owner. */
    public synchronized boolean holdPrivateCommand(Object owner, long candidate) {
        if (!handsFree || !isAllowed() || requested || !isCurrent(candidate) || !audioOwners.isEmpty()) return false;
        return audioOwners.add(owner);
    }

    /** Only called after the owner's recorder close/finally path has joined. */
    public synchronized void releaseAudio(Object owner) { audioOwners.remove(owner); }
    public synchronized boolean isAudioReleased() { return audioOwners.isEmpty(); }
}
