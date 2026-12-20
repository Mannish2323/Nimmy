import ai.nimmy.nimmy.wake.WakeCaptureGate;
import ai.nimmy.nimmy.wake.PublicVoiceIntent;
import ai.nimmy.nimmy.wake.WakeModelManifest;
import ai.nimmy.nimmy.wake.WakeOnnxPipeline;
import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicBoolean;

/** Real JVM ONNX inference and production generation/ownership code; no Android mocks. */
public final class WakeRuntimeHostTest {
    private static int checks;

    public static void main(String[] args) throws Exception {
        check("1".equals(System.getenv("ORT_DISABLE_TELEMETRY")), "Telemetry disabled before runtime initialization");
        testGenerationAndOwnership();
        checkProfile();
        check(PublicVoiceIntent.classify("what is the time") == PublicVoiceIntent.TIME, "Indian English clock");
        check(PublicVoiceIntent.classify("कितने बजे हैं") == PublicVoiceIntent.TIME, "Hindi clock");
        check(PublicVoiceIntent.classify("आज तारीख क्या है") == PublicVoiceIntent.DATE, "Hindi calendar date");
        check(PublicVoiceIntent.classify("battery level") == PublicVoiceIntent.BATTERY, "Public battery");
        check(PublicVoiceIntent.classify("what is my next reminder") == PublicVoiceIntent.PRIVATE, "Deny private history");
        check(PublicVoiceIntent.classify("मेरे मैसेज पढ़ो") == PublicVoiceIntent.PRIVATE, "Deny Hindi message command");
        check(PublicVoiceIntent.classify("unlock the phone") == PublicVoiceIntent.PRIVATE, "Deny unlock");
        check(PublicVoiceIntent.classify("what is photosynthesis") == PublicVoiceIntent.QUESTION, "Isolated general question");
        check(PublicVoiceIntent.classify("launch maps") == PublicVoiceIntent.UNKNOWN, "No implicit dispatch");
        check(WakeOnnxPipeline.pcm16Amplitude(Short.MIN_VALUE) == -32768f, "PCM16 negative amplitude retained");
        check(WakeOnnxPipeline.pcm16Amplitude(Short.MAX_VALUE) == 32767f, "PCM16 positive amplitude retained");
        check(WakeOnnxPipeline.pcm16Amplitude((short) 1) == 1f, "PCM16 quiet sample retained");
        if (args.length == 0) {
            System.out.println("PASS " + checks + " authority/PCM checks; model parity NOT RUN (no assets argument).");
            return;
        }
        Path assets = Path.of(args[0]).toAbsolutePath();
        WakeModelManifest.Source source = path -> Files.readAllBytes(assets.resolve(path));
        byte[] manifestBytes = source.read(WakeModelManifest.MANIFEST);
        WakeModelManifest admission = new WakeModelManifest(manifestBytes);
        JSONObject rejected = new JSONObject(new String(manifestBytes, StandardCharsets.UTF_8));
        rejected.getJSONObject("evaluation").put("experimental_integration_gate", new JSONObject().put("passed", false));
        expectFailure(() -> new WakeModelManifest(rejected.toString().getBytes(StandardCharsets.UTF_8)).requireActivationApproved(),
                "Failed quality gate prevents live activation");
        rejected.getJSONObject("evaluation").remove("experimental_integration_gate");
        expectFailure(() -> new WakeModelManifest(rejected.toString().getBytes(StandardCharsets.UTF_8)).requireActivationApproved(),
                "Missing quality evidence prevents live activation");
        boolean inspection = Arrays.asList(args).contains("--inspect-rejected-candidate");
        if (inspection) {
            System.out.println("OFFLINE NUMERICAL INSPECTION ONLY; activationApproved=" + admission.activationApproved + "; NOT an acceptance result.");
        } else {
            admission.requireActivationApproved();
            check(true, "Model passed experimental integration gate");
        }
        try (WakeOnnxPipeline pipeline = new WakeOnnxPipeline(source)) {
            System.out.println("Model=" + pipeline.manifest.version + " threshold=" + pipeline.manifest.threshold);
            check(pipeline.manifest.hashes.size() == 4, "All inference and golden assets hash-verified");
            JSONArray cases = pipeline.golden.getJSONArray("streamingCases");
            check(cases.length() > 0, "Streaming parity fixtures present");
            for (int index = 0; index < cases.length(); index++) {
                JSONObject fixture = cases.getJSONObject(index);
                verifyStream(pipeline, fixture, pipeline.golden.getDouble("tolerance"));
                // Resume resets all previous speech/embedding context.
                verifyStream(pipeline, fixture, pipeline.golden.getDouble("tolerance"));
            }
        }
        expectFailure(() -> {
            try (WakeOnnxPipeline ignored = new WakeOnnxPipeline(path -> {
                byte[] bytes = source.read(path);
                if (path.equals(WakeModelManifest.CLASSIFIER)) bytes[bytes.length / 2] ^= 1;
                return bytes;
            })) { throw new AssertionError("Corrupt classifier was accepted"); }
        }, "Corrupt classifier rejected before inference");
        expectFailure(() -> {
            try (WakeOnnxPipeline ignored = new WakeOnnxPipeline(path ->
                    path.equals(WakeModelManifest.CLASSIFIER) ? new byte[0] : source.read(path))) {
                throw new AssertionError("Empty classifier was accepted");
            }
        }, "Empty classifier rejected");
        if (inspection) {
            System.out.println("OFFLINE NUMERICAL CHECKS: " + checks + " completed. NOT APPROVED FOR LIVE ACTIVATION.");
        } else {
            System.out.println("PASS " + checks + " native host checks including real ONNX streaming parity.");
        }
    }

    private static void checkProfile() throws Exception {
        java.nio.ByteBuffer data = java.nio.ByteBuffer.allocate(12292);
        data.putInt(ai.nimmy.nimmy.wake.PersonalWakeProfile.MAGIC);
        expectFailure(() -> new ai.nimmy.nimmy.wake.PersonalWakeProfile(data.array()), "Reject flat weights");
        for (int i = 0; i < 2; i++) {
            data.position(4 + i * 1536 * 4);
            for (int j = 0; j < 16; j++) data.putFloat(4 + (i*1536+j*96)*4, j < 8 ? 0.25f : -0.25f);
        }
        var profile = new ai.nimmy.nimmy.wake.PersonalWakeProfile(data.array());
        float[][] signal = new float[16][96];
        check(profile.similarity(signal) == 0f, "Constant input is not speech");
        for (int i = 0; i < 16; i++) signal[i][0] = i < 8 ? 18f : 12f;
        check(profile.similarity(signal) >= .999f, "Mean-centered temporal template");
        data.putFloat(4, Float.NaN);
        expectFailure(() -> new ai.nimmy.nimmy.wake.PersonalWakeProfile(data.array()), "Reject nonfinite weights");
    }

    private static void testGenerationAndOwnership() throws Exception {
        WakeCaptureGate session = new WakeCaptureGate();
        expectFailure(() -> session.start(true), "No silent hands-free start");
        session.setForeground(true);
        session.setOwnerUnlocked(true);
        long authorized = session.start(true);
        session.setForeground(false);
        session.setOwnerUnlocked(false);
        check(session.mayCapture(authorized) && !session.isAllowed(), "Lock only permits the continued microphone run");
        Object turn = new Object();
        check(session.holdAudio(turn, authorized), "One public turn may acquire the audio slot");
        expectFailure(session::continueHandsFree, "Must release public turn first");
        session.pause();
        check(!session.mayCapture(authorized) && session.isHandsFree(), "Handoff invalidates the old run");
        session.releaseAudio(turn);
        check(!session.holdPrivateCommand(turn, session.generation()), "Lock excludes private command capture");
        session.setForeground(true);
        session.setOwnerUnlocked(true);
        check(session.holdPrivateCommand(turn, session.generation()), "Paused owner can record a private command");
        expectFailure(session::continueHandsFree, "Private capture prevents detector restart");
        session.releaseAudio(turn);
        session.setForeground(false);
        session.setOwnerUnlocked(false);
        long next = session.continueHandsFree();
        check(session.mayCapture(next) && !session.mayCapture(authorized), "Resume remains generation-bound");
        session.revoke();
        check(!session.mayCapture(next) && !session.isHandsFree(), "Stop is final while locked");
        expectFailure(session::continueHandsFree, "A stopped grant cannot restart");
        expectFailure(() -> session.start(true), "No new start from lock screen");

        WakeCaptureGate gate = new WakeCaptureGate();
        expectFailure(gate::requestCapture, "Locked/background capture rejected");
        gate.setForeground(true);
        expectFailure(gate::requestCapture, "Foreground alone cannot unlock capture");
        gate.setOwnerUnlocked(true);
        long first = gate.requestCapture();
        Object oldRecorder = new Object();
        check(gate.holdAudio(oldRecorder, first), "Unlocked foreground captures");
        gate.setOwnerUnlocked(false);
        check(!gate.mayCapture(first), "Owner lock revokes current generation");
        check(!gate.isAudioReleased(), "Revocation does not fabricate microphone release");
        check(!gate.runCurrent(first, () -> { throw new AssertionError("Stale action ran"); }), "Stale continuation rejected");
        gate.setOwnerUnlocked(true);
        long second = gate.requestCapture();
        Object newRecorder = new Object();
        check(!gate.holdAudio(newRecorder, second), "New recorder waits for old recorder cleanup");
        gate.releaseAudio(new Object());
        check(!gate.isAudioReleased(), "Unrelated owner cannot acknowledge release");
        gate.releaseAudio(oldRecorder);
        check(gate.holdAudio(newRecorder, second), "New owner may capture after acknowledged cleanup");
        gate.releaseAudio(oldRecorder);
        check(!gate.isAudioReleased(), "Late old cleanup cannot free a newer recorder");
        gate.releaseAudio(newRecorder);
        gate.setForeground(false);
        expectFailure(gate::requestCapture, "Background resume rejected despite owner state");
        gate.setForeground(true);
        long queued = gate.requestCapture();
        CountDownLatch dispatch = new CountDownLatch(1);
        AtomicBoolean acquired = new AtomicBoolean(true);
        Thread lateStart = new Thread(() -> {
            try { dispatch.await(); acquired.set(gate.holdAudio(new Object(), queued)); }
            catch (InterruptedException error) { throw new AssertionError(error); }
        });
        lateStart.start();
        gate.revoke();
        dispatch.countDown();
        lateStart.join(3000);
        check(!lateStart.isAlive() && !acquired.get() && gate.isAudioReleased(), "Cancelled queued start never acquires microphone authority");
    }

    private static void verifyStream(WakeOnnxPipeline pipeline, JSONObject fixture, double tolerance) throws Exception {
        JSONArray pcm = fixture.getJSONArray("pcm16");
        JSONArray expected = fixture.getJSONArray("probabilities");
        check(pcm.length() >= 25 * 1280 && pcm.length() % 1280 == 0, "Complete fixture audio frames");
        check(expected.length() == pcm.length() / 1280, "One expected score per frame");
        pipeline.reset();
        double maxScoreError = 0;
        for (int frame = 0; frame < expected.length(); frame++) {
            short[] samples = new short[1280];
            for (int index = 0; index < 1280; index++) {
                int value = pcm.getInt(frame * 1280 + index);
                checkRange(value >= Short.MIN_VALUE && value <= Short.MAX_VALUE, "Invalid signed PCM16 fixture");
                samples[index] = (short) value;
            }
            float actual = pipeline.process(samples);
            double error = Math.abs(actual - expected.getDouble(frame));
            maxScoreError = Math.max(maxScoreError, error);
            checkRange(error <= tolerance, "Streaming probability mismatch at frame " + frame + ": " + error);
            if (frame < 24) checkRange(actual == 0f && !pipeline.isReady(), "Warmup must not activate");
        }
        float[] actualEmbedding = pipeline.lastEmbedding();
        JSONArray expectedEmbedding = fixture.getJSONArray("finalEmbedding");
        check(expectedEmbedding.length() == 96, "Golden embedding width");
        double maxEmbeddingError = 0;
        for (int index = 0; index < 96; index++) {
            maxEmbeddingError = Math.max(maxEmbeddingError, Math.abs(actualEmbedding[index] - expectedEmbedding.getDouble(index)));
        }
        check(maxEmbeddingError <= tolerance, "Raw PCM → mel → embedding parity");
        check(pipeline.isReady(), "Ready only after successful full-context inference");
        System.out.println("PARITY stream=" + fixture.getString("name") + " frames=" + expected.length()
                + " maxScoreError=" + maxScoreError + " maxEmbeddingError=" + maxEmbeddingError);
        // This counterexample confirms that fixtures catch the removed /32768 bug.
        pipeline.reset();
        for (int frame = 0; frame < expected.length(); frame++) {
            short[] normalized = new short[1280];
            for (int index = 0; index < 1280; index++) normalized[index] = (short) (pcm.getInt(frame * 1280 + index) / 32768f);
            pipeline.process(normalized);
        }
        double mismatch = 0;
        float[] wrong = pipeline.lastEmbedding();
        for (int index = 0; index < 96; index++) mismatch = Math.max(mismatch, Math.abs(wrong[index] - expectedEmbedding.getDouble(index)));
        check(mismatch > tolerance * 10, "Golden waveform detects the previous amplitude-normalization regression");
    }

    @FunctionalInterface private interface Throwing { void run() throws Exception; }
    private static void expectFailure(Throwing action, String message) throws Exception {
        try { action.run(); } catch (IllegalArgumentException | IllegalStateException expected) { check(true, message); return; }
        throw new AssertionError(message);
    }
    private static void check(boolean accepted, String message) {
        checkRange(accepted, message); checks++;
    }
    private static void checkRange(boolean accepted, String message) {
        if (!accepted) throw new AssertionError(message);
    }
}
