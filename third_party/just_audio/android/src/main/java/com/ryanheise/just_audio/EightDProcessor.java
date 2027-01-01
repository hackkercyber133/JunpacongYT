package com.ryanheise.just_audio;

import androidx.media3.common.C;
import androidx.media3.common.audio.BaseAudioProcessor;

import java.nio.ByteBuffer;

/**
 * Gaya suara langsung di dalam pemutar (tambahan Workfloow): Slowed + reverb,
 * Lo-fi, 8D, dan Konser. Diolah selagi lagu berjalan, jadi langsung terasa dan
 * tidak bergantung pada efek audio bawaan HP.
 */
public class EightDProcessor extends BaseAudioProcessor {
    /** Indeks gaya suara dari aplikasi; berlaku hampir seketika. */
    public static volatile int mode = 0;

    private static final int SLOWED = 2;
    private static final int LOFI = 4;
    private static final int EIGHT_D = 5;
    private static final int CONCERT = 6;

    private static final double PERIOD_SECONDS = 8.0;

    /** Penguat volume: 1.0 = normal, 2.0 = dua kali (+6 dB). */
    public static volatile float boost = 1f;
    private float gain = 1f;
    private float env;

    /** Menulis satu frame stereo, diperkuat kalau boost menyala. */
    private void write(ByteBuffer out, float l, float r, float step, float release) {
        float target = 1f + 3f * (boost - 1f); // 200% = 4x (+12 dB)
        gain += (target - gain) * step; // naik / turun halus, tanpa bunyi "klik"
        float a = l * gain;
        float b = r * gain;
        // Limiter: puncak yang terlalu tinggi ditahan supaya tidak pecah.
        float peak = Math.max(Math.abs(a), Math.abs(b));
        env = peak > env ? peak : env + (peak - env) * release;
        float limit = 1f + 0.3f * Math.min(1f, gain - 1f);
        if (env > limit) {
            float k = limit / env;
            a *= k;
            b *= k;
        }
        out.putShort(toPcm(Dsp.soft(a)));
        out.putShort(toPcm(Dsp.soft(b)));
    }

    private Dsp dsp;
    private int lastMode;

    @Override
    protected AudioFormat onConfigure(AudioFormat input) {
        if (input.encoding != C.ENCODING_PCM_16BIT
                || input.channelCount < 1 || input.channelCount > 2) {
            return AudioFormat.NOT_SET; // format lain dilewatkan apa adanya
        }
        return new AudioFormat(input.sampleRate, 2, C.ENCODING_PCM_16BIT);
    }

    @Override
    public void queueInput(ByteBuffer in) {
        int channels = inputAudioFormat.channelCount;
        int frames = in.remaining() / (2 * channels);
        if (frames == 0) return;
        ByteBuffer out = replaceOutputBuffer(frames * 4);
        LevelTap.feed(in, channels, inputAudioFormat.sampleRate);
        int m = mode;
        boolean on = m == SLOWED || m == LOFI || m == EIGHT_D || m == CONCERT;
        if (on && (dsp == null || m != lastMode)) dsp = new Dsp(inputAudioFormat.sampleRate);
        lastMode = m;
        float step = 1f - (float) Math.exp(-1.0 / (0.03 * inputAudioFormat.sampleRate));
        float release = 1f - (float) Math.exp(-1.0 / (0.12 * inputAudioFormat.sampleRate));
        boolean louder = boost > 1.001f || gain > 1.001f;
        for (int i = 0; i < frames; i++) {
            short l = in.getShort();
            short r = channels == 2 ? in.getShort() : l;
            if (on) {
                if (m == EIGHT_D) dsp.process(l / 32768f, r / 32768f);
                else dsp.style(m, l / 32768f, r / 32768f);
                if (louder) {
                    write(out, dsp.outL, dsp.outR, step, release);
                } else {
                    out.putShort(toPcm(dsp.outL));
                    out.putShort(toPcm(dsp.outR));
                }
            } else if (louder) {
                write(out, l / 32768f, r / 32768f, step, release);
            } else {
                out.putShort(l);
                out.putShort(r);
            }
        }
        out.flip();
    }

    private static short toPcm(float x) {
        int v = (int) (x * 32767f);
        return (short) Math.max(-32768, Math.min(32767, v));
    }

    @Override
    protected void onFlush() {
        LevelTap.clear();
        dsp = null;
    }

    @Override
    protected void onReset() {
        dsp = null;
    }

    private static final class Dsp {
        float outL;
        float outR;

        private final int sr;
        private final double step;
        private final double maxItd;
        private final float[] delay;
        private int wi;
        private double phase;
        private int tick;
        private float lpL, lpR, aL = 1f, aR = 1f, gl = 0.85f, gr = 0.85f, dL, dR;
        private final Reverb left;
        private final Reverb right;
        private float toneL, toneR, bassL, bassR;
        private final float toneAlpha;
        private final float bassAlpha;

        Dsp(int sr) {
            this.sr = sr;
            step = 2.0 * Math.PI / (PERIOD_SECONDS * sr);
            maxItd = sr * 0.00065;
            delay = new float[(int) maxItd + 4];
            toneAlpha = (float) (1.0 - Math.exp(-2.0 * Math.PI * 3500.0 / sr));
            bassAlpha = (float) (1.0 - Math.exp(-2.0 * Math.PI * 180.0 / sr));
            left = new Reverb(sr, new int[] {1116, 1188, 1277, 1356}, new int[] {556, 441});
            right = new Reverb(sr, new int[] {1139, 1211, 1300, 1379}, new int[] {579, 464});
        }

        private float alpha(double far) {
            double fc = Math.min(18000.0 - 14500.0 * far, 0.45 * sr);
            return (float) (1.0 - Math.exp(-2.0 * Math.PI * fc / sr));
        }

        private float tap(float d) {
            int di = (int) d;
            float fr = d - di;
            int n = delay.length;
            float a = delay[(wi - di + n) % n];
            float b = delay[(wi - di - 1 + n) % n];
            return a + (b - a) * fr;
        }

        private static float soft(float x) {
            float a = Math.abs(x);
            if (a <= 0.8f) return x;
            float y = 0.8f + 0.2f * (float) Math.tanh((a - 0.8f) / 0.2f);
            return x < 0f ? -y : y;
        }

        /** Slowed + reverb, Lo-fi, dan Konser. */
        void style(int m, float l, float r) {
            float s = 0.5f * (l + r);
            float wl = left.process(s);
            float wr = right.process(s);
            if (m == SLOWED) {
                outL = soft(l * 0.8f + wl * 0.6f);
                outR = soft(r * 0.8f + wr * 0.6f);
            } else if (m == LOFI) {
                toneL += toneAlpha * (l - toneL);
                toneR += toneAlpha * (r - toneR);
                bassL += bassAlpha * (l - bassL);
                bassR += bassAlpha * (r - bassR);
                outL = soft(toneL * 0.85f + bassL * 0.4f + wl * 0.15f);
                outR = soft(toneR * 0.85f + bassR * 0.4f + wr * 0.15f);
            } else { // Konser: stereo diperlebar + gema aula
                float side = 0.5f * (l - r);
                outL = soft(s * 0.75f + side * 1.1f + wl * 0.85f);
                outR = soft(s * 0.75f - side * 1.1f + wr * 0.85f);
            }
        }

        void process(float l, float r) {
            float s = 0.5f * (l + r);
            float side = 0.5f * (l - r);
            if (tick == 0) {
                double p = Math.sin(phase);
                double pos = (p + 1.0) * Math.PI / 4.0;
                gl = (float) (Math.cos(pos) * 1.2);
                gr = (float) (Math.sin(pos) * 1.2);
                dL = (float) (Math.max(0.0, p) * maxItd);
                dR = (float) (Math.max(0.0, -p) * maxItd);
                aL = alpha(Math.max(0.0, p));
                aR = alpha(Math.max(0.0, -p));
            }
            tick = (tick + 1) & 15;
            phase += step;
            if (phase > 2.0 * Math.PI) phase -= 2.0 * Math.PI;

            delay[wi] = s;
            float sl = tap(dL);
            float sr2 = tap(dR);
            wi = (wi + 1) % delay.length;

            lpL += aL * (sl - lpL);
            lpR += aR * (sr2 - lpR);
            outL = soft(lpL * gl + 0.4f * side + left.process(s) * 0.35f);
            outR = soft(lpR * gr - 0.4f * side + right.process(s) * 0.35f);
        }
    }

    /** Gema ruangan sederhana: 4 comb + 2 allpass. */
    private static final class Reverb {
        private final float[][] combs = new float[4][];
        private final float[][] passes = new float[2][];
        private final int[] ci = new int[4];
        private final int[] pi = new int[2];
        private final float[] store = new float[4];

        Reverb(int sr, int[] combLen, int[] passLen) {
            for (int i = 0; i < 4; i++) combs[i] = new float[scale(combLen[i], sr)];
            for (int i = 0; i < 2; i++) passes[i] = new float[scale(passLen[i], sr)];
        }

        private static int scale(int base, int sr) {
            return Math.max(8, (int) (base * sr / 44100.0));
        }

        float process(float x) {
            float in = x * 0.04f;
            float sum = 0f;
            for (int i = 0; i < 4; i++) {
                float o = combs[i][ci[i]];
                store[i] = o * 0.6f + store[i] * 0.4f;
                combs[i][ci[i]] = in + store[i] * 0.84f;
                ci[i] = (ci[i] + 1) % combs[i].length;
                sum += o;
            }
            for (int i = 0; i < 2; i++) {
                float b = passes[i][pi[i]];
                float o = -sum + b;
                passes[i][pi[i]] = sum + b * 0.5f;
                pi[i] = (pi[i] + 1) % passes[i].length;
                sum = o;
            }
            return sum;
        }
    }
}
