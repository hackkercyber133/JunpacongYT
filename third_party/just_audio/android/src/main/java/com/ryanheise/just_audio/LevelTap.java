package com.ryanheise.just_audio;

import java.nio.ByteBuffer;
import java.util.ArrayDeque;

/**
 * Mengukur bass / mid / treble dari audio yang sedang diputar, untuk
 * visualizer 3D. Tidak memakai mikrofon. Hasil diberi jadwal waktu karena
 * pemutar mengolah audio sedikit lebih awal daripada bunyinya.
 */
public final class LevelTap {
    private static final int BLOCK = 1024;
    private static final long LEAD_NS = 100_000_000L;

    private static final ArrayDeque<Item> queue = new ArrayDeque<>();
    private static volatile long wantedUntil;
    private static volatile float speed = 1f;
    private static long next;
    private static long pausedAt;
    private static float lp1, lp2;
    private static float sumB, sumM, sumH, sumL;
    private static int count;

    private static final class Item {
        long at;
        final float[] v;

        Item(long at, float[] v) {
            this.at = at;
            this.v = v;
        }
    }

    private LevelTap() {}

    static synchronized void clear() {
        queue.clear();
        next = 0;
        count = 0;
        sumB = sumM = sumH = sumL = 0f;
    }

    /** Membaca tanpa menggeser posisi buffer. */
    static void feed(ByteBuffer in, int channels, int sampleRate) {
        long now = System.nanoTime();
        if (now > wantedUntil) return; // visualizer tertutup: tidak ada kerja
        synchronized (LevelTap.class) {
            float aLow = (float) (1.0 - Math.exp(-2.0 * Math.PI * 160.0 / sampleRate));
            float aHigh = (float) (1.0 - Math.exp(-2.0 * Math.PI * 3000.0 / sampleRate));
            if (next < now + LEAD_NS) next = now + LEAD_NS;
            int step = 2 * channels;
            for (int p = in.position(); p + step <= in.limit(); p += step) {
                float s = in.getShort(p) / 32768f;
                if (channels == 2) s = 0.5f * (s + in.getShort(p + 2) / 32768f);
                lp1 += aLow * (s - lp1);
                lp2 += aHigh * (s - lp2);
                float mid = lp2 - lp1;
                float high = s - lp2;
                sumB += lp1 * lp1;
                sumM += mid * mid;
                sumH += high * high;
                sumL += s * s;
                if (++count == BLOCK) {
                    queue.addLast(new Item(next, new float[] {
                        (float) Math.sqrt(sumB / BLOCK), (float) Math.sqrt(sumM / BLOCK),
                        (float) Math.sqrt(sumH / BLOCK), (float) Math.sqrt(sumL / BLOCK)}));
                    if (queue.size() > 1500) queue.removeFirst();
                    next += (long) (BLOCK * 1e9 / sampleRate / speed);
                    count = 0;
                    sumB = sumM = sumH = sumL = 0f;
                }
            }
        }
    }

    /** {bass, mid, treble, total} yang sedang terdengar; -1 kalau belum ada. */
    public static synchronized double[] read(boolean playing, double playbackSpeed) {
        long now = System.nanoTime();
        wantedUntil = now + 2_000_000_000L;
        speed = (float) Math.max(0.25, playbackSpeed);
        double[] out = {-1, -1, -1, -1};
        if (!playing) {
            if (pausedAt == 0) pausedAt = now;
            return out;
        }
        if (pausedAt != 0) {
            long gap = now - pausedAt;
            for (Item i : queue) i.at += gap;
            if (next != 0) next += gap;
            pausedAt = 0;
        }
        while (!queue.isEmpty() && queue.peekFirst().at <= now) {
            float[] v = queue.removeFirst().v;
            for (int i = 0; i < 4; i++) out[i] = Math.max(out[i], v[i]);
        }
        return out;
    }
}
