"""Synthesize the lobby background-music loop for Clockwork and Spirits.

Soft, cheerful music-box loop, lobby only (battle stays SFX-only).
Follows the pattern of tools/gen_sfx.py: numpy, 22050 Hz mono 16-bit
WAV as the intermediate, then OGG Vorbis for the shipped file.

Composition (strict grid so the loop is seamless):
  * 120 BPM, 4/4, 16 bars = exactly 32.0 s (705600 samples @ 22050 Hz)
  * C major, chords I-vi-IV-V (C - Am - F - G), one chord per bar.
    Bars 1-12 cycle the progression three times; bars 13-16 close with
    I-vi-V-I (C - Am - G - C) so the final bar lands on the tonic C and
    the wrap back to bar 1 (also C) is harmonically continuous.
  * Melody: light, singable, mostly C-major pentatonic (C D E G A),
    with F / B used only as chord tones. Music-box timbre: sine
    fundamental + quiet 2nd/3rd harmonics, fast attack, long
    exponential decay (~1.2 s) so notes ring.
  * Soft low sine root note per bar + a gentle chord-tone arpeggio
    underneath. NO drums, NO harsh sounds, NO noise.
  * Mix normalized to peak ~0.7. The last bar is sparse (melody ends
    on a tonic C, no arpeggio in the second half) and a short 0.5 s
    raised-cosine fade closes the loop, so the boundary cannot click.

Run:  python3 tools/gen_bgm.py
Out:  audio/bgm_lobby.ogg  (WAV intermediate lives in /tmp only)
"""
import math
import os
import subprocess
import sys
import wave

import numpy as np

SR = 22050
BPM = 120
BEAT = 60.0 / BPM            # 0.5 s
BAR = 4 * BEAT               # 2.0 s
BARS = 16
TOTAL_SEC = BARS * BAR       # 32.0 s
TOTAL = int(SR * TOTAL_SEC)  # 705600 samples
PEAK = 0.7
FADE_SEC = 0.5               # raised-cosine fade over the final 0.5 s

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
OUT_OGG = os.path.join(PROJECT, "audio", "bgm_lobby.ogg")
TMP_WAV = "/tmp/bgm_lobby_tmp.wav"


def _midi(m):
    """MIDI note number -> frequency in Hz."""
    return 440.0 * (2.0 ** ((m - 69) / 12.0))


def _env(n, attack=0.005, decay=1.2):
    """Fast attack + long exponential decay envelope (0..1)."""
    t = np.arange(n) / SR
    a = np.minimum(1.0, t / max(attack, 1e-4))
    d = np.exp(-t / max(decay, 1e-3))
    return a * d


def _music_box(freq, dur_sec, decay=1.2, gain=0.30):
    """Music-box note: sine fundamental + quiet 2nd/3rd harmonics.

    Rendered for dur_sec + ringing tail (4 decay constants), so notes
    ring past their nominal length like a real music box.
    """
    n = int(SR * (dur_sec + 4 * decay))
    t = np.arange(n) / SR
    env = _env(n, decay=decay)
    sig = (np.sin(2 * np.pi * freq * t)
           + 0.25 * np.sin(2 * np.pi * 2 * freq * t)
           + 0.12 * np.sin(2 * np.pi * 3 * freq * t))
    return gain * sig * env


def _bass(freq, dur_sec, decay=1.8, gain=0.16):
    """Soft low sine root note (no harmonics)."""
    n = int(SR * (dur_sec + 4 * decay))
    t = np.arange(n) / SR
    return gain * np.sin(2 * np.pi * freq * t) * _env(n, decay=decay)


# --- chords: (name, chord tones as MIDI, root as MIDI) -------------------
C = ("C", [60, 64, 67], 48)    # C4 E4 G4, root C3
AM = ("Am", [57, 60, 64], 45)  # A3 C4 E4, root A2
F = ("F", [53, 57, 60], 41)    # F3 A3 C4, root F2
G = ("G", [55, 59, 62], 43)    # G3 B3 D4, root G2

# One chord per bar: 3x (C Am F G), then closing cadence C Am G C.
CHORDS = [C, AM, F, G] * 3 + [C, AM, G, C]

# --- melody: per bar, list of (beat_in_bar, dur_beats, midi, decay) -----
# Mostly C-major pentatonic (C D E G A); F / B appear only as chord tones.
# MIDI: C5=72 D5=74 E5=76 F5=77 G5=79 A5=81 B4=71 C6=84
MELODY = [
    [(0, 1, 76, 1.2), (1, 1, 79, 1.2), (2, 1, 81, 1.2), (3, 1, 79, 1.2)],  # 1 C
    [(0, 1, 81, 1.2), (1, 1, 79, 1.2), (2, 1, 76, 1.2), (3, 1, 72, 1.2)],  # 2 Am
    [(0, 1, 77, 1.2), (1, 1, 81, 1.2), (2, 1, 79, 1.2), (3, 1, 76, 1.2)],  # 3 F
    [(0, 1, 74, 1.2), (1, 1, 79, 1.2), (2, 1, 71, 1.2), (3, 1, 74, 1.2)],  # 4 G
    [(0, 1, 76, 1.2), (1, 1, 79, 1.2), (2, 1, 84, 1.2), (3, 1, 79, 1.2)],  # 5 C
    [(0, 1, 81, 1.2), (1, 1, 76, 1.2), (2, 1, 79, 1.2), (3, 1, 81, 1.2)],  # 6 Am
    [(0, 1, 81, 1.2), (1, 1, 84, 1.2), (2, 1, 81, 1.2), (3, 1, 77, 1.2)],  # 7 F
    [(0, 1, 79, 1.2), (1, 1, 71, 1.2), (2, 1, 74, 1.2), (3, 1, 79, 1.2)],  # 8 G
    [(0, 0.5, 76, 1.2), (0.5, 0.5, 74, 1.2), (1, 1, 76, 1.2),
     (2, 1, 79, 1.2), (3, 1, 76, 1.2)],                                      # 9 C
    [(0, 1, 72, 1.2), (1, 1, 76, 1.2), (2, 1, 81, 1.2), (3, 1, 79, 1.2)],  # 10 Am
    [(0, 1, 77, 1.2), (1, 1, 81, 1.2), (2, 1, 84, 1.2), (3, 1, 81, 1.2)],  # 11 F
    [(0, 1, 71, 1.2), (1, 1, 74, 1.2), (2, 1, 79, 1.2), (3, 1, 74, 1.2)],  # 12 G
    [(0, 1, 76, 1.2), (1, 1, 79, 1.2), (2, 1, 81, 1.2), (3, 1, 84, 1.2)],  # 13 C
    [(0, 1, 81, 1.2), (1, 1, 79, 1.2), (2, 1, 76, 1.2), (3, 1, 74, 1.2)],  # 14 Am
    [(0, 1, 74, 1.2), (1, 1, 79, 1.2), (2, 1, 71, 1.2), (3, 1, 74, 1.2)],  # 15 G
    [(0, 1, 76, 1.2), (1, 1, 79, 1.2), (2, 1, 72, 0.9)],                   # 16 C (resolve)
]


def build_mix():
    """Render the full 32 s loop into a float array."""
    mix = np.zeros(TOTAL)
    for bar in range(BARS):
        name, tones, root = CHORDS[bar]
        bar_start = bar * BAR
        # Soft low root note, one per bar (shorter decay in the final bar).
        bass_decay = 1.0 if bar == BARS - 1 else 1.8
        _add(mix, bar_start, _bass(_midi(root), BAR, decay=bass_decay))
        # Gentle 8th-note arpeggio of chord tones, one octave up, quiet.
        # Final bar: first half only, so the tail stays sparse.
        arp_eighths = 4 if bar == BARS - 1 else 8
        pattern = [0, 1, 2, 1] * 2
        for i in range(arp_eighths):
            t = bar_start + i * (BEAT / 2)
            _add(mix, t, _music_box(_midi(tones[pattern[i]] + 12),
                                     BEAT / 2, decay=0.5, gain=0.08))
        # Melody.
        for beat, dur_beats, midi, decay in MELODY[bar]:
            t = bar_start + beat * BEAT
            _add(mix, t, _music_box(_midi(midi), dur_beats * BEAT,
                                     decay=decay, gain=0.30))
    # Normalize peak to ~0.7 (soft mix).
    peak = np.max(np.abs(mix)) if mix.size else 0.0
    if peak > 0:
        mix = mix * (PEAK / peak)
    # Raised-cosine fade over the final FADE_SEC so the loop boundary
    # lands at ~0 and cannot click; bar 1 restarts from silence, so the
    # wrap is continuous.
    fade_n = int(SR * FADE_SEC)
    k = np.arange(fade_n) / fade_n
    mix[TOTAL - fade_n:] *= 0.5 * (1 + np.cos(np.pi * k))
    return mix


def _add(mix, start_sec, sig):
    s = int(round(start_sec * SR))
    n = min(len(sig), TOTAL - s)
    if n > 0:
        mix[s:s + n] += sig[:n]


def _stats(x):
    n01 = int(SR * 0.1)
    rms_first = float(np.sqrt(np.mean(x[:n01] ** 2)))
    rms_last = float(np.sqrt(np.mean(x[-n01:] ** 2)))
    return {
        "peak": float(np.max(np.abs(x))),
        "rms_first_0.1s": rms_first,
        "rms_last_0.1s": rms_last,
        "first_sample": float(x[0]),
        "last_sample": float(x[-1]),
        "abs_last_sample": float(abs(x[-1])),
    }


def _save_wav(path, x):
    pcm = (np.clip(x, -1.0, 1.0) * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def _encode_ogg():
    """Encode the /tmp WAV to OGG Vorbis (qscale 5). Returns True on success."""
    cmd = ["ffmpeg", "-y", "-v", "error", "-i", TMP_WAV,
           "-c:a", "libvorbis", "-q:a", "5", OUT_OGG]
    r = subprocess.run(cmd)
    return r.returncode == 0


def build():
    mix = build_mix()
    st = _stats(mix)
    print(f"loop: {TOTAL_SEC:.1f}s  {TOTAL} samples @ {SR} Hz  "
          f"{BPM} BPM 4/4 x {BARS} bars")
    print(f"chords: {' '.join(c[0] for c in CHORDS)}")
    print(f"peak={st['peak']:.4f}  rms_first_0.1s={st['rms_first_0.1s']:.4f}  "
          f"rms_last_0.1s={st['rms_last_0.1s']:.4f}")
    print(f"first_sample={st['first_sample']:.5f}  "
          f"last_sample={st['last_sample']:.5f}  "
          f"|last|={st['abs_last_sample']:.5f}  (click limit 0.02)")
    if st["abs_last_sample"] >= 0.02:
        print("WARNING: boundary |last sample| >= 0.02 — loop may click!",
              file=sys.stderr)
    os.makedirs(os.path.join(PROJECT, "audio"), exist_ok=True)
    _save_wav(TMP_WAV, mix)
    if _encode_ogg():
        size = os.path.getsize(OUT_OGG)
        print(f"bgm_lobby.ogg  {size} bytes ({size / 1024:.1f} KiB)")
        if size >= 2 * 1024 * 1024:
            print("WARNING: ogg >= 2 MB!", file=sys.stderr)
        os.remove(TMP_WAV)
    else:
        fallback = os.path.join(PROJECT, "audio", "bgm_lobby.wav")
        os.replace(TMP_WAV, fallback)
        print("OGG encoding failed — fell back to WAV: "
              f"{fallback} ({os.path.getsize(fallback)} bytes)",
              file=sys.stderr)


if __name__ == "__main__":
    build()
