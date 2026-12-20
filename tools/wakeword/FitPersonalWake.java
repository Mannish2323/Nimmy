import ai.nimmy.nimmy.wake.PersonalWakeProfile;
import ai.nimmy.nimmy.wake.WakeOnnxPipeline;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Random;

/**
 * Local, supervised fit for trimmed mono 16 kHz signed PCM16-LE positives.
 * Args: Android assets directory, new PRIVATE output file, five "Hey Nimmy"
 * files then five "Nimmy" files. No recordings or weights belong in Git.
 */
public final class FitPersonalWake {
    private static double length(float[] values) {
        double norm = 0;
        for (float v : values) norm += (double) v * v;
        if (!(norm > 0.0001)) throw new IllegalArgumentException("Empty training signal");
        return Math.sqrt(norm);
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 12) throw new IllegalArgumentException("Expected assets, output and ten PCM inputs");
        Path root = Path.of(args[0]);
        float[][] means = new float[2][PersonalWakeProfile.SIZE];
        try (WakeOnnxPipeline pipeline = new WakeOnnxPipeline(name -> Files.readAllBytes(root.resolve(name)))) {
            for (int i = 0; i < 10; i++) {
                int label = i / 5;
                byte[] bytes = Files.readAllBytes(Path.of(args[2+i]));
                if (bytes.length < 12000 || bytes.length > 48000 || bytes.length % 2 != 0)
                    throw new IllegalArgumentException("Expected a trimmed phrase");
                short[] signal = new short[bytes.length/2];
                ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(signal);
                long energy = 0;
                for (short sample : signal) energy += sample * sample;
                if (energy / signal.length < 400) throw new IllegalArgumentException("Silent input");
                // Cover all eight 10 ms phase offsets of an 80 ms analysis step.
                for (int phase = 0; phase < 8; phase++) {
                    pipeline.reset();
                    Random rng = new Random(1 + phase);
                    int first = (label == 0 ? 32 : 28) + (phase >= 4 ? 1 : 0);
                    float[][] window = new float[16][];
                    for (int frame = 0; frame < first + 16; frame++) {
                        short[] pcm = new short[1280];
                        for (int j = 0; j < pcm.length; j++) {
                            int n = (frame-30)*1280+j-160*phase;
                            double sample = n < 0 || n >= signal.length ? 0 : signal[n];
                            sample += rng.nextGaussian() * (phase%2 == 0 ? 0 : 45);
                            pcm[j] = (short) Math.max(-32768, Math.min(32767, sample));
                        }
                        pipeline.process(pcm);
                        if (frame >= first) window[frame-first] = pipeline.lastEmbedding();
                    }
                    float[] x = PersonalWakeProfile.centered(window);
                    double norm = length(x);
                    for (int j = 0; j < x.length; j++) means[label][j] += (float) (x[j] / norm);
                }
            }
        }
        try (DataOutputStream out = new DataOutputStream(Files.newOutputStream(
                Path.of(args[1]), StandardOpenOption.CREATE_NEW))) {
            out.writeInt(PersonalWakeProfile.MAGIC);
            for (float[] mean : means) {
                double norm = length(mean);
                for (float v : mean) out.writeFloat((float) (v / norm));
            }
        }
    }
}
