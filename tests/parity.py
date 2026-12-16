#!/usr/bin/env python3
"""맥판과 윈도판이 같은 소리를 내는지 본다. 파이썬 기본 기능만 쓴다.

  parity.py make 넣을.wav                 사람 목소리와 비슷한 시험 소리(높이가 오르내리는 소리 + 숨소리 + 조용한 곳)를 만든다
  parity.py compare 윈도.wav 맥.wav        두 결과의 차이가 사람 귀에 안 들릴 만큼(-50dB 아래) 작은지 본다
  parity.py pitch 넣을.wav 나온.wav 배율    높낮이가 배율만큼 바뀌었는지 본다
"""
import array, math, random, sys, wave

RATE = 48000


def read(path):
    with wave.open(path) as w:
        assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (RATE, 1, 2), path
        return array.array("h", w.readframes(w.getnframes()))


def make(path):
    rng, out, phase = random.Random(7), array.array("h"), 0.0
    for i in range(RATE * 6):
        t = i / RATE
        part = t % 2
        if part < 1.4:  # 목청소리: 110~190Hz 로 오르내림
            phase += (150 + 40 * math.sin(2 * math.pi * 0.6 * t)) / RATE
            v = sum(math.sin(2 * math.pi * h * phase) / h for h in range(1, 16)) * 0.16 * min(1, part / 0.05, (1.4 - part) / 0.05)
        elif part < 1.7:  # 숨소리
            v = rng.uniform(-0.05, 0.05)
        else:
            v = 0.0
        out.append(int(max(-1, min(1, v)) * 32767))
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(out.tobytes())


def compare(a, b):
    x, y = read(a), read(b)
    assert len(x) == len(y), (len(x), len(y))
    sig = sum(v * v for v in x)
    err = sum((v - u) ** 2 for v, u in zip(x, y))
    db = 10 * math.log10(max(err, 1e-9) / sig)
    print(f"samples={len(x)} max_diff={max(abs(v - u) for v, u in zip(x, y))}/32767 diff={db:.1f}dB")
    return db < -50


def period(s, at):
    """at 부근 0.04초의 주기(표본 수) — 자기상관이 가장 큰 자리의 첫 봉우리"""
    W = 1920
    seg = s[at:at + W + 700]
    def c(L):
        q = p = r = 1e-9
        for i in range(0, W, 2):
            u, v = seg[i], seg[i + L]; q += u * v; p += u * u; r += v * v
        return q / math.sqrt(p * r)
    cs = {L: c(L) for L in range(80, 700)}
    top = max(cs.values())
    return next(L for L in range(81, 699) if cs[L] > 0.9 * top and cs[L] >= cs[L - 1] and cs[L] >= cs[L + 1])


def pitch(src, dst, ratio):
    x, y, ok = read(src), read(dst), True
    for sec in (0.5, 1.0, 2.6, 4.9):
        at = int(sec * RATE)
        got = period(x, at) / period(y, at + 2016)
        good = abs(got / ratio - 1) < 0.06
        ok &= good
        print(f"{sec}s ratio={got:.2f} want={ratio} {'ok' if good else 'BAD'}")
    return ok


if __name__ == "__main__":
    cmd, *a = sys.argv[1:]
    if cmd == "make": make(a[0])
    elif cmd == "compare": sys.exit(0 if compare(*a) else 1)
    elif cmd == "pitch": sys.exit(0 if pitch(a[0], a[1], float(a[2])) else 1)
    else: sys.exit(__doc__)
