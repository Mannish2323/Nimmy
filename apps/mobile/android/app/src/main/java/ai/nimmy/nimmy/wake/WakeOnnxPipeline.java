package ai.nimmy.nimmy.wake;

import ai.onnxruntime.NodeInfo;
import ai.onnxruntime.OnnxJavaType;
import ai.onnxruntime.OnnxTensor;
import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtException;
import ai.onnxruntime.OrtSession;
import ai.onnxruntime.TensorInfo;
import org.json.JSONArray;
import org.json.JSONObject;
import org.json.JSONException;

import java.io.IOException;
import java.nio.FloatBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Collections;

/**
 * App-owned openWakeWord feature contract: raw PCM16 amplitudes, mel / 10 + 2,
 * 76 mel frames, an 8-frame stride, 16 x 96 embedding classifier context.
 * Sessions live for this engine's lifetime. No audio is persisted or sent elsewhere.
 * The frontend algorithm follows Apache-2.0 openWakeWord AudioFeatures; attribution
 * and the deliberate deterministic startup policy are in wakeword/README.md.
 */
public final class WakeOnnxPipeline implements AutoCloseable {
    private final OrtEnvironment environment;
    private OrtSession mel;
    private OrtSession embedding;
    private OrtSession classifier;
    private String melInput;
    private String embeddingInput;
    private String classifierInput;
    private final float[] raw = new float[1760];
    private int rawSize;
    private final float[][] melFrames = new float[76][32];
    private final float[][] features = new float[16][96];
    private int frames;
    private boolean closed;
    public final WakeModelManifest manifest;
    public final JSONObject golden;

    public WakeOnnxPipeline(WakeModelManifest.Source source) throws IOException, OrtException, JSONException {
        environment = OrtEnvironment.getEnvironment();
        environment.setTelemetry(false);
        manifest = new WakeModelManifest(source.read(WakeModelManifest.MANIFEST));
        byte[] melBytes = manifest.readVerified(source, WakeModelManifest.MEL);
        byte[] embeddingBytes = manifest.readVerified(source, WakeModelManifest.EMBEDDING);
        byte[] classifierBytes = manifest.readVerified(source, WakeModelManifest.CLASSIFIER);
        byte[] fixtureBytes = manifest.readVerified(source, WakeModelManifest.GOLDEN);
        WakeModelManifest.require(fixtureBytes.length <= 2097152, "Golden fixture is too large");
        golden = new JSONObject(new String(fixtureBytes, StandardCharsets.UTF_8));
        try (OrtSession.SessionOptions options = new OrtSession.SessionOptions()) {
            options.setIntraOpNumThreads(1);
            options.setInterOpNumThreads(1);
            mel = environment.createSession(melBytes, options);
            embedding = environment.createSession(embeddingBytes, options);
            classifier = environment.createSession(classifierBytes, options);
            melInput = validateGraph(mel, new long[]{1, -1}, new long[]{1, 1, -1, 32});
            embeddingInput = validateGraph(embedding, new long[]{1, 76, 32, 1}, new long[]{1, 1, 1, 96});
            classifierInput = validateGraph(classifier, new long[]{1, 16, 96}, new long[]{1, 1});
            validateClassifierFixtures();
            reset();
        } catch (Throwable error) {
            close();
            if (error instanceof OrtException) throw (OrtException) error;
            if (error instanceof RuntimeException) throw (RuntimeException) error;
            throw new IllegalStateException("Wake model validation failed", error);
        }
    }

    public void reset() {
        requireOpen();
        rawSize = 0;
        frames = 0;
        Arrays.fill(raw, 0f);
        for (float[] row : melFrames) Arrays.fill(row, 1f);
        for (float[] row : features) Arrays.fill(row, 0f);
    }

    public boolean isReady() { return frames >= WakeModelManifest.WARMUP_FRAMES; }

    /** Exactly one 80-ms PCM16 frame. Never divide samples by 32768 here. */
    public float process(short[] pcm16) throws OrtException {
        requireOpen();
        WakeModelManifest.require(pcm16.length == WakeModelManifest.FRAME_SAMPLES, "Expected 1280 PCM16 samples");
        int retained = Math.min(rawSize, 480);
        System.arraycopy(raw, rawSize - retained, raw, 0, retained);
        for (int index = 0; index < pcm16.length; index++) raw[retained + index] = pcm16Amplitude(pcm16[index]);
        rawSize = retained + pcm16.length;

        try (OnnxTensor input = OnnxTensor.createTensor(environment, FloatBuffer.wrap(raw, 0, rawSize), new long[]{1, rawSize});
             OrtSession.Result output = mel.run(Collections.singletonMap(melInput, input))) {
            OnnxTensor tensor = (OnnxTensor) output.get(0);
            long[] shape = tensor.getInfo().getShape();
            WakeModelManifest.require(shape.length == 4 && shape[0] == 1 && shape[1] == 1 && shape[3] == 32,
                    "Invalid mel output");
            int count = Math.toIntExact(shape[2]);
            WakeModelManifest.require(count == (retained == 0 ? 5 : 8), "Invalid mel frame stride");
            for (int index = 0; index < 76 - count; index++) {
                System.arraycopy(melFrames[index + count], 0, melFrames[index], 0, 32);
            }
            FloatBuffer values = tensor.getFloatBuffer();
            for (int frame = 76 - count; frame < 76; frame++) {
                for (int bin = 0; bin < 32; bin++) {
                    float value = values.get() / 10f + 2f;
                    requireFinite(value);
                    melFrames[frame][bin] = value;
                }
            }
        }

        float[] melWindow = new float[76 * 32];
        for (int index = 0; index < 76; index++) System.arraycopy(melFrames[index], 0, melWindow, index * 32, 32);
        try (OnnxTensor input = OnnxTensor.createTensor(environment, FloatBuffer.wrap(melWindow), new long[]{1, 76, 32, 1});
             OrtSession.Result output = embedding.run(Collections.singletonMap(embeddingInput, input))) {
            OnnxTensor tensor = (OnnxTensor) output.get(0);
            WakeModelManifest.require(Arrays.equals(tensor.getInfo().getShape(), new long[]{1, 1, 1, 96}), "Invalid embedding output");
            for (int index = 0; index < 15; index++) System.arraycopy(features[index + 1], 0, features[index], 0, 96);
            FloatBuffer values = tensor.getFloatBuffer();
            for (int index = 0; index < 96; index++) {
                float value = values.get();
                requireFinite(value);
                features[15][index] = value;
            }
        }
        frames++;
        // By frame 25 all 16 embeddings have complete, real 76-frame mel context.
        return isReady() ? classify(features) : 0f;
    }

    public static float pcm16Amplitude(short sample) { return (float) sample; }

    public float profileSimilarity(PersonalWakeProfile profile) {
        requireOpen();
        return isReady() ? profile.similarity(features) : 0f;
    }

    public float[] lastEmbedding() { return Arrays.copyOf(features[15], 96); }

    public float classify(float[][] inputFeatures) throws OrtException {
        requireOpen();
        WakeModelManifest.require(inputFeatures.length == 16, "Classifier needs 16 frames");
        float[] flat = new float[16 * 96];
        for (int index = 0; index < 16; index++) {
            WakeModelManifest.require(inputFeatures[index].length == 96, "Classifier needs 96 embeddings");
            for (float value : inputFeatures[index]) requireFinite(value);
            System.arraycopy(inputFeatures[index], 0, flat, index * 96, 96);
        }
        try (OnnxTensor input = OnnxTensor.createTensor(environment, FloatBuffer.wrap(flat), new long[]{1, 16, 96});
             OrtSession.Result output = classifier.run(Collections.singletonMap(classifierInput, input))) {
            OnnxTensor tensor = (OnnxTensor) output.get(0);
            WakeModelManifest.require(Arrays.equals(tensor.getInfo().getShape(), new long[]{1, 1}), "Invalid classifier output shape");
            float score = tensor.getFloatBuffer().get();
            requireFinite(score);
            WakeModelManifest.require(score >= 0f && score <= 1f, "Classifier must output a sigmoid probability");
            return score;
        }
    }

    private void validateClassifierFixtures() throws OrtException, JSONException {
        WakeModelManifest.require(golden.getInt("schemaVersion") == 1, "Unsupported golden fixture");
        double tolerance = golden.getDouble("tolerance");
        WakeModelManifest.require(Double.isFinite(tolerance) && tolerance > 0 && tolerance <= 0.001, "Invalid fixture tolerance");
        JSONArray cases = golden.getJSONArray("cases");
        WakeModelManifest.require(cases.length() >= 2 && cases.length() <= 16, "Need positive and negative classifier fixtures");
        boolean above = false;
        boolean below = false;
        for (int index = 0; index < cases.length(); index++) {
            JSONObject fixture = cases.getJSONObject(index);
            float[][] values = embeddingMatrix(fixture.getJSONArray("embeddings"));
            double expected = fixture.getDouble("probability");
            WakeModelManifest.require(Double.isFinite(expected) && expected >= 0 && expected <= 1, "Invalid fixture score");
            float actual = classify(values);
            WakeModelManifest.require(Math.abs(actual - expected) <= tolerance, "Classifier golden fixture mismatch");
            above |= actual > manifest.threshold;
            below |= actual <= manifest.threshold;
        }
        WakeModelManifest.require(above && below, "Classifier fixtures must exercise both decisions");
    }

    public static float[][] embeddingMatrix(JSONArray rows) throws JSONException {
        WakeModelManifest.require(rows.length() == 16, "Invalid fixture feature count");
        float[][] result = new float[16][96];
        for (int row = 0; row < 16; row++) {
            JSONArray values = rows.getJSONArray(row);
            WakeModelManifest.require(values.length() == 96, "Invalid fixture embedding size");
            for (int column = 0; column < 96; column++) {
                result[row][column] = (float) values.getDouble(column);
                requireFinite(result[row][column]);
            }
        }
        return result;
    }

    private static String validateGraph(OrtSession session, long[] inputShape, long[] outputShape) throws OrtException {
        WakeModelManifest.require(session.getNumInputs() == 1 && session.getNumOutputs() == 1, "Unexpected ONNX interface");
        NodeInfo input = session.getInputInfo().values().iterator().next();
        NodeInfo output = session.getOutputInfo().values().iterator().next();
        validateTensor(input, inputShape);
        validateTensor(output, outputShape);
        return input.getName();
    }

    private static void validateTensor(NodeInfo node, long[] expected) {
        WakeModelManifest.require(node.getInfo() instanceof TensorInfo, "ONNX node is not a tensor");
        TensorInfo tensor = (TensorInfo) node.getInfo();
        WakeModelManifest.require(tensor.type == OnnxJavaType.FLOAT, "ONNX tensor must be float32");
        long[] actual = tensor.getShape();
        WakeModelManifest.require(actual.length == expected.length, "ONNX tensor rank mismatch");
        for (int index = 0; index < actual.length; index++) {
            boolean dynamicBatch = index == 0 && actual[index] < 0 && expected[index] == 1;
            WakeModelManifest.require(expected[index] < 0 || actual[index] == expected[index] || dynamicBatch,
                    "ONNX tensor dimension mismatch");
        }
    }

    private static void requireFinite(float value) { WakeModelManifest.require(Float.isFinite(value), "Nonfinite model value"); }
    private void requireOpen() { WakeModelManifest.require(!closed, "Wake pipeline is closed"); }

    @Override public void close() {
        if (closed) return;
        closed = true;
        for (OrtSession session : new OrtSession[]{classifier, embedding, mel}) {
            if (session != null) try { session.close(); } catch (OrtException ignored) { /* Best effort close after failure. */ }
        }
    }
}
