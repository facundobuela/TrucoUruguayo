#!/usr/bin/env python3
"""Genera los efectos de la partida y el manifiesto de duraciones de las voces.

Las voces se generan aparte, con tools/generate_voices.py. También se pueden reemplazar
por grabaciones reales usando EXACTAMENTE los mismos nombres de archivo.

Los efectos se arman con sonidos de cartas y madera de "SFX Kit by Wyzowl" (CC0), que se
bajan con `npm pack @fastmotion/sfx@0.7.0` y se descomprimen en una carpeta fuera del repo.

Requisitos: ffmpeg y
    pip install numpy scipy soundfile

Uso (desde la carpeta client/):
    python3 tools/generate_audio.py --sfx CARPETA    # package/sounds de @fastmotion/sfx
    python3 tools/generate_audio.py --manifest-only  # recalcular duraciones: usalo cada
                                                     # vez que cambies las voces

El manifiesto es lib/features/game/audio/voice_durations.dart: el globo de texto dura lo
que dura su voz.
"""
import argparse
import os
import subprocess
import wave

import numpy as np
from scipy import signal

SR = 24000
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'audio')
ROLES = ('player', 'rival')


def write_wav(path, x, sr=SR):
    x = np.clip(x, -1, 1)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((x * 32767).astype(np.int16).tobytes())


def fade(x, ms=8):
    n = int(SR * ms / 1000)
    x = x.copy()
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


# --------------------------------------------------------------------------
# Manifiesto de duraciones (lo lee el controlador para sincronizar globos y voz)
# --------------------------------------------------------------------------
def probe_ms(path):
    out = subprocess.run(
        ['ffprobe', '-v', 'error', '-show_entries', 'format=duration',
         '-of', 'csv=p=0', path], capture_output=True, text=True, check=True)
    return int(float(out.stdout.strip()) * 1000) + 1


def write_manifest():
    keys = sorted({os.path.basename(f)[:-4]
                   for role in ROLES
                   for f in os.listdir(os.path.join(ROOT, 'voice', role))
                   if f.endswith('.mp3')})
    lines = [
        '// GENERADO por tools/generate_audio.py: no editar a mano.',
        '// Duración (ms) de cada frase hablada: el mayor valor entre tu voz y la del rival.',
        '',
        'const Map<String, int> kVoiceDurationsMs = {',
    ]
    for k in keys:
        ms = max(probe_ms(os.path.join(ROOT, 'voice', role, k + '.mp3'))
                 for role in ROLES)
        lines.append(f"  '{k}': {ms},")
    lines.append('};')
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'lib',
                        'features', 'game', 'audio', 'voice_durations.dart')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'manifiesto: {len(keys)} frases')


# --------------------------------------------------------------------------
# Efectos: capas de sonidos de cartas, papel y madera
# --------------------------------------------------------------------------
def load_sfx(folder, name, rate=1.0):
    """Lee un sonido y lo lleva a SR. `rate` < 1 lo hace más grave y largo."""
    import soundfile as sf
    x, sr = sf.read(os.path.join(folder, name + '.flac'), dtype='float32')
    x = signal.resample_poly(x, SR, round(sr * rate))
    return x / (np.abs(x).max() or 1)


def mix(seconds, layers, peak):
    out = np.zeros(int(seconds * SR), dtype=np.float32)
    for start, gain, x in layers:
        i = int(start * SR)
        n = min(len(x), len(out) - i)
        out[i:i + n] += gain * x[:n]
    return fade(out / np.abs(out).max() * peak, 4)


def card_place(folder, rate):
    """Carta que se desliza un instante y cae sobre la mesa de madera."""
    slide = load_sfx(folder, 'foley/foley-card-slide', rate * 1.3)
    touch = load_sfx(folder, 'foley/foley-card-touch', rate * 0.85)
    wood = load_sfx(folder, 'foley/foley-wood-touch', rate * 0.7)
    return mix(0.30, [(0, 0.30, slide[:int(0.12 * SR)] * np.linspace(1, 0, int(0.12 * SR))),
                      (0.07, 0.9, touch), (0.072, 0.45, wood)], 0.85)


def cards_to_deck(folder):
    """Cartas que se juntan una sobre otra y se apoyan en el mazo."""
    layers = [(0.0, 0.35, load_sfx(folder, 'foley/foley-paper-slide', 1.0))]
    for i, (pos, rate) in enumerate(
            [(0.03, 1.0), (0.12, 1.12), (0.20, 0.94), (0.27, 1.06), (0.33, 0.9)]):
        layers.append((pos, 0.40, load_sfx(folder, 'foley/foley-card-slide', 1.4 * rate)))
        layers.append((pos + 0.05, 0.30 + 0.04 * i,
                       load_sfx(folder, 'foley/foley-card-touch', rate)))
    layers.append((0.50, 0.9, load_sfx(folder, 'foley/foley-card-touch', 0.7)))
    layers.append((0.50, 0.6, load_sfx(folder, 'foley/foley-wood-touch', 0.65)))
    return mix(0.75, layers, 0.8)


def make_sfx(folder):
    out_dir = os.path.join(ROOT, 'sfx')
    os.makedirs(out_dir, exist_ok=True)
    for i, rate in enumerate((1.0, 0.91, 1.1), start=1):
        write_wav(os.path.join(out_dir, f'card_place_{i}.wav'), card_place(folder, rate))
    write_wav(os.path.join(out_dir, 'cards_to_deck.wav'), cards_to_deck(folder))
    print('efectos: card_place_1..3.wav, cards_to_deck.wav')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    group = ap.add_mutually_exclusive_group(required=True)
    group.add_argument('--sfx', help='carpeta sounds/ de @fastmotion/sfx')
    group.add_argument('--manifest-only', action='store_true')
    args = ap.parse_args()
    if args.manifest_only:
        write_manifest()
    else:
        make_sfx(args.sfx)
