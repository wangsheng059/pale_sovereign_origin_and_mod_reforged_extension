"""
Reproducible Procedural DSP Flight Audio Synthesizer for Battle Brothers Flight System (§8.1.3).

Generates 91 natural, organic, non-clipping 16-bit PCM WAV (44.1 kHz, Mono) files under:
    mod_src/art/flight_p4_34/staged/sounds/pale/flight/
  - 35 Action Sounds:
      takeoff_light_01..03, takeoff_heavy_01..03, wing_buffet_01..02,
      land_light_01..03, land_heavy_01..03,
      wingflap_light_01..04, wingflap_heavy_01..04,
      dive_wind_01..03, forced_land_01..03, crash_fall_01..03,
      wing_injury_tear_01..02, wing_injury_bone_01..02
  - 56 Species Vocalizations:
      eagle (idle 01..04, hurt 01..03, death 01..03, flee 01..02 = 12)
      gryphon (idle 01..04, hurt 01..03, death 01..03, flee 01..02 = 12)
      vulture (idle 01..03, hurt 01..02, death 01..02, flee 01 = 8)
      raven (idle 01..03, hurt 01..02, death 01..02, flee 01 = 8)
      crow_swarm (idle 01..03, hurt 01..02, death 01..02, flee 01 = 8)
      bat (idle 01..03, hurt 01..02, death 01..02, flee 01 = 8)

Also emits:
  - staged/THIRD_PARTY_NOTICES_flight_audio.md (100% original procedural DSP attribution)
  - sound_manifest.json (direct SoundTable & SpeciesVoices mapping for flight_visuals.nut)
"""

from __future__ import annotations

import json
import math
import wave
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np

SR = 44100


# ---------------------------------------------------------------------------
# 1. Core Zero-Dependency Acoustic DSP Primitives (Biquads, Formants, Envelopes)
# ---------------------------------------------------------------------------

def _time_axis(dur_sec: float) -> np.ndarray:
    n = max(64, int(round(dur_sec * SR)))
    return np.arange(n, dtype=np.float64) / float(SR)


def _adsr_env(
    n: int,
    attack_s: float = 0.015,
    decay_s: float = 0.08,
    sustain_lvl: float = 0.65,
    release_s: float = 0.14,
) -> np.ndarray:
    env = np.full(n, sustain_lvl, dtype=np.float64)
    na = max(1, min(n // 2, int(round(attack_s * SR))))
    nd = max(1, min(n - na, int(round(decay_s * SR))))
    nr = max(1, min(n - 1, int(round(release_s * SR))))

    # Smooth raised-cosine attack
    env[:na] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, na)))
    if nd > 1:
        env[na : na + nd] = np.linspace(1.0, sustain_lvl, nd)
    if nr > 1:
        start_r = max(na, n - nr)
        cur = env[start_r]
        env[start_r:] = cur * 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, n - start_r)))
    return env


def _one_pole_lp(x: np.ndarray, cutoff_hz: float) -> np.ndarray:
    """Fast vectorized FFT zero-phase / minimum-ringing Butterworth-order-2 spectral filter."""
    n = len(x)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    h = 1.0 / np.sqrt(1.0 + (freqs / max(20.0, cutoff_hz)) ** 4)
    return np.fft.irfft(np.fft.rfft(x) * h, n=n)


def _bandpass_fft(x: np.ndarray, f_center: float, bw_hz: float, order: int = 2) -> np.ndarray:
    """Smooth resonant formant / aerodynamic bandpass filter via frequency domain."""
    n = len(x)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    half_bw = max(15.0, bw_hz * 0.5)
    h = 1.0 / np.sqrt(1.0 + ((freqs - f_center) / half_bw) ** (2 * order))
    # Suppress sub-25 Hz rumble
    hp = freqs / np.sqrt(freqs * freqs + 30.0 * 30.0)
    return np.fft.irfft(np.fft.rfft(x) * (h * hp), n=n)


def _time_varying_whoosh(
    rng: np.random.Generator,
    n: int,
    f_curve: np.ndarray,
    bw_ratio: float = 0.55,
) -> np.ndarray:
    """
    Overlap-add short-time formant-swept pink noise for realistic wingbeat vortex
    displacement and accelerating Doppler dive wind-shear.
    """
    white = rng.standard_normal(n)
    # Pink-ish 1/f^0.7 base spectrum
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    pink_h = 1.0 / np.power(np.maximum(freqs, 25.0) / 100.0, 0.38)
    pink = np.fft.irfft(np.fft.rfft(white) * pink_h, n=n)

    win_len = 1024
    hop = 256
    window = np.hanning(win_len)
    out = np.zeros(n + win_len, dtype=np.float64)
    padded = np.pad(pink, (0, win_len))
    f_bins = np.fft.rfftfreq(win_len, d=1.0 / SR)

    pos = 0
    while pos < n:
        fc = float(f_curve[min(n - 1, pos + hop)])
        bw = max(35.0, fc * bw_ratio)
        h = 1.0 / np.sqrt(1.0 + ((f_bins - fc) / (bw * 0.5)) ** 4)
        seg = padded[pos : pos + win_len] * window
        filt = np.fft.irfft(np.fft.rfft(seg) * h, n=win_len)
        out[pos : pos + win_len] += filt * window
        pos += hop

    return out[:n]


def _syrinx_harmonic_source(
    t: np.ndarray,
    f0_curve: np.ndarray,
    harmonics: Sequence[Tuple[float, float]],
    roughness_hz: float = 0.0,
    roughness_depth: float = 0.0,
    rng: np.random.Generator | None = None,
) -> np.ndarray:
    """
    Avian syrinx / mammalian glottis nonlinear phase-integrated harmonic oscillator
    with optional dual-membrane amplitude roughness (corvid croak / leonine growl).
    """
    jitter = np.zeros_like(t)
    if rng is not None:
        raw_j = _one_pole_lp(rng.standard_normal(len(t)), 28.0)
        jitter = raw_j / max(1e-6, np.std(raw_j)) * 0.014
    inst_f = f0_curve * (1.0 + jitter)
    phase = 2.0 * math.pi * np.cumsum(inst_f) / float(SR)

    sig = np.zeros_like(t)
    for mult, amp in harmonics:
        # Nyquist guard so high harmonics never alias
        mask = (inst_f * mult) < (SR * 0.44)
        sig += np.where(mask, amp * np.sin(mult * phase + mult * 0.37), 0.0)

    if roughness_hz > 0.0 and roughness_depth > 0.0:
        mod_p = 2.0 * math.pi * roughness_hz * t
        mod = (1.0 - roughness_depth) + roughness_depth * (0.5 + 0.5 * np.sin(mod_p + 0.3 * np.sin(1.7 * mod_p)))
        sig *= mod

    # Gentle soft-clipping saturation mimicking vocal tract pressure nonlinearity
    return np.tanh(sig * 1.25)


def _finalize_and_save_wav(
    sig: np.ndarray,
    out_path: Path,
    target_dbfs: float = -4.2,
    fade_in_ms: float = 10.0,
    fade_out_ms: float = 32.0,
) -> dict:
    """
    Remove DC offset, apply smooth cosine boundary fades, peak-normalize strictly to
    target_dbfs in [-6.0, -3.0] dBFS, write 16-bit PCM 44.1 kHz Mono WAV, and audit.
    """
    assert -6.0 <= target_dbfs <= -3.0, f"target_dbfs {target_dbfs} outside [-6, -3] dBFS"
    y = np.asarray(sig, dtype=np.float64).copy()
    n = len(y)

    # 1) Remove DC offset before and after fade
    y -= float(np.mean(y))

    n_in = max(8, min(n // 4, int(round(fade_in_ms * 0.001 * SR))))
    n_out = max(16, min(n // 3, int(round(fade_out_ms * 0.001 * SR))))
    y[:n_in] *= 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, n_in)))
    y[-n_out:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, n_out)))

    # Re-zero interior DC while keeping endpoints pinned strictly at 0.0
    interior_w = np.ones(n, dtype=np.float64)
    interior_w[:n_in] = np.linspace(0.0, 1.0, n_in)
    interior_w[-n_out:] = np.linspace(1.0, 0.0, n_out)
    y -= float(np.sum(y)) / max(1.0, float(np.sum(interior_w))) * interior_w
    y[0] = 0.0
    y[-1] = 0.0

    peak = float(np.max(np.abs(y)))
    assert peak > 1e-7, f"Silent signal on {out_path.name}"
    target_lin = 10.0 ** (target_dbfs / 20.0)
    y = y * (target_lin / peak)

    pcm16 = np.clip(np.round(y * 32767.0), -32767, 32767).astype(np.int16)
    pcm16[0] = 0
    pcm16[-1] = 0

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(out_path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm16.tobytes())

    # Strict read-back audit
    actual_peak = float(np.max(np.abs(pcm16.astype(np.float64)))) / 32767.0
    actual_dbfs = 20.0 * math.log10(max(1e-9, actual_peak))
    actual_dc = abs(float(np.mean(pcm16.astype(np.float64))) / 32767.0)
    actual_rms_dbfs = 20.0 * math.log10(max(1e-9, float(np.sqrt(np.mean((pcm16.astype(np.float64) / 32767.0) ** 2)))))
    assert -6.05 <= actual_dbfs <= -2.95, f"Peak dBFS {actual_dbfs:.2f} out of gate on {out_path.name}"
    assert actual_dc < 5e-4, f"DC offset {actual_dc:.6f} too high on {out_path.name}"
    assert int(pcm16[0]) == 0 and int(pcm16[-1]) == 0

    return {
        "file": out_path.name,
        "duration_s": round(n / float(SR), 3),
        "peak_dbfs": round(actual_dbfs, 2),
        "rms_dbfs": round(actual_rms_dbfs, 2),
        "dc_offset": round(actual_dc, 6),
    }


# ---------------------------------------------------------------------------
# 2. Action Sound Synthesizers (35 WAVs: Light/Heavy Flaps, Takeoff, Land, Dive, Crash, Wing Injury)
# ---------------------------------------------------------------------------

def _wing_stroke_burst(
    rng: np.random.Generator,
    dur_s: float,
    heavy: bool,
    pitch_mult: float = 1.0,
) -> np.ndarray:
    t = _time_axis(dur_s)
    n = len(t)
    u = np.linspace(0.0, 1.0, n)

    if heavy:
        f_curve = (195.0 - 115.0 * (u ** 0.8)) * pitch_mult
        whoosh = _time_varying_whoosh(rng, n, f_curve, bw_ratio=0.78)
        sub_thump = np.sin(2.0 * math.pi * np.cumsum((78.0 - 34.0 * u) * pitch_mult) / SR) * np.exp(-u * 6.5) * 0.48
        leather = _bandpass_fft(rng.standard_normal(n), 640.0 * pitch_mult, 420.0) * np.exp(-((u - 0.24) ** 2) / 0.018) * 0.28
        env = _adsr_env(n, attack_s=0.035, decay_s=0.11, sustain_lvl=0.35, release_s=max(0.10, dur_s * 0.45))
        return (whoosh * 1.1 + sub_thump + leather) * env
    else:
        f_curve = (460.0 - 250.0 * (u ** 0.75)) * pitch_mult
        whoosh = _time_varying_whoosh(rng, n, f_curve, bw_ratio=0.85)
        # Crisp primary feather rustle micro-transients
        flutter = _bandpass_fft(rng.standard_normal(n), 1850.0 * pitch_mult, 1200.0)
        flutter *= (0.5 + 0.5 * np.sin(2.0 * math.pi * 26.0 * t)) * np.exp(-((u - 0.28) ** 2) / 0.025) * 0.26
        env = _adsr_env(n, attack_s=0.018, decay_s=0.07, sustain_lvl=0.28, release_s=max(0.08, dur_s * 0.45))
        return (whoosh + flutter) * env


def _place_at(dst: np.ndarray, src: np.ndarray, offset_s: float, gain: float = 1.0) -> None:
    i0 = max(0, int(round(offset_s * SR)))
    if i0 >= len(dst):
        return
    m = min(len(src), len(dst) - i0)
    dst[i0 : i0 + m] += src[:m] * gain


def _synth_action_sounds(out_dir: Path) -> Tuple[List[dict], Dict[str, List[str]]]:
    audits: List[dict] = []
    groups: Dict[str, List[str]] = {k: [] for k in [
        "takeoff_light", "takeoff_heavy", "wing_buffet",
        "land_light", "land_heavy", "wingflap_light", "wingflap_heavy",
        "dive_wind", "forced_land", "crash_fall",
        "wing_injury_tear", "wing_injury_bone",
    ]}
    rel_prefix = "sounds/pale/flight/"

    # 1) takeoff_light_01..03 & takeoff_heavy_01..03 (ground push-off + 2 vigorous wingstrokes)
    for heavy, key in [(False, "takeoff_light"), (True, "takeoff_heavy")]:
        for idx in range(1, 4):
            rng = np.random.default_rng(1000 + (100 if heavy else 0) + idx * 17)
            dur = (1.12 if heavy else 0.84) + (idx - 2) * 0.05
            t = _time_axis(dur)
            n = len(t)
            sig = np.zeros(n, dtype=np.float64)
            pm = 0.94 + idx * 0.045

            # Push-off earth thud + claw/talon grit
            thud_t = _time_axis(0.22 if heavy else 0.14)
            f_th = (92.0 if heavy else 155.0) * np.exp(-thud_t * 14.0)
            push = np.sin(2.0 * math.pi * np.cumsum(f_th) / SR) * np.exp(-thud_t * (12.0 if heavy else 18.0)) * 0.65
            grit = _bandpass_fft(rng.standard_normal(len(thud_t)), 950.0, 750.0) * np.exp(-thud_t * 20.0) * 0.35
            _place_at(sig, push + grit, 0.01, gain=0.85)

            # Two climbing wingbeats
            s1 = _wing_stroke_burst(rng, 0.44 if heavy else 0.32, heavy=heavy, pitch_mult=pm)
            s2 = _wing_stroke_burst(rng, 0.48 if heavy else 0.34, heavy=heavy, pitch_mult=pm * 1.06)
            _place_at(sig, s1, 0.08 if not heavy else 0.11, gain=1.0)
            _place_at(sig, s2, (0.39 if not heavy else 0.52) + idx * 0.015, gain=0.88)

            fn = f"{key}_0{idx}.wav"
            audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.8 - idx * 0.25))
            groups[key].append(rel_prefix + fn)

    # 2) wing_buffet_01..02 (massive shockwave double-gust for wild wyvern / gryphon / flamewing boss)
    for idx in range(1, 3):
        rng = np.random.default_rng(1300 + idx * 29)
        dur = 1.24 + idx * 0.06
        t = _time_axis(dur)
        n = len(t)
        sig = np.zeros(n, dtype=np.float64)
        gust_f = np.linspace(260.0, 85.0, n) * (0.96 + idx * 0.04)
        shock = _time_varying_whoosh(rng, n, gust_f, bw_ratio=0.95) * _adsr_env(n, 0.03, 0.18, 0.40, 0.48)
        sig += shock * 0.9
        _place_at(sig, _wing_stroke_burst(rng, 0.52, heavy=True, pitch_mult=0.86 + idx * 0.04), 0.04, 1.1)
        _place_at(sig, _wing_stroke_burst(rng, 0.54, heavy=True, pitch_mult=0.92 + idx * 0.04), 0.52, 0.95)
        fn = f"wing_buffet_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.5 - idx * 0.2))
        groups["wing_buffet"].append(rel_prefix + fn)

    # 3) land_light_01..03 & land_heavy_01..03 (air-brake flare + wing fold + talon/hoof ground touch)
    for heavy, key in [(False, "land_light"), (True, "land_heavy")]:
        for idx in range(1, 4):
            rng = np.random.default_rng(1500 + (100 if heavy else 0) + idx * 23)
            dur = (0.92 if heavy else 0.68) + (idx - 2) * 0.04
            t = _time_axis(dur)
            n = len(t)
            sig = np.zeros(n, dtype=np.float64)
            pm = 0.93 + idx * 0.04

            # Air-brake wing flare before touchdown
            flare = _wing_stroke_burst(rng, 0.38 if heavy else 0.26, heavy=heavy, pitch_mult=pm * 0.94)
            _place_at(sig, flare, 0.02, gain=0.85)

            # Touchdown thud + soil/gravel crunch + folded wing rustle
            td_t = _time_axis(0.36 if heavy else 0.24)
            f_imp = (82.0 if heavy else 140.0) * np.exp(-td_t * (11.0 if heavy else 16.0))
            thud = np.sin(2.0 * math.pi * np.cumsum(f_imp) / SR) * np.exp(-td_t * (10.0 if heavy else 15.0))
            soil = _bandpass_fft(rng.standard_normal(len(td_t)), 780.0 if heavy else 1350.0, 700.0) * np.exp(-td_t * 14.0) * 0.45
            fold_rustle = _bandpass_fft(rng.standard_normal(len(td_t)), 1650.0, 1100.0) * _adsr_env(len(td_t), 0.04, 0.06, 0.25, 0.12) * 0.28
            _place_at(sig, thud * (0.95 if heavy else 0.55) + soil + fold_rustle, 0.24 if not heavy else 0.34, gain=1.0)

            fn = f"{key}_0{idx}.wav"
            audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-4.1 - idx * 0.2))
            groups[key].append(rel_prefix + fn)

    # 4) wingflap_light_01..04 & wingflap_heavy_01..04 (single mid-air move / fly_over stroke)
    for heavy, key in [(False, "wingflap_light"), (True, "wingflap_heavy")]:
        for idx in range(1, 5):
            rng = np.random.default_rng(1800 + (100 if heavy else 0) + idx * 31)
            dur = (0.54 if heavy else 0.38) + (idx - 2) * 0.025
            sig = _wing_stroke_burst(rng, dur, heavy=heavy, pitch_mult=0.90 + idx * 0.05)
            fn = f"{key}_0{idx}.wav"
            audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-4.4 - idx * 0.2))
            groups[key].append(rel_prefix + fn)

    # 5) dive_wind_01..03 (~0.65s accelerating aerodynamic wind-shriek + rushing air shear)
    for idx in range(1, 4):
        rng = np.random.default_rng(2100 + idx * 37)
        dur = 0.64 + (idx - 2) * 0.04
        t = _time_axis(dur)
        n = len(t)
        u = np.linspace(0.0, 1.0, n)
        pm = 0.93 + idx * 0.05

        f_rush = (280.0 + 620.0 * (u ** 1.35) - 240.0 * np.maximum(0.0, u - 0.72) * 3.0) * pm
        rush = _time_varying_whoosh(rng, n, f_rush, bw_ratio=0.62)
        whistle_f = (760.0 + 880.0 * np.sin(u * math.pi * 0.82)) * pm
        whistle = _time_varying_whoosh(rng, n, whistle_f, bw_ratio=0.18) * 0.55
        env = _adsr_env(n, attack_s=0.06, decay_s=0.10, sustain_lvl=0.82, release_s=0.18)
        sig = (rush + whistle) * env
        fn = f"dive_wind_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.9 - idx * 0.2))
        groups["dive_wind"].append(rel_prefix + fn)

    # 6) forced_land_01..03 (exhausted stumbling uneven wingbeat + skidding earth drag)
    for idx in range(1, 4):
        rng = np.random.default_rng(2300 + idx * 41)
        dur = 0.98 + idx * 0.04
        t = _time_axis(dur)
        n = len(t)
        sig = np.zeros(n, dtype=np.float64)
        _place_at(sig, _wing_stroke_burst(rng, 0.28, heavy=True, pitch_mult=0.84 + idx * 0.03), 0.02, 0.75)
        _place_at(sig, _wing_stroke_burst(rng, 0.22, heavy=False, pitch_mult=0.78 + idx * 0.03), 0.22, 0.65)

        # Skidding dirt drag + 2 stumbling thuds
        skid_t = _time_axis(0.58)
        skid = _bandpass_fft(rng.standard_normal(len(skid_t)), 620.0 + idx * 45.0, 580.0)
        skid *= _adsr_env(len(skid_t), 0.02, 0.12, 0.45, 0.28) * 0.65
        for st_off, st_g in [(0.34, 0.85), (0.56, 0.60)]:
            bt = _time_axis(0.20)
            bth = np.sin(2.0 * math.pi * np.cumsum(95.0 * np.exp(-bt * 14.0)) / SR) * np.exp(-bt * 13.0)
            _place_at(sig, bth, st_off, st_g)
        _place_at(sig, skid, 0.34, 1.0)
        fn = f"forced_land_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.8 - idx * 0.2))
        groups["forced_land"].append(rel_prefix + fn)

    # 7) crash_fall_01..03 (heavy plummet body slam + earth crunch + metallic saddle/tack clatter)
    for idx in range(1, 4):
        rng = np.random.default_rng(2500 + idx * 43)
        dur = 1.08 + idx * 0.05
        t = _time_axis(dur)
        n = len(t)
        sig = np.zeros(n, dtype=np.float64)

        # Brief downward wind drop -> heavy body slam -> dirt burst -> metallic tack rings
        drop_t = _time_axis(0.18)
        drop_w = _time_varying_whoosh(rng, len(drop_t), np.linspace(540.0, 180.0, len(drop_t)), 0.7) * np.linspace(0.2, 1.0, len(drop_t))
        _place_at(sig, drop_w, 0.0, 0.55)

        slam_t = _time_axis(0.48)
        f_sl = (112.0 - 74.0 * (1.0 - np.exp(-slam_t * 9.0))) * (0.95 + idx * 0.03)
        slam = np.sin(2.0 * math.pi * np.cumsum(f_sl) / SR) * np.exp(-slam_t * 7.8) * 1.15
        crunch = _bandpass_fft(rng.standard_normal(len(slam_t)), 520.0, 520.0) * np.exp(-slam_t * 9.5) * 0.65
        _place_at(sig, slam + crunch, 0.14, 1.0)

        # Metallic saddle buckle / chain clinks (inharmonic damped modal partials)
        for ci, c_off in enumerate([0.21, 0.33 + idx * 0.02, 0.48]):
            ct = _time_axis(0.24)
            base_m = (1420.0 + ci * 310.0 + idx * 85.0)
            clink = (
                np.sin(2.0 * math.pi * base_m * ct) * np.exp(-ct * 28.0)
                + 0.65 * np.sin(2.0 * math.pi * (base_m * 1.53) * ct) * np.exp(-ct * 36.0)
                + 0.40 * np.sin(2.0 * math.pi * (base_m * 2.38) * ct) * np.exp(-ct * 44.0)
            )
            _place_at(sig, clink, c_off, 0.22 / (1.0 + ci * 0.35))

        fn = f"crash_fall_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.4 - idx * 0.2))
        groups["crash_fall"].append(rel_prefix + fn)

    # 8) wing_injury_tear_01..02 (fibrous wing-membrane rip) & wing_injury_bone_01..02 (hollow wing-bone crack)
    for idx in range(1, 3):
        rng = np.random.default_rng(2700 + idx * 47)
        dur = 0.56 + idx * 0.04
        t = _time_axis(dur)
        n = len(t)
        u = np.linspace(0.0, 1.0, n)
        # Rapid staccato fiber-tearing impulse train swept upward in frequency
        fiber_imp = (rng.uniform(0.0, 1.0, n) > (0.86 - 0.10 * np.sin(u * math.pi))).astype(np.float64) * rng.standard_normal(n)
        rip = _time_varying_whoosh(rng, n, 780.0 + 950.0 * u * (0.94 + idx * 0.07), bw_ratio=0.65)
        rip_fib = _bandpass_fft(fiber_imp, 1650.0 + idx * 180.0, 1300.0) * 1.4
        wet_snap = np.sin(2.0 * math.pi * np.cumsum(320.0 * np.exp(-t * 22.0)) / SR) * np.exp(-t * 20.0) * 0.55
        sig = (rip * 0.65 + rip_fib) * _adsr_env(n, 0.012, 0.08, 0.55, 0.20) + wet_snap
        fn = f"wing_injury_tear_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.9 - idx * 0.2))
        groups["wing_injury_tear"].append(rel_prefix + fn)

    for idx in range(1, 3):
        rng = np.random.default_rng(2800 + idx * 53)
        dur = 0.52 + idx * 0.04
        t = _time_axis(dur)
        n = len(t)
        sig = np.zeros(n, dtype=np.float64)
        # Primary hollow bone fracture crack + secondary splinter snaps
        snaps = [(0.02, 1.0, 720.0), (0.085 + idx * 0.015, 0.62, 1140.0), (0.17, 0.38, 1560.0)]
        for s_off, s_gain, f_res in snaps:
            st = _time_axis(0.18)
            burst = rng.standard_normal(len(st)) * np.exp(-st * 65.0)
            modal = (
                _bandpass_fft(burst, f_res * (0.95 + idx * 0.05), 360.0) * 1.6
                + _bandpass_fft(burst, f_res * 2.15, 520.0) * 1.1
                + np.sin(2.0 * math.pi * (f_res * 0.42) * st) * np.exp(-st * 38.0) * 0.45
            )
            _place_at(sig, modal, s_off, s_gain)
        fn = f"wing_injury_bone_0{idx}.wav"
        audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=-3.7 - idx * 0.2))
        groups["wing_injury_bone"].append(rel_prefix + fn)

    return audits, groups


# ---------------------------------------------------------------------------
# 3. Species Vocalization Synthesizers (56 WAVs across 6 Species Families)
# ---------------------------------------------------------------------------

def _synth_eagle_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """Piercing natural raptor syrinx whistle-cry (1.8-3.1 kHz formant glide + breath air)."""
    pm = 0.94 + idx * 0.035
    if mode == "idle":
        dur = 0.92 + (idx % 2) * 0.14
        t = _time_axis(dur)
        n = len(t)
        u = np.linspace(0.0, 1.0, n)
        f0 = (2350.0 + 340.0 * np.exp(-((u - 0.14) ** 2) / 0.012) - 780.0 * (u ** 1.25)) * pm
        f0 += 36.0 * np.sin(2.0 * math.pi * 17.0 * t) * u
        src = _syrinx_harmonic_source(t, f0, [(1.0, 1.0), (2.0, 0.42), (3.0, 0.16)], 48.0, 0.16, rng)
        tract = _bandpass_fft(src, 2250.0 * pm, 1300.0) + 0.35 * _bandpass_fft(src, 4100.0 * pm, 1400.0)
        breath = _bandpass_fft(rng.standard_normal(n), 2500.0 * pm, 1400.0) * 0.16
        return (tract + breath) * _adsr_env(n, 0.035, 0.12, 0.72, 0.34)
    elif mode == "hurt":
        dur = 0.48 + idx * 0.04
        t = _time_axis(dur)
        n = len(t)
        u = np.linspace(0.0, 1.0, n)
        f0 = (2750.0 - 1150.0 * (u ** 0.7)) * pm
        src = _syrinx_harmonic_source(t, f0, [(1.0, 1.0), (2.0, 0.55), (3.0, 0.25)], 78.0, 0.38, rng)
        rasp = _bandpass_fft(rng.standard_normal(n), 2400.0, 1600.0) * 0.28
        return (_bandpass_fft(src, 2400.0 * pm, 1600.0) + rasp) * _adsr_env(n, 0.012, 0.08, 0.52, 0.20)
    elif mode == "death":
        dur = 1.06 + idx * 0.06
        t = _time_axis(dur)
        n = len(t)
        u = np.linspace(0.0, 1.0, n)
        f0 = (2420.0 - 1420.0 * (u ** 0.85)) * pm * (1.0 - 0.06 * np.sin(2.0 * math.pi * 11.0 * t))
        src = _syrinx_harmonic_source(t, f0, [(1.0, 1.0), (2.0, 0.46), (3.0, 0.18)], 56.0, 0.34, rng)
        breath = _bandpass_fft(rng.standard_normal(n), 1500.0, 1100.0) * 0.24
        return (_bandpass_fft(src, 1850.0 * pm, 1500.0) + breath) * _adsr_env(n, 0.02, 0.18, 0.45, 0.52)
    else:  # flee: rapid urgent double-ki-ki + quick wing flutter
        dur = 0.74 + idx * 0.04
        sig = np.zeros(int(round(dur * SR)), dtype=np.float64)
        for ci, off in enumerate([0.02, 0.27]):
            ct = _time_axis(0.24)
            cu = np.linspace(0.0, 1.0, len(ct))
            cf0 = (2560.0 - 620.0 * cu) * pm * (1.0 + ci * 0.04)
            cs = _syrinx_harmonic_source(ct, cf0, [(1.0, 1.0), (2.0, 0.40)], 52.0, 0.20, rng)
            _place_at(sig, _bandpass_fft(cs, 2400.0, 1300.0) * _adsr_env(len(ct), 0.015, 0.05, 0.55, 0.10), off, 1.0 - ci * 0.12)
        _place_at(sig, _wing_stroke_burst(rng, 0.30, heavy=False, pitch_mult=1.15), 0.34, 0.42)
        return sig


def _synth_gryphon_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """Hybrid dual-tract predator voice: deep leonine chest roar + commanding raptor screech (§8.1.3)."""
    pm = 0.93 + idx * 0.035
    if mode == "idle":
        dur = 1.15 + (idx % 2) * 0.12
    elif mode == "hurt":
        dur = 0.64 + idx * 0.04
    elif mode == "death":
        dur = 1.32 + idx * 0.07
    else:
        dur = 0.88 + idx * 0.05

    t = _time_axis(dur)
    n = len(t)
    u = np.linspace(0.0, 1.0, n)

    # Layer A: Leonine sub-glottal chest growl/roar (125-210 Hz + 32 Hz vocal-fold subharmonic growl)
    f_lion = (185.0 + 38.0 * np.sin(u * math.pi * 0.8) - (75.0 * u if mode == "death" else 28.0 * u)) * pm
    lion_src = _syrinx_harmonic_source(
        t, f_lion,
        [(1.0, 1.0), (1.5, 0.45), (2.0, 0.82), (3.0, 0.56), (4.0, 0.34), (5.0, 0.20)],
        roughness_hz=34.0, roughness_depth=0.52, rng=rng,
    )
    lion_tract = _bandpass_fft(lion_src, 340.0 * pm, 320.0) + 0.55 * _bandpass_fft(lion_src, 820.0 * pm, 480.0)
    roar_air = _bandpass_fft(rng.standard_normal(n), 480.0, 420.0) * 0.32

    # Layer B: Lower-pitched fierce eagle crest shriek (1320 -> 860 Hz)
    f_eagle = (1480.0 - (680.0 if mode == "death" else 420.0) * (u ** 0.85)) * pm
    eagle_src = _syrinx_harmonic_source(t, f_eagle, [(1.0, 1.0), (2.0, 0.48), (3.0, 0.22)], 58.0, 0.28, rng)
    eagle_tract = _bandpass_fft(eagle_src, 1450.0 * pm, 950.0)

    env_l = _adsr_env(n, 0.04 if mode != "hurt" else 0.015, 0.14, 0.68 if mode != "death" else 0.42, dur * 0.42)
    env_e = _adsr_env(n, 0.025 if mode != "hurt" else 0.010, 0.12, 0.52, dur * 0.48)
    mix = (lion_tract + roar_air) * env_l * 0.78 + eagle_tract * env_e * (0.62 if mode != "death" else 0.46)
    return mix


def _synth_vulture_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """Hoarse, breathy scavenger throat croak-hiss (§8.1.3: '秃鹫嘶哑喉音')."""
    pm = 0.94 + idx * 0.05
    dur = {"idle": 0.76, "hurt": 0.46, "death": 0.94, "flee": 0.66}[mode] + idx * 0.04
    t = _time_axis(dur)
    n = len(t)
    u = np.linspace(0.0, 1.0, n)

    f0 = (440.0 + 70.0 * np.exp(-u * 6.0) - (170.0 if mode == "death" else 95.0) * u) * pm
    croak = _syrinx_harmonic_source(
        t, f0, [(1.0, 0.85), (2.0, 1.0), (3.0, 0.72), (4.0, 0.45), (5.0, 0.25)],
        roughness_hz=64.0, roughness_depth=0.68, rng=rng,
    )
    hiss = _time_varying_whoosh(rng, n, np.linspace(1450.0, 920.0, n) * pm, bw_ratio=0.65) * 0.52
    throat = _bandpass_fft(croak, 780.0 * pm, 560.0) + 0.5 * _bandpass_fft(croak, 1680.0 * pm, 720.0)
    env = _adsr_env(n, 0.02 if mode != "hurt" else 0.01, 0.09, 0.54, dur * 0.44)
    return (throat * 0.75 + hiss) * env


def _single_corvid_caw(
    rng: np.random.Generator,
    dur_s: float,
    base_f0: float,
    formants: Tuple[float, float],
    rough_hz: float = 74.0,
    drop_ratio: float = 0.28,
) -> np.ndarray:
    t = _time_axis(dur_s)
    n = len(t)
    u = np.linspace(0.0, 1.0, n)
    f0 = base_f0 * (1.0 + 0.08 * np.sin(u * math.pi) - drop_ratio * (u ** 1.4))
    src = _syrinx_harmonic_source(
        t, f0,
        [(1.0, 0.70), (2.0, 1.0), (3.0, 0.92), (4.0, 0.68), (5.0, 0.44), (6.0, 0.26)],
        roughness_hz=rough_hz, roughness_depth=0.62, rng=rng,
    )
    rasp = _bandpass_fft(rng.standard_normal(n), formants[1], 750.0) * 0.22
    tract = _bandpass_fft(src, formants[0], 460.0) + 0.72 * _bandpass_fft(src, formants[1], 680.0)
    env = _adsr_env(n, 0.016, 0.06, 0.64, dur_s * 0.38)
    return (tract + rasp) * env


def _synth_raven_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """Solitary deep northern Frost Raven 'kraa-krrk' resonant caw + subtle icy bill click."""
    pm = 0.93 + idx * 0.045
    if mode == "idle":
        dur = 0.78 + idx * 0.06
        sig = np.zeros(int(round(dur * SR)), dtype=np.float64)
        c1 = _single_corvid_caw(rng, 0.42, 315.0 * pm, (920.0 * pm, 1780.0 * pm), rough_hz=68.0, drop_ratio=0.24)
        _place_at(sig, c1, 0.02, 1.0)
        if idx >= 2:
            c2 = _single_corvid_caw(rng, 0.28, 295.0 * pm, (880.0 * pm, 1690.0 * pm), rough_hz=72.0, drop_ratio=0.30)
            _place_at(sig, c2, 0.46, 0.72)
        return sig
    elif mode == "hurt":
        return _single_corvid_caw(rng, 0.42 + idx * 0.03, 410.0 * pm, (1120.0 * pm, 2150.0 * pm), rough_hz=88.0, drop_ratio=0.38)
    elif mode == "death":
        dur = 0.92 + idx * 0.05
        sig = _single_corvid_caw(rng, dur, 330.0 * pm, (860.0 * pm, 1620.0 * pm), rough_hz=58.0, drop_ratio=0.52)
        # Subtle dry bone click tail for undead frost raven
        bt = _time_axis(0.14)
        bclick = _bandpass_fft(rng.standard_normal(len(bt)) * np.exp(-bt * 55.0), 1320.0, 500.0) * 0.35
        _place_at(sig, bclick, dur * 0.62, 0.55)
        return sig
    else:
        return _single_corvid_caw(rng, 0.50, 385.0 * pm, (1060.0 * pm, 2020.0 * pm), rough_hz=82.0, drop_ratio=0.20)


def _synth_crow_swarm_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """Multi-bird Barrow Crows murder chorus (4-6 staggered overlapping crows + light wing rustles)."""
    dur = {"idle": 1.22, "hurt": 0.74, "death": 1.28, "flee": 0.96}[mode] + idx * 0.05
    sig = np.zeros(int(round(dur * SR)), dtype=np.float64)
    n_birds = 5 if mode in ("idle", "flee") else (4 if mode == "hurt" else 6)

    for bi in range(n_birds):
        off = bi * (dur * 0.13) + float(rng.uniform(0.0, 0.045))
        caw_d = float(rng.uniform(0.24, 0.38)) if mode != "death" else float(rng.uniform(0.30, 0.48))
        bf0 = float(rng.uniform(430.0, 590.0)) * (0.86 if mode == "death" else 1.0)
        drop = 0.46 if mode == "death" else (0.34 if mode == "hurt" else 0.22)
        caw = _single_corvid_caw(rng, caw_d, bf0, (1240.0 + bi * 70.0, 2380.0 + bi * 90.0), rough_hz=84.0 + bi * 5.0, drop_ratio=drop)
        gain = (0.88 - bi * 0.09) if mode == "death" else float(rng.uniform(0.58, 0.95))
        _place_at(sig, caw, off, gain)

    # Subtle flock feather flutter bed underneath
    flap = _wing_stroke_burst(rng, min(0.45, dur * 0.5), heavy=False, pitch_mult=1.35)
    _place_at(sig, flap, 0.10, 0.32)
    return sig


def _synth_bat_call(rng: np.random.Generator, mode: str, idx: int) -> np.ndarray:
    """High chiropteran fanged squeak-chitter & echolocation clicks (2.2-5.8 kHz natural audible band)."""
    pm = 0.94 + idx * 0.045
    if mode == "idle":
        dur = 0.68 + idx * 0.05
        sig = np.zeros(int(round(dur * SR)), dtype=np.float64)
        n_chirps = 3 + (idx % 2)
        for ci in range(n_chirps):
            ct = _time_axis(0.11 + (ci % 2) * 0.03)
            cu = np.linspace(0.0, 1.0, len(ct))
            cf0 = (4200.0 - 1650.0 * (cu ** 0.75) + ci * 180.0) * pm
            sq = _syrinx_harmonic_source(ct, cf0, [(1.0, 1.0), (2.0, 0.32)], 95.0, 0.24, rng)
            sq = _bandpass_fft(sq, 3400.0 * pm, 2200.0) * _adsr_env(len(ct), 0.008, 0.03, 0.45, 0.045)
            _place_at(sig, sq, 0.03 + ci * 0.145 + float(rng.uniform(0.0, 0.02)), 0.85 if ci == 1 else 0.68)
        return sig
    elif mode == "hurt":
        dur = 0.44 + idx * 0.04
        t = _time_axis(dur)
        u = np.linspace(0.0, 1.0, len(t))
        f0 = (4650.0 - 2100.0 * (u ** 0.65)) * pm
        sq = _syrinx_harmonic_source(t, f0, [(1.0, 1.0), (2.0, 0.40)], 115.0, 0.42, rng)
        hiss = _bandpass_fft(rng.standard_normal(len(t)), 3600.0, 2200.0) * 0.34
        return (_bandpass_fft(sq, 3500.0 * pm, 2400.0) + hiss) * _adsr_env(len(t), 0.008, 0.06, 0.48, 0.18)
    elif mode == "death":
        dur = 0.84 + idx * 0.05
        t = _time_axis(dur)
        u = np.linspace(0.0, 1.0, len(t))
        f0 = (4100.0 - 2550.0 * (u ** 0.82)) * pm * (1.0 + 0.04 * np.sin(2.0 * math.pi * 24.0 * t))
        sq = _syrinx_harmonic_source(t, f0, [(1.0, 1.0), (2.0, 0.36)], 86.0, 0.38, rng)
        sig = _bandpass_fft(sq, 2850.0 * pm, 2200.0) * _adsr_env(len(t), 0.012, 0.14, 0.40, 0.42)
        _place_at(sig, _wing_stroke_burst(rng, 0.28, heavy=False, pitch_mult=1.28), 0.22, 0.35)
        return sig
    else:  # flee
        dur = 0.62
        sig = np.zeros(int(round(dur * SR)), dtype=np.float64)
        for ci in range(4):
            ct = _time_axis(0.085)
            cu = np.linspace(0.0, 1.0, len(ct))
            sq = _syrinx_harmonic_source(ct, (4500.0 - 1400.0 * cu) * pm, [(1.0, 1.0), (2.0, 0.28)], 90.0, 0.2, rng)
            _place_at(sig, _bandpass_fft(sq, 3600.0, 2000.0) * _adsr_env(len(ct), 0.006, 0.02, 0.5, 0.03), 0.02 + ci * 0.11, 0.9 - ci * 0.12)
        _place_at(sig, _wing_stroke_burst(rng, 0.28, heavy=False, pitch_mult=1.40), 0.18, 0.45)
        return sig


def _synth_species_voices(out_dir: Path) -> Tuple[List[dict], Dict[str, Dict[str, List[str]]]]:
    audits: List[dict] = []
    rel_prefix = "sounds/pale/flight/"
    species_plan = [
        ("eagle",      _synth_eagle_call,      {"idle": 4, "hurt": 3, "death": 3, "flee": 2}, 4000),
        ("gryphon",    _synth_gryphon_call,    {"idle": 4, "hurt": 3, "death": 3, "flee": 2}, 5000),
        ("vulture",    _synth_vulture_call,    {"idle": 3, "hurt": 2, "death": 2, "flee": 1}, 6000),
        ("raven",      _synth_raven_call,      {"idle": 3, "hurt": 2, "death": 2, "flee": 1}, 7000),
        ("crow_swarm", _synth_crow_swarm_call, {"idle": 3, "hurt": 2, "death": 2, "flee": 1}, 8000),
        ("bat",        _synth_bat_call,        {"idle": 3, "hurt": 2, "death": 2, "flee": 1}, 9000),
    ]

    voice_files: Dict[str, Dict[str, List[str]]] = {}
    for sp_name, fn_synth, counts, seed0 in species_plan:
        voice_files[sp_name] = {"Idle": [], "Hurt": [], "Death": [], "Flee": []}
        for m_i, (mode, cnt) in enumerate(counts.items()):
            cap_key = mode.capitalize()
            for idx in range(1, cnt + 1):
                rng = np.random.default_rng(seed0 + m_i * 100 + idx * 19)
                sig = fn_synth(rng, mode, idx)
                target_db = -4.5 if mode == "idle" else (-3.7 if mode in ("hurt", "death") else -4.2)
                fn = f"{sp_name}_{mode}_0{idx}.wav"
                audits.append(_finalize_and_save_wav(sig, out_dir / fn, target_dbfs=target_db - (idx - 1) * 0.18))
                voice_files[sp_name][cap_key].append(rel_prefix + fn)

    return audits, voice_files


# ---------------------------------------------------------------------------
# 4. Public Entry Point + Manifest & Third-Party Attribution Staging
# ---------------------------------------------------------------------------

def build_all_flight_audio(staged_dir: Path, meta_dir: Path) -> dict:
    wav_dir = staged_dir / "sounds/pale/flight"
    wav_dir.mkdir(parents=True, exist_ok=True)

    act_audits, act_groups = _synth_action_sounds(wav_dir)
    voc_audits, voc_groups = _synth_species_voices(wav_dir)
    all_audits = act_audits + voc_audits

    # Direct drop-in SoundTable & SpeciesVoices mapping for flight_visuals.nut (§8.1.3)
    manifest = {
        "format": "16-bit PCM WAV, 44100 Hz, Mono",
        "total_wav_count": len(all_audits),
        "action_wav_count": len(act_audits),
        "species_voice_wav_count": len(voc_audits),
        "peak_dbfs_range": [
            min(a["peak_dbfs"] for a in all_audits),
            max(a["peak_dbfs"] for a in all_audits),
        ],
        "max_dc_offset": max(a["dc_offset"] for a in all_audits),
        "action_groups": act_groups,
        "flight_visuals_SoundTable": {
            "takeoff":          {"Files": act_groups["takeoff_light"] + act_groups["takeoff_heavy"], "LightFiles": act_groups["takeoff_light"], "HeavyFiles": act_groups["takeoff_heavy"], "Volume": 1.0, "Pitch": 1.0},
            "takeoff_light":    {"Files": act_groups["takeoff_light"], "Volume": 0.95, "Pitch": 1.0},
            "takeoff_heavy":    {"Files": act_groups["takeoff_heavy"], "Volume": 1.05, "Pitch": 1.0},
            "wing_buffet":      {"Files": act_groups["wing_buffet"] + act_groups["takeoff_heavy"][:1], "Volume": 1.15, "Pitch": 0.92},
            "land":             {"Files": act_groups["land_light"] + act_groups["land_heavy"], "LightFiles": act_groups["land_light"], "HeavyFiles": act_groups["land_heavy"], "Volume": 1.0, "Pitch": 1.0},
            "land_light":       {"Files": act_groups["land_light"], "Volume": 0.95, "Pitch": 1.0},
            "land_heavy":       {"Files": act_groups["land_heavy"], "Volume": 1.05, "Pitch": 1.0},
            "move":             {"Files": act_groups["wingflap_light"] + act_groups["wingflap_heavy"], "LightFiles": act_groups["wingflap_light"], "HeavyFiles": act_groups["wingflap_heavy"], "Volume": 0.60, "Pitch": 1.0},
            "move_light":       {"Files": act_groups["wingflap_light"], "Volume": 0.58, "Pitch": 1.0},
            "move_heavy":       {"Files": act_groups["wingflap_heavy"], "Volume": 0.64, "Pitch": 1.0},
            "dive_bird":        {"Files": voc_groups["eagle"]["Idle"][:2] + act_groups["dive_wind"][:1], "Volume": 0.95, "Pitch": 1.0},
            "dive_gryphon":     {"Files": voc_groups["gryphon"]["Idle"][:2] + act_groups["dive_wind"][:1], "Volume": 0.98, "Pitch": 1.0},
            "dive_other":       {"Files": act_groups["dive_wind"], "Volume": 0.92, "Pitch": 1.0},
            "forced_landing":   {"Files": act_groups["forced_land"], "Volume": 1.02, "Pitch": 0.95},
            "crash_fall":       {"Files": act_groups["crash_fall"], "Volume": 1.05, "Pitch": 1.0},
            "wing_injury_living": {"Files": act_groups["wing_injury_tear"], "Volume": 0.95, "Pitch": 1.0},
            "wing_injury_bone":   {"Files": act_groups["wing_injury_bone"], "Volume": 0.95, "Pitch": 0.96},
            "eagle_mark":       {"Files": voc_groups["eagle"]["Idle"][:2], "Volume": 0.90, "Pitch": 0.98},
        },
        "flight_visuals_SpeciesVoices": {
            "eagle":        {"Pitch": 0.98, **voc_groups["eagle"]},
            "frost_eagle":  {"Pitch": 0.91, **voc_groups["eagle"]},
            "gryphon":      {"Pitch": 0.96, **voc_groups["gryphon"]},
            "vulture":      {"Pitch": 1.00, **voc_groups["vulture"]},
            "raven":        {"Pitch": 1.00, **voc_groups["raven"]},
            "frost_raven":  {"Pitch": 0.94, **voc_groups["raven"]},
            "barrow_crows": {"Pitch": 1.00, **voc_groups["crow_swarm"]},
            "crow_swarm":   {"Pitch": 1.00, **voc_groups["crow_swarm"]},
            "bat":          {"Pitch": 1.02, **voc_groups["bat"]},
            "vampiric_bat": {"Pitch": 0.96, **voc_groups["bat"]},
        },
        "files": all_audits,
    }

    meta_dir.mkdir(parents=True, exist_ok=True)
    (meta_dir / "sound_manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    (staged_dir / "sounds/pale/flight/sound_manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")

    notice_md = """# Third-Party & Original Asset Notice — Flight System Custom Audio (`sounds/pale/flight/`)

- **Origin**: 100% Original Procedural Digital Signal Processing (DSP) Synthesis
- **Generator**: `mod_src/art/flight_p4_34/build_flight_audio.py` (deterministic NumPy physical/formant acoustic synthesis; zero external samples, zero third-party recordings, zero AI cloud audio models)
- **Format**: 16-bit Linear PCM WAV, 44,100 Hz, Mono, peak-normalized to `-6.0 dBFS .. -3.0 dBFS`, zero DC offset, raised-cosine boundary fades
- **Asset Count**: 91 `.wav` files (`35` flight action sounds + `56` species vocalizations across Eagle/Frost-Eagle, Gryphon, Vulture, Frost-Raven, Barrow-Crows Swarm, and Giant/Vampiric Bat)
- **Redistribution License**: Created specifically for the *Pale Sovereign & Flight Extension* mod; free of any third-party copyright restrictions.
"""
    (staged_dir / "THIRD_PARTY_NOTICES_flight_audio.md").write_text(notice_md, encoding="utf-8")
    (meta_dir / "THIRD_PARTY_NOTICES_flight_audio.md").write_text(notice_md, encoding="utf-8")
    return manifest


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    res = build_all_flight_audio(here / "staged", here)
    print(
        f"Generated {res['total_wav_count']} WAVs ({res['action_wav_count']} action + {res['species_voice_wav_count']} voices), "
        f"peak dBFS in {res['peak_dbfs_range']}, max DC={res['max_dc_offset']}"
    )
