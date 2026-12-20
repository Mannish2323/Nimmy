package ai.nimmy.nimmy.wake;

import java.nio.ByteBuffer;

/**
 * Optional private two-class centroid model over the standard 16x96 window.
 * Each column is mean-centered in time so flat audio is never a match.
 * A similarity is not an identity claim or a way to unlock the device.
 */
public final class PersonalWakeProfile {
    public static final int MAGIC = 0x4e575031;
    public static final int SIZE = 16 * 96;
    public static final float MIN_SIMILARITY = 0.76f;
    private final float[][] weights = new float[2][SIZE];

    public PersonalWakeProfile(byte[] bytes) {
        if (bytes.length != 4 + SIZE * 8) throw new IllegalArgumentException("Invalid profile size");
        ByteBuffer input = ByteBuffer.wrap(bytes);
        if (input.getInt() != MAGIC) throw new IllegalArgumentException("Invalid profile version");
        for (float[] vector : weights) {
            double norm = 0;
            for (int j = 0; j < SIZE; j++) {
                vector[j] = input.getFloat();
                norm += (double) vector[j] * vector[j];
            }
            if (!(Math.abs(norm - 1) < 0.0001)) throw new IllegalArgumentException("Invalid profile vector");
        }
    }

    public static float[] centered(float[][] window) {
        float[] result = new float[SIZE];
        for (int b = 0; b < 96; b++) {
            double mean = 0;
            for (float[] frame : window) mean += frame[b] / 16.0;
            for (int t = 0; t < 16; t++) result[t * 96 + b] = (float) (window[t][b] - mean);
        }
        return result;
    }

    public float similarity(float[][] window) {
        float[] x = centered(window);
        double norm = 0, first = 0, second = 0;
        for (int i = 0; i < SIZE; i++) {
            norm += (double) x[i] * x[i];
            first += (double) x[i] * weights[0][i];
            second += (double) x[i] * weights[1][i];
        }
        if (norm < 1.0) return 0;
        return (float) Math.min(1, Math.max(0, Math.max(first, second)) / Math.sqrt(norm));
    }
}
