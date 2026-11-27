"""Synthesize placeholder SFX (16-bit mono WAV, 22050 Hz) for
Clockwork and Spirits. No copyrighted audio — all sounds are generated
from sine/noise primitives. Run: python3 gen_sfx.py
"""
import math
import os
import wave

import numpy as np

SR = 22050
# Godot project layout: the sounds live in <project>/audio/ (loaded as
# res://audio/*.wav). The Flutter-era "../assets/audio" path is stale.
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "..", "audio")


def _env(n, attack=0.005, decay=None):
    """Simple attack/decay envelope (0..1)."""
    t = np.arange(n) / SR
    a = np.minimum(1.0, t / max(attack, 1e-4))
    if decay is None:
        decay = n / SR
    d = np.exp(-t / max(decay, 1e-3))
    return a * d


def _norm(x):
    peak = np.max(np.abs(x)) if x.size else 0.0
    if peak > 0.95:
        x = x * (0.95 / peak)
    return x


def _mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def _save(name, *parts):
    x = _mix(*parts)
    x = np.clip(_norm(x), -1.0, 1.0)
    pcm = (x * 32767).astype(np.int16)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(f"{name}.wav  {len(pcm)/SR:.2f}s")


def _tone(freqs, dur, decay=None, gain=0.5, sweep_to=None):
    """Sine(s) with optional linear pitch sweep (freqs: list of freqs)."""
    n = int(SR * dur)
    t = np.arange(n) / SR
    if sweep_to is not None:
        f0 = freqs[0]
        phase = 2 * np.pi * (f0 * t + (sweep_to - f0) * t * t / (2 * dur))
        sig = np.sin(phase)
    else:
        sig = sum(np.sin(2 * np.pi * f * t) for f in freqs) / max(len(freqs), 1)
    return gain * sig * _env(n, decay=decay)


def _brass(freqs, dur, decay=None, gain=0.4):
    """Brass-like tone: sine fundamental + 2nd/3rd harmonics, with a
    slightly slower attack than _tone so it reads as a horn, not a beep."""
    n = int(SR * dur)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for f in freqs:
        sig += (np.sin(2 * np.pi * f * t)
                + 0.35 * np.sin(2 * np.pi * 2 * f * t)
                + 0.15 * np.sin(2 * np.pi * 3 * f * t))
    sig /= max(len(freqs), 1)
    return gain * sig * _env(n, attack=0.02, decay=decay)


def _noise(dur, decay=None, gain=0.5, lowpass=0):
    """White noise, optionally smoothed (crude lowpass) for whoosh/boom."""
    n = int(SR * dur)
    rng = np.random.default_rng(1234)
    x = rng.standard_normal(n)
    for _ in range(lowpass):
        x = np.convolve(x, np.ones(8) / 8, mode="same")
    return gain * x * _env(n, decay=decay)


def _arp(notes, note_dur=0.09, decay=0.25, gain=0.4):
    """Ascending sine arpeggio."""
    parts = []
    for i, f in enumerate(notes):
        parts.append(_tone([f], note_dur + decay, decay=decay, gain=gain))
    # overlap: place each note note_dur apart
    total = int(SR * (note_dur * (len(notes) - 1) + note_dur + decay))
    out = np.zeros(total)
    for i, p in enumerate(parts):
        s = int(i * note_dur * SR)
        n = min(len(p), total - s)
        out[s:s + n] += p[:n]
    return out


def _laugh():
    """Mischievous chuckle: four short downward-swept 'heh' bursts,
    each with a breathy second harmonic, spaced ~0.13s apart."""
    out = np.zeros(int(SR * 0.9))
    for gap, f0, f1, dur in [(0.0, 330, 190, 0.10), (0.13, 310, 180, 0.10),
                             (0.26, 290, 170, 0.10), (0.39, 260, 150, 0.14)]:
        burst = _tone([f0], dur, decay=0.05, gain=0.5, sweep_to=f1)
        burst = burst + _tone([f0 * 2], dur, decay=0.05, gain=0.15,
                              sweep_to=f1 * 2)
        s = int(gap * SR)
        n = min(len(burst), len(out) - s)
        out[s:s + n] += burst[:n]
    return out


def build():
    os.makedirs(OUT, exist_ok=True)
    # --- tower attacks ---
    _save("attack_fire", _noise(0.25, decay=0.09, gain=0.7, lowpass=2)
         , _tone([110], 0.18, decay=0.07, gain=0.35, sweep_to=60))
    _save("attack_frost", _tone([1568, 2093], 0.4, decay=0.16, gain=0.35)
         , _tone([2637], 0.3, decay=0.12, gain=0.15))
    _save("attack_lightning",
          _noise(0.10, decay=0.03, gain=0.8)
         , _tone([3200], 0.16, decay=0.05, gain=0.3, sweep_to=900))
    _save("attack_physical", _tone([220, 587], 0.15, decay=0.05, gain=0.5)
         , _noise(0.05, decay=0.02, gain=0.4))
    _save("attack_magic", _arp([880, 1108, 1318], note_dur=0.07, decay=0.18))
    # --- active skills ---
    _save("skill_asgardLegion",
          _noise(0.9, decay=0.35, gain=0.8, lowpass=3)
         , _tone([800], 0.7, decay=0.25, gain=0.4, sweep_to=90)
         , _noise(0.12, decay=0.04, gain=0.7))
    _save("skill_fireBurst",
          _noise(0.8, decay=0.3, gain=0.85, lowpass=2)
         , _tone([90], 0.6, decay=0.25, gain=0.5, sweep_to=45))
    _save("skill_freeze",
          _arp([2093, 1760, 1568, 1318], note_dur=0.1, decay=0.3, gain=0.3))
    _save("skill_timeWarp",
          _tone([300], 0.7, decay=0.3, gain=0.4, sweep_to=2400)
         , _arp([1200, 1800], note_dur=0.15, decay=0.2, gain=0.2))
    _save("skill_scrapStorm",
          np.concatenate([_tone([520, 780], 0.12, decay=0.05, gain=0.4),
                          _tone([430, 640], 0.12, decay=0.05, gain=0.4),
                          _tone([610, 920], 0.12, decay=0.05, gain=0.4),
                          _tone([380, 570], 0.14, decay=0.06, gain=0.4)]))
    _save("skill_charm", _arp([659, 523, 784, 1046], note_dur=0.11, decay=0.25, gain=0.3))
    _save("skill_chimera",
          _noise(0.15, decay=0.05, gain=0.6)
         , np.concatenate([np.zeros(int(0.15 * SR)),
                            _tone([1568], 0.25, decay=0.12, gain=0.3),
                            _noise(0.25, decay=0.1, gain=0.5, lowpass=2)]))
    _save("skill_pushback",
          _tone([400], 0.5, decay=0.2, gain=0.45, sweep_to=80)
         , _noise(0.4, decay=0.15, gain=0.4, lowpass=2))
    # --- mob deaths ---
    _save("death_slime", _tone([300], 0.25, decay=0.09, gain=0.55, sweep_to=55))
    _save("death_golem",
          _tone([80], 0.4, decay=0.15, gain=0.7, sweep_to=40)
         , _noise(0.15, decay=0.06, gain=0.5, lowpass=3))
    _save("death_flying",
          _tone([1200], 0.4, decay=0.15, gain=0.35, sweep_to=380)
         , _tone([1800], 0.3, decay=0.12, gain=0.15, sweep_to=500))
    _save("death_boss",
          _tone([60], 0.9, decay=0.4, gain=0.8, sweep_to=30)
         , _noise(0.7, decay=0.3, gain=0.6, lowpass=3))
    # --- events / UI ---
    _save("wave_start", _tone([220, 330], 0.5, decay=0.25, gain=0.45))
    _save("wave_clear", _arp([523, 659, 784], note_dur=0.1, decay=0.25, gain=0.4))
    _save("boss_spawn",
          _tone([110, 116], 0.8, decay=0.4, gain=0.5)
         , _tone([55], 0.8, decay=0.4, gain=0.5))
    _save("summon", _arp([1046, 1318, 1568], note_dur=0.07, decay=0.18, gain=0.35))
    _save("fusion",
          _arp([523, 659, 784, 1046], note_dur=0.08, decay=0.25, gain=0.4))
    _save("merchant",
          _tone([2000], 0.12, decay=0.06, gain=0.3)
         , np.concatenate([np.zeros(int(0.12 * SR)),
                            _tone([2500], 0.15, decay=0.07, gain=0.3)])
         , _tone([180], 0.2, decay=0.1, gain=0.3))
    # Mischievous merchant chuckle ("heh-heh-heh-heh"): four short
    # downward-swept bursts with a breathy second harmonic. Synthesized
    # tones, NOT a recorded human laugh — it reads as a chuckle, and
    # the real laugh is a later art pass if the user wants one.
    _save("merchant_laugh", _laugh())
    _save("click", _tone([1200], 0.07, decay=0.02, gain=0.35))
    _save("life_lost",
          _tone([220, 233], 0.5, decay=0.25, gain=0.5, sweep_to=110))
    _save("stage_clear", _arp([523, 659, 784, 1046, 1318], note_dur=0.11, decay=0.3, gain=0.4))
    # Stage-clear fanfare (2026-11-26): triumphant brass-like ascending
    # C-major arpeggio (C4..C6) + a final C-major chord, ~2.6s. Played
    # INSTEAD of stage_clear on stage clear (stage_clear stays the
    # Well of Desire jackpot sound); both go through SoundManager.play
    # so the mute setting applies.
    _fanfare = np.zeros(int(SR * 2.7))
    for i, f in enumerate([523, 659, 784, 1046, 1318, 1568, 2093]):
        note = _brass([f], 0.55, decay=0.35, gain=0.4)
        s = int(i * 0.16 * SR)
        n = min(len(note), len(_fanfare) - s)
        _fanfare[s:s + n] += note[:n]
    chord = _brass([523, 659, 784, 1046], 1.5, decay=0.9, gain=0.38)
    s = int(1.12 * SR)
    n = min(len(chord), len(_fanfare) - s)
    _fanfare[s:s + n] += chord[:n]
    _save("clear_fanfare", _fanfare)
    _save("stage_fail", _arp([392, 370, 330, 262], note_dur=0.16, decay=0.3, gain=0.4))


if __name__ == "__main__":
    build()
