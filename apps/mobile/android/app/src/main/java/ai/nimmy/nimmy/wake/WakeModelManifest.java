package ai.nimmy.nimmy.wake;

import org.json.JSONArray;
import org.json.JSONObject;
import org.json.JSONException;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

/** Versioned, bundled model contract. It does not load code or fetch network assets. */
public final class WakeModelManifest {
    public static final String MANIFEST = "wakeword/nimmy.metadata.json";
    public static final String CLASSIFIER = "wakeword/nimmy.onnx";
    public static final String MEL = "melspectrogram.onnx";
    public static final String EMBEDDING = "embedding_model.onnx";
    public static final String GOLDEN = "wakeword/nimmy.golden.json";
    public static final int SAMPLE_RATE = 16000;
    public static final int FRAME_SAMPLES = 1280;
    public static final int WARMUP_FRAMES = 25;

    @FunctionalInterface
    public interface Source { byte[] read(String path) throws IOException; }

    public final String version;
    public final String phraseLabel;
    public final float threshold;
    public final long cooldownMs;
    public final boolean experimental;
    public final boolean activationApproved;
    public final Map<String, String> hashes;

    public WakeModelManifest(byte[] bytes) throws JSONException {
        require(bytes.length > 0 && bytes.length <= 262144, "Invalid manifest size");
        JSONObject root = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
        require(root.getInt("schemaVersion") == 1, "Unsupported model manifest");
        version = root.getString("modelVersion");
        require(!version.trim().isEmpty() && version.length() <= 120, "Invalid model version");
        experimental = root.getBoolean("experimental");
        require(root.getInt("sampleRate") == SAMPLE_RATE, "Unsupported sample rate");
        require(root.getInt("frameSamples") == FRAME_SAMPLES, "Unsupported audio frame");
        require(root.getInt("warmupFrames") == WARMUP_FRAMES, "Unsupported warmup");
        requireShape(root.getJSONArray("inputShape"), new int[]{1, 16, 96});
        requireShape(root.getJSONArray("outputShape"), new int[]{1, 1});
        double score = root.getDouble("threshold");
        require(Double.isFinite(score) && score > 0.0 && score < 1.0, "Invalid model threshold");
        threshold = (float) score;
        require(Float.isFinite(threshold) && threshold > 0f && threshold < 1f, "Threshold cannot round outside float32 probability range");
        cooldownMs = root.getLong("cooldownMs");
        require(cooldownMs == 2500L, "Unsupported detection cooldown");
        JSONArray phrases = root.getJSONArray("phrases");
        require(phrases.length() == 2 && "Hey Nimmy".equals(phrases.getString(0))
                && "Nimmy".equals(phrases.getString(1)), "Unexpected wake phrases");
        phraseLabel = "Hey Nimmy / Nimmy";
        JSONObject assets = root.getJSONObject("assets");
        LinkedHashMap<String, String> values = new LinkedHashMap<>();
        for (String path : new String[]{CLASSIFIER, MEL, EMBEDDING, GOLDEN}) {
            String hash = assets.getString(path);
            require(hash.matches("[0-9a-f]{64}"), "Invalid asset digest");
            values.put(path, hash);
        }
        hashes = Collections.unmodifiableMap(values);
        // These records must travel with the weights; numerical validation is separate.
        root.getJSONObject("provenance");
        JSONObject evaluation = root.getJSONObject("evaluation");
        JSONObject admission = evaluation.optJSONObject("experimental_integration_gate");
        activationApproved = admission != null && Boolean.TRUE.equals(admission.opt("passed"));
    }

    /** Numerical graph compatibility alone must never enable an unevaluated detector. */
    public void requireActivationApproved() {
        require(activationApproved, "Wake model has not passed its experimental integration quality gate");
    }

    public byte[] readVerified(Source source, String path) throws IOException {
        String expected = hashes.get(path);
        require(expected != null, "Asset is not in the model manifest");
        byte[] bytes = source.read(path);
        require(bytes.length > 0, "Empty wake asset: " + path);
        require(expected.equals(sha256(bytes)), "Wake asset digest mismatch: " + path);
        return bytes;
    }

    public static String sha256(byte[] bytes) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
            StringBuilder result = new StringBuilder(64);
            for (byte value : digest) result.append(String.format(java.util.Locale.ROOT, "%02x", value & 0xff));
            return result.toString();
        } catch (java.security.NoSuchAlgorithmException error) {
            throw new IllegalStateException(error);
        }
    }

    private static void requireShape(JSONArray values, int[] expected) throws JSONException {
        require(values.length() == expected.length, "Invalid tensor rank");
        for (int index = 0; index < expected.length; index++) {
            require(values.getInt(index) == expected[index], "Invalid tensor shape");
        }
    }

    public static void require(boolean accepted, String message) {
        if (!accepted) throw new IllegalArgumentException(message);
    }
}
