"""升阶进化演出：生成光效贴图与配乐。用法：python build_assets.py [images|sounds]（默认全部）。

时间轴与 ui/mods/pale_promotion.js 的 TL 一致；变形节拍 swaps() 与前端 morphPhase() 是同一条公式，改一处要改两处。
配乐为原创合成，不含任何游戏的旋律或采样。
"""
import sys, wave
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.signal import fftconvolve, butter, sosfilt

ROOT = Path(__file__).resolve().parents[2] / "integration/pale_sovereign"
GFX, SND = ROOT / "gfx/ui/events", ROOT / "sounds/promo"
THEMES = {"gold": (255, 208, 112), "green": (112, 232, 132), "cyan": (92, 226, 244), "violet": (190, 122, 255)}
MORPH0, MORPH1, BURST = 1.9, 5.35, 5.75          # 秒


# ───────────── 贴图 ─────────────
def save(name, light, rgb, white=0.0):
    """light: 0–1 亮度图。越亮越接近白色，边缘保持主题色。"""
    light = np.clip(light, 0, 1)
    w = np.clip(light * white, 0, 1)[..., None]
    col = np.array(rgb, float)[None, None] * (1 - w) + 255 * w
    out = np.dstack([col, light * 255]).round().astype(np.uint8)
    Image.fromarray(out, "RGBA").save(GFX / f"pale_evo_{name}.png", optimize=True)


def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(float)
    return (x + .5) / w * 2 - 1, (y + .5) / h * 2 - 1


def images():
    for i, (t, rgb) in enumerate(THEMES.items()):
        rng = np.random.default_rng(71)
        x, y = grid(768, 768)
        r, a = np.hypot(x, y), np.arctan2(y, x)
        rays = np.zeros_like(r)
        for k in range(26):
            c = (k + rng.uniform(-.32, .32)) / 26 * 2 * np.pi - np.pi
            d = np.abs((a - c + np.pi) % (2 * np.pi) - np.pi)
            reach = rng.uniform(.62, 1.0)
            rays += rng.uniform(.35, 1) * np.exp(-(d / rng.uniform(.018, .062)) ** 2) * np.clip(1 - r / reach, 0, 1) ** 1.25
        save(f"rays_{t}", rays * np.clip(r / .10, 0, 1) * .80, rgb, .55)

        x, y = grid(320, 720)
        v = (y + 1) / 2                                                   # 0 顶，1 底
        body = .52 * np.exp(-(x / .30) ** 2) + .30 * np.exp(-(x / .60) ** 2) * (1 - np.abs(x)) + .22 * np.exp(-((np.abs(x) - .62) / .035) ** 2)
        for _ in range(9):
            body += rng.uniform(.05, .16) * np.exp(-((x - rng.uniform(-.55, .55)) / rng.uniform(.012, .03)) ** 2)
        fade = np.clip(v / .55, 0, 1) ** 1.5 * np.clip((1 - v) / .035, 0, 1) ** .6
        save(f"pillar_{t}", body * fade * np.clip((1 - np.abs(x)) / .12, 0, 1), rgb, .45)

        x, y = grid(96, 96)
        r = np.hypot(x, y)
        star = np.exp(-np.abs(x) * 26) * np.exp(-np.abs(y) * 3.6) + np.exp(-np.abs(y) * 26) * np.exp(-np.abs(x) * 3.6) + .9 * np.exp(-(r / .10) ** 2) + .25 * np.exp(-(r / .30) ** 2)
        save(f"star_{t}", star * np.clip((1 - r) / .25, 0, 1), rgb, .95)
        x, y = grid(48, 48)
        r = np.hypot(x, y)
        save(f"mote_{t}", (.95 * np.exp(-(r / .20) ** 2) + .42 * np.exp(-(r / .46) ** 2)) * np.clip((1 - r) / .3, 0, 1), rgb, .85)

        x, y = grid(512, 512)
        r = np.hypot(x, y)
        ring = np.exp(-((r - .88) / .016) ** 2) + .42 * np.exp(-((r - .88) / .05) ** 2) + .30 * np.clip((r - .35) / .53, 0, 1) ** 3 * (r < .88)
        save(f"wave_{t}", ring * np.clip((1 - r) / .06, 0, 1), rgb, .6)


# ───────────── 配乐 ─────────────
SR = 44100
RNG = np.random.default_rng(20261222)
NOTE = {n: i for i, n in enumerate(["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "Bb", "B"])}


def hz(name):
    return 440 * 2 ** ((NOTE[name[:-1]] + 12 * (int(name[-1]) + 1) - 69) / 12)


def tt(d):
    return np.arange(int(d * SR)) / SR


def env(t, d, a, r):
    return np.clip(t / a, 0, 1) * np.clip((d - t) / r, 0, 1)


def bell(f, d=2.2, bright=1.0):
    t = tt(d)
    parts = [(1, 1, 1), (2.0, .55, .7), (2.76, .34 * bright, .45), (4.07, .20 * bright, .30), (5.43, .13 * bright, .2), (8.1, .05 * bright, .1)]
    s = sum(a * np.exp(-t / (d * .30 * k)) * np.sin(2 * np.pi * f * m * t) for m, a, k in parts if f * m < 17000)
    return s * np.clip(t / .003, 0, 1) * np.clip((d - t) / .1, 0, 1)


def harmonic(f, d, shape, voices=3, spread=.0035, vib=.0035, rate=5.2):
    """shape(freq, k) 给出第 k 次谐波的幅度；多声部错相错音高，得到合奏的厚度。"""
    t, out = tt(d), 0
    for v in range(voices):
        det = 1 + spread * (v - (voices - 1) / 2)
        ph = 2 * np.pi * f * det * (t + vib / (2 * np.pi * rate) * np.sin(2 * np.pi * rate * (1 + .07 * v) * t + v * 2.1) * np.clip(t / .5, 0, 1)) + v * 1.7
        for k in range(1, 40):
            if f * k > 11000:
                break
            out = out + shape(f * k, k) * np.sin(k * ph + v * k * .9)
    return out / voices


def choir(f, d, a=.25, r=.5):
    ah = lambda q, k: (np.exp(-((q - 720) / 230) ** 2) + .62 * np.exp(-((q - 1180) / 260) ** 2) + .24 * np.exp(-((q - 2850) / 480) ** 2) + .10) / k ** .55
    return harmonic(f, d, ah, 5, .0045, .006) * env(tt(d), d, a, r)


def strings(f, d, a=.2, r=.35, trem=0.0):
    s = harmonic(f, d, lambda q, k: 1 / k ** 1.25 * np.exp(-q / 4200), 5, .005)
    return s * env(tt(d), d, a, r) * (1 - trem * (.5 + .5 * np.sin(2 * np.pi * 12.5 * tt(d))))


def brass(f, d, a=.035, r=.18):
    t = tt(d)
    soft = harmonic(f, d, lambda q, k: 1 / k ** 1.1 * np.exp(-q / 1500), 3, .003, .002)
    hard = harmonic(f, d, lambda q, k: 1 / k ** .72 * np.exp(-q / 3400), 3, .003, .002)
    b = np.clip(t / .07, 0, 1) * (.42 + .58 * np.exp(-t / .35))
    return (soft * (1 - .75 * b) + hard * .75 * b) * env(t, d, a, r)


def timpani(f, d=1.5):
    t = tt(d)
    ph = 2 * np.pi * np.cumsum(f * (1 + .22 * np.exp(-t / .03))) / SR
    thump = sosfilt(butter(2, 900, "low", fs=SR, output="sos"), RNG.standard_normal(t.size)) * np.exp(-t / .022)
    return (np.sin(ph) * np.exp(-t / .42) + .4 * np.sin(1.5 * ph) * np.exp(-t / .22) + .9 * thump) * np.clip((d - t) / .1, 0, 1)


def noise(d, lo, hi):
    return sosfilt(butter(2, [lo, hi], "band", fs=SR, output="sos"), RNG.standard_normal(int(d * SR)))


def riser(d, f0=260, f1=6200):
    """带通噪声由低扫到高。"""
    t = tt(d)
    out, bands = 0, np.geomspace(f0, f1, 9)
    for i, c in enumerate(bands):
        pos = i / 8 * d
        out = out + noise(d, c * .75, min(c * 1.35, 15000)) * np.exp(-((t - pos) / (d * .16)) ** 2)
    return out * (t / d) ** 1.6


def swaps():
    u = np.linspace(0, 1, 40001)
    h = 5.5 * u + 11.5 * u ** 3
    return [MORPH0 + (MORPH1 - MORPH0) * u[np.searchsorted(h, k + .5)] for k in range(17)]


class Mix:
    def __init__(self, start, length):
        self.t0, self.buf, self.send = start, np.zeros((int(length * SR), 2)), np.zeros((int(length * SR), 2))

    def add(self, at, sig, gain=1.0, pan=0.0, wet=.35):
        i = int(round((at - self.t0) * SR))
        sig = sig[:max(0, len(self.buf) - i)]
        st = np.outer(sig * gain, [np.cos((pan + 1) * np.pi / 4) * 1.414, np.sin((pan + 1) * np.pi / 4) * 1.414])
        self.buf[i:i + len(sig)] += st
        self.send[i:i + len(sig)] += st * wet

    def write(self, name, peak):
        t = tt(2.6)
        ir = np.stack([sosfilt(butter(1, 5200, "low", fs=SR, output="sos"), RNG.standard_normal(t.size)) for _ in range(2)], 1) * np.exp(-t / .62)[:, None] * np.clip(t / .012, 0, 1)[:, None]
        ir /= np.sqrt((ir ** 2).sum(0))
        wet = np.stack([fftconvolve(self.send[:, c], ir[:, c])[:len(self.buf)] for c in range(2)], 1)
        s = self.buf + wet
        s = sosfilt(butter(2, 28, "high", fs=SR, output="sos"), s, axis=0)
        s = np.tanh(s / np.abs(s).max() * 1.35) / np.tanh(1.35) * peak
        n = int(.25 * SR)
        s[-n:] *= np.linspace(1, 0, n)[:, None] ** 2
        with wave.open(str(SND / name), "wb") as w:
            w.setnchannels(2), w.setsampwidth(2), w.setframerate(SR)
            w.writeframes((s * 32767).round().astype("<i2").tobytes())
        print(name, round(len(s) / SR, 2), "s rms", round(float(np.sqrt((s ** 2).mean())), 3))


# 逐次升高的变形音：D 和声小调，越往后越高
SCALE = ["D4", "F4", "A4", "D5", "E5", "F5", "G5", "A5", "Bb5", "C#6", "D6", "E6", "F6", "G6", "A6", "Bb6", "C#7"]


def pulse(m, at, i):
    f, k = hz(SCALE[i]), i / 16
    m.add(at, bell(f, 1.3 - .7 * k, .8), .30 + .10 * k, (-.45 if i % 2 else .45), .5)
    m.add(at, bell(f * 1.5, .9 - .4 * k, .5), .10, (.45 if i % 2 else -.45), .5)
    d = .34 - .20 * k
    m.add(at - .03, noise(d, 500 + 900 * k, 2600 + 3200 * k) * np.sin(np.pi * np.clip(tt(d) / d, 0, 1)) ** 2, .16 + .10 * k, 0, .3)
    m.add(at, timpani(hz("D2") if i % 2 == 0 else hz("A2"), .5), .20 + .16 * k, 0, .15)


def sounds():
    sw = swaps()
    # 一：法阵展开，形体开始发光（0–1.9 秒）
    m = Mix(0, 3.4)
    m.add(0, timpani(hz("D2"), 1.8), .62)
    m.add(0, noise(1.5, 300, 5200) * np.exp(-tt(1.5) / .35) * np.clip(tt(1.5) / .06, 0, 1), .11, 0, .6)
    for i, n in enumerate(["D4", "A4", "D5", "F5", "A5", "D6", "F6", "A6"]):
        m.add(.12 + i * .085, bell(hz(n), 1.8, .7), .17, -.6 + i * .17, .6)
    for i, n in enumerate(["D3", "A3", "F4"]):
        m.add(.25, choir(hz(n), 2.2, .9, .55), .30, (i - 1) * .4, .55)
    m.add(1.0, riser(1.0, 400, 5000), .22, 0, .4)
    for i, n in enumerate(["A5", "D6", "E6", "A6"]):
        m.add(1.36 + i * .07, bell(hz(n), 1.2, 1.2), .12, .5 - i * .3, .7)
    m.write("pale_evo_1_awaken.wav", .72)
    # 二、三：新旧形态交替，节拍渐快、音阶渐高（1.9–5.75 秒）
    chords = [(1.75, 1.15, ["D3", "A3", "D4", "F4"]), (2.75, 1.0, ["Bb2", "F3", "D4", "F4"]), (3.6, .95, ["G2", "D3", "Bb3", "D4", "G4"]), (4.4, 1.3, ["A2", "E3", "A3", "C#4", "G4"])]
    for name, a, b, tail in (("pale_evo_2_morph.wav", 1.75, 3.62, 1.3), ("pale_evo_3_rise.wav", 3.62, 5.75, .55)):
        m = Mix(a, b - a + tail)
        for i, at in enumerate(sw):
            if a <= at - .03 < b - .03:
                pulse(m, at, i)
        for at, d, ns in chords:
            if a <= at + .16 < b:
                lift = .75 + .5 * (at - 1.75) / 3
                for i, n in enumerate(ns):
                    m.add(max(at, a), strings(hz(n), d + .15, .16, .3, .55), .20 * lift, (i - 1.5) * .35, .35)
                    m.add(max(at, a), choir(hz(n), d + .15, .3, .3), .13 * lift, (1.5 - i) * .3, .5)
        if name.startswith("pale_evo_3"):
            m.add(4.05, riser(1.66), .60, 0, .35)
            for i in range(14):                                            # 定音鼓滚奏
                m.add(4.75 + i * .066, timpani(hz("A2"), .4), .10 + .022 * i, 0, .1)
            i0 = int((5.69 - a) * SR)                                       # 爆发前收声，留一口气
            m.buf[i0:] *= np.exp(-tt((len(m.buf) - i0 + 1) / SR)[:len(m.buf) - i0] / .035)[:, None]
            m.send[i0:] *= 0
        m.write(name, .80 if "3_" in name else .74)
    # 四：揭晓。降六级—降七级—大调主和弦，三阶更长、更厚
    for tier in (2, 3):
        L = 4.6 if tier == 2 else 5.6
        m = Mix(0, L)
        m.add(0, timpani(hz("D2"), 2.2), 1.15, 0, .3)
        m.add(0, timpani(hz("D2") / 2 * 1.02, 1.6), .7, 0, .1)
        m.add(0, noise(2.6, 2600, 14000) * np.exp(-tt(2.6) / .62), .26, 0, .4)
        m.add(0, noise(.5, 90, 900) * np.exp(-tt(.5) / .09), .8, 0, .3)
        for i, n in enumerate(["D7", "A6", "F#6", "D6", "A5", "F#5"]):        # 下落星光
            m.add(.02 + i * .05, bell(hz(n), 1.8, 1.3), .15, -.7 + i * .28, .7)
        prog = [(.0, .92, ["D2", "D3", "A3", "D4", "F#4"]), (.92, .52, ["Bb1", "Bb2", "F3", "D4", "F4"]), (1.44, .52, ["C2", "C3", "G3", "E4", "G4"]), (1.96, L - 2.1, ["D2", "D3", "A3", "F#4", "A4"])]
        for at, d, ns in prog:
            for i, n in enumerate(ns):
                g = .20 if i else .30
                m.add(at, brass(hz(n), d + .06, .03, .22 if d < 1 else 1.3), g * (1 if d < 1 else .85), (i - 2) * .22, .35)
                m.add(at, strings(hz(n), d + .1, .06, .25 if d < 1 else 1.4), .15, (2 - i) * .3, .35)
                if tier == 3 or i > 2:
                    m.add(at, choir(hz(n) * (2 if i == 0 else 1), d + .1, .08, .3 if d < 1 else 1.5), .26 if tier == 3 else .15, (i - 2) * .3, .55)
            m.add(at, timpani(hz("D2") if d > .6 else hz(ns[0]) * 2, 1.2), .62, 0, .25)
        tune = [(.16, .14, "A4"), (.32, .14, "D5"), (.48, .42, "F#5"), (.92, .34, "F5"), (1.27, .16, "D5"), (1.44, .34, "G5"), (1.79, .16, "E5"), (1.96, L - 2.2, "A5")]
        if tier == 3:
            tune[-1:] = [(1.96, .5, "F#5"), (2.46, .24, "A5"), (2.72, L - 2.95, "D6")]
        for at, d, n in tune:
            m.add(at, brass(hz(n), d + .05, .02, .12 if d < 1 else 1.3), .42, .1, .4)
            m.add(at, bell(hz(n) * 2, 1.4), .13, -.2, .6)
            if tier == 3:
                m.add(at, brass(hz(n) / 2, d + .05, .02, .12 if d < 1 else 1.3), .20, -.35, .4)
        end = 1.96 if tier == 2 else 2.72
        m.add(end, noise(2.2, 3200, 14500) * np.exp(-tt(2.2) / .55), .17, 0, .4)
        m.add(end, timpani(hz("D2"), 1.8), .8, 0, .3)
        for i, n in enumerate(["D5", "F#5", "A5", "D6", "F#6", "A6", "D7"]):
            m.add(end + .06 + i * .075, bell(hz(n), 2.0, 1.1), .11, -.6 + i * .2, .7)
        m.write(f"pale_evo_4_reveal_t{tier}.wav", .86)


if __name__ == "__main__":
    which = sys.argv[1:] or ["images", "sounds"]
    if "images" in which:
        images()
    if "sounds" in which:
        sounds()
