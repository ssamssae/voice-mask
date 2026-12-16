// 목소리의 높낮이와 굵기를 따로 바꾼다 — 주기 동기 겹쳐 더하기(Lent 1989).
// 같은 계산이 mac/Sources/VoiceMask/Shifter.swift 에 있다. 한쪽을 고치면 다른 쪽도 고치고 tests/parity.py 로 대조한다.
using System;
using System.Collections.Generic;

public class Preset
{
    public readonly string Name;
    public readonly double Pitch;   // 높낮이 배율: 1보다 크면 높다
    public readonly double Formant; // 굵기 배율: 1보다 작으면 굵다
    public Preset(string name, double pitch, double formant) { Name = name; Pitch = pitch; Formant = formant; }
}

public class Shifter
{
    public const int Rate = 48000, Hop = 480, Latency = 2016;
    const int N = 1 << 15, M = N - 1, Dec = 4, DN = N / Dec, TMin = Rate / 420, TMax = Rate / 75;

    readonly float[] x = new float[N], acc = new float[N], wgt = new float[N], low = new float[DN];
    readonly double[] hist = { 240, 240, 240 };
    readonly List<double> marks = new List<double>();
    readonly double[] corr = new double[TMax / Dec + 2];
    readonly Biquad inHigh = Biquad.High(90, 0.7), inLow = Biquad.Low(4500, 0.7), outLow = Biquad.Low(6800, 0.7), outHigh = Biquad.High(60, 0.7);
    long nIn = 0, nOut = -Latency;
    double next = 0, lastMark = -1, period = 240, env = 0;
    int histAt = 0;
    bool voiced = false;
    uint seed = 1;
    public volatile Preset Preset;

    public Shifter(Preset p) { Preset = p; }

    // 480개(0.01초)를 넣고 480개를 받는다.
    public void Process(float[] src, int srcAt, float[] dst, int dstAt)
    {
        for (int i = 0; i < Hop; i++)
        {
            float v = (float)inHigh.Do(src[srcAt + i]);
            x[nIn & M] = v;
            float l = (float)inLow.Do(v);
            if (nIn % Dec == 0) low[(nIn / Dec) & (DN - 1)] = l;
            nIn++;
        }
        DetectPeriod();
        PlaceMarks();
        double pitch = Preset.Pitch, formant = Preset.Formant;
        long end = nOut + Hop;
        while (true)
        {
            double t = voiced ? period : 240, half = t / formant;
            if (next - half >= end) break;
            double c = next, m;
            if (voiced && marks.Count > 0)
            {
                m = marks[0];
                double best = 1e18;
                foreach (double q in marks)
                {
                    double e = Math.Abs(q - c);
                    if (e < best && q + t < nIn - 2) { best = e; m = q; }
                }
                if (best > 3 * t) m = c;
            }
            else m = c + (Random() - 0.5) * 60;
            if (m + t > nIn - 2) m = nIn - 2 - t;
            long a = (long)Math.Ceiling(c - half), z = (long)Math.Floor(c + half);
            if (a < nOut) a = nOut;
            for (long k = a; k <= z; k++)
            {
                double u = (k - c) / half;
                float g = (float)(0.5 + 0.5 * Math.Cos(Math.PI * u));
                acc[k & M] += g * At(m + (k - c) * formant);
                wgt[k & M] += g;
            }
            next += t / pitch;
        }
        for (int i = 0; i < Hop; i++)
        {
            long k = nOut + i;
            float v = 0;
            if (k >= 0)
            {
                long q = k & M;
                v = acc[q] / Math.Max(wgt[q], 0.6f);
                acc[q] = 0; wgt[q] = 0;
            }
            dst[dstAt + i] = Polish(v);
        }
        nOut += Hop;
        if (next < nOut) next = nOut;
        double old = nOut - 2 * TMax;
        marks.RemoveAll(delegate(double q) { return q < old; });
    }

    float At(double t)
    {
        long i = (long)Math.Floor(t);
        float f = (float)(t - i);
        return x[i & M] * (1 - f) + x[(i + 1) & M] * f;
    }

    // 두 판이 같은 결과를 내도록 직접 만든 난수(숨소리처럼 높이가 없는 소리에만 쓴다)
    double Random() { seed = unchecked(seed * 1664525u + 1013904223u); return seed / 4294967296.0; }

    float Polish(float v)
    {
        double y = outHigh.Do(outLow.Do(v)), a = Math.Abs(y);
        env = a > env ? env + (a - env) * 0.01 : env + (a - env) * 0.0004;
        double g = env > 0.12 ? Math.Pow(0.12 / env, 0.55) : 1;
        return (float)(Math.Tanh(y * g * 1.7 * 1.1) / 1.1);
    }

    float Low(long i) { return low[i & (DN - 1)]; }

    void Unvoiced() { voiced = false; marks.Clear(); }

    void DetectPeriod()
    {
        const int lo = TMin / Dec, hi = TMax / Dec, W = 340;
        long e = nIn / Dec - 1;
        if (e < W + hi + 2) return;
        double energy = 0;
        for (int i = 0; i < W; i++) { double v = Low(e - i); energy += v * v; }
        if (energy / W < 1e-6) { Unvoiced(); return; }
        double best = 0;
        for (int L = lo - 1; L <= hi + 1; L++)
        {
            double s = 0, q = 0;
            for (int i = 0; i < W; i++) { double u = Low(e - i), v = Low(e - i - L); s += u * v; q += u * u + v * v; }
            corr[L] = 2 * s / (q + 1e-12);
            if (L >= lo && L <= hi && corr[L] > best) best = corr[L];
        }
        if (best < (voiced ? 0.45 : 0.6)) { Unvoiced(); return; }
        int peak = -1;
        for (int L = lo; L <= hi; L++)
            if (corr[L] >= 0.88 * best && corr[L] >= corr[L - 1] && corr[L] >= corr[L + 1]) { peak = L; break; }
        if (peak < 0) return;
        double den = corr[peak - 1] - 2 * corr[peak] + corr[peak + 1];
        double frac = Math.Abs(den) > 1e-9 ? 0.5 * (corr[peak - 1] - corr[peak + 1]) / den : 0;
        double t = (peak + frac) * Dec;
        if (!voiced) hist[0] = hist[1] = hist[2] = t;
        hist[histAt++ % 3] = t;
        double a = hist[0], b = hist[1], c = hist[2];
        period = Math.Max(Math.Min(a, b), Math.Min(Math.Max(a, b), c)); // 가운데 값
        voiced = true;
    }

    void PlaceMarks()
    {
        if (!voiced) return;
        double T = period;
        if (marks.Count == 0)
        {
            double s = Math.Max(0, nIn - 2 * T - 2), best = -1;
            lastMark = s;
            for (double q = s - T; q < s; q++)
            {
                if (q < 0) continue;
                double v = Math.Abs(At(q));
                if (v > best) { best = v; lastMark = q; }
            }
            for (double q = lastMark - T; q > nOut - T && q > T; q -= T) marks.Insert(0, q);
            marks.Add(lastMark);
        }
        // 앞 주기와 모양이 가장 닮은 자리에 다음 표시를 둔다
        while (lastMark + 1.2 * T + T < nIn - 2)
        {
            double best = -2, at = lastMark + T;
            int span = (int)(0.15 * T);
            for (int k = -span; k <= span; k += 2)
            {
                double q = lastMark + T + k, s = 0, ea = 1e-9, eb = 1e-9;
                for (double i = -T * 0.5; i < T * 0.5; i += 4)
                {
                    double u = At(lastMark + i), v = At(q + i);
                    s += u * v; ea += u * u; eb += v * v;
                }
                s = s / Math.Sqrt(ea * eb) - 0.0004 * Math.Abs(k);
                if (s > best) { best = s; at = q; }
            }
            lastMark = at;
            marks.Add(at);
        }
    }
}

public class Biquad
{
    double b0, b1, b2, a1, a2, z1, z2;
    public double Do(double v)
    {
        double y = b0 * v + z1;
        z1 = b1 * v - a1 * y + z2;
        z2 = b2 * v - a2 * y;
        return y;
    }
    static Biquad Make(double freq, double q, bool high)
    {
        double w = 2 * Math.PI * freq / Shifter.Rate, c = Math.Cos(w), al = Math.Sin(w) / (2 * q), a0 = 1 + al;
        double k = high ? (1 + c) / 2 : (1 - c) / 2;
        Biquad b = new Biquad();
        b.b0 = k / a0; b.b1 = (high ? -2 * k : 2 * k) / a0; b.b2 = k / a0;
        b.a1 = -2 * c / a0; b.a2 = (1 - al) / a0;
        return b;
    }
    public static Biquad Low(double freq, double q) { return Make(freq, q, false); }
    public static Biquad High(double freq, double q) { return Make(freq, q, true); }
}
