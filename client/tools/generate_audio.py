#!/usr/bin/env python3
"""Genera los audios de la partida de Truco Uruguayo (efectos y voces).

- Voces: Kokoro-82M (red neuronal, pesos Apache-2.0), en español. Corre en la CPU.
- Efectos: se arman con sonidos de cartas y madera de "SFX Kit by Wyzowl" (CC0).

Las dos fuentes permiten uso comercial. También se pueden reemplazar las voces por
grabaciones reales usando EXACTAMENTE los mismos nombres de archivo.

Requisitos: ffmpeg (con libmp3lame) y
    pip install kokoro-onnx numpy scipy soundfile

Las fuentes se bajan de npm (no hace falta Node), en una carpeta fuera del repo:
    npm pack expo-kokoro@1.1.9      # modelo y voces de Kokoro
    npm pack @fastmotion/sfx@0.7.0  # efectos CC0
y se descomprime cada una en su propia carpeta.

Uso (desde la carpeta client/):
    python3 tools/generate_audio.py --kokoro CARPETA_KOKORO --sfx CARPETA_SFX
        CARPETA_KOKORO = package/build de expo-kokoro
        CARPETA_SFX    = package/sounds de @fastmotion/sfx
    ... --only sfx | --only voice   # sólo una parte (pide sólo su carpeta)
    python3 tools/generate_audio.py --manifest-only # sólo recalcular duraciones
                                                    # (usalo si reemplazás las voces
                                                    #  por grabaciones reales)

Salida:
    assets/audio/sfx/*.wav
    assets/audio/voice/player/<clave>.mp3   (tu voz)
    assets/audio/voice/rival/<clave>.mp3    (voz del rival)

También genera lib/features/game/audio/voice_durations.dart con la duración real
de cada frase: el globo de texto dura lo que dura su voz.

Las claves de voz deben coincidir con lib/features/game/audio/game_voices.dart
(hay un test que lo verifica).
"""
import argparse
import os
import subprocess
import tempfile
import wave
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from scipy import signal

SR = 24000  # frecuencia nativa de Kokoro
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'audio')

# --------------------------------------------------------------------------
# Frases: clave -> texto que se pronuncia.
# --------------------------------------------------------------------------
PHRASES = {
    # cantos
    'envido': '¡Envido!',
    'envido_envido': '¡Envido, envido!',
    'real_envido': '¡Real envido!',
    'falta_envido': '¡Falta envido!',
    'flor': '¡Flor!',
    'contraflor': '¡Contraflor!',
    'truco': '¡Truco!',
    'retruco': '¡Quiero retruco!',
    'vale_cuatro': '¡Quiero vale cuatro!',
    # respuestas
    'quiero': '¡Quiero!',
    'quiero_dale': '¡Quiero, dale!',
    'no_quiero': 'No quiero.',
    'no_no_quiero': 'No, no quiero.',
    'con_flor_me_achico': 'Con flor me achico.',
    # mazo
    'me_voy_al_mazo': 'Me voy al mazo.',
    'al_mazo': 'Al mazo.',
    # envido / flor resueltos
    'son_buenas': 'Son buenas.',
}
for n in range(0, 60):          # envido: de 0 a 59 (dos piezas: 30 + 29)
    PHRASES[f'tengo_{n}'] = f'Tengo {n}.'
for n in range(20, 88):         # flor: de 20 a 87 (tres piezas: 30 + 29 + 28)
    PHRASES[f'flor_de_{n}'] = f'Flor de {n}.'

# Dos voces distintas para que se distinga quién habla. `depth` < 1 baja el tono y
# el timbre a la vez (voz más grave y corpulenta); `speed` compensa la duración.
VOICES = {
    'player': dict(voice='em_alex', speed=1.05, depth=1.0),
    'rival': dict(voice='em_santa', speed=1.1, depth=0.9),
}


def write_wav(path, x, sr=SR):
    x = np.clip(x, -1, 1)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((x * 32767).astype(np.int16).tobytes())


def trim(x, thresh=0.03, pad=0.02):
    peak = np.abs(x).max()
    idx = np.where(np.abs(x) > thresh * peak)[0]
    if len(idx) == 0:
        return x
    a = max(0, idx[0] - int(pad * SR))
    b = min(len(x), idx[-1] + int(pad * SR))
    return x[a:b]


def fade(x, ms=8):
    n = int(SR * ms / 1000)
    x = x.copy()
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def normalize_rms(x, target=0.11, peak_max=0.92):
    rms = float(np.sqrt(np.mean(x ** 2))) or 1e-9
    g = target / rms
    g = min(g, peak_max / (np.abs(x).max() or 1e-9))
    return x * g


def to_mp3(wav_path, mp3_path):
    subprocess.run(
        ['ffmpeg', '-y', '-loglevel', 'error', '-i', wav_path,
         '-ac', '1', '-ar', str(SR), '-b:a', '64k', mp3_path],
        check=True)


class Kokoro:
    """Kokoro-82M con onnxruntime: texto -> fonemas (espeak-ng) -> audio."""

    def __init__(self, folder):
        import onnxruntime as ort
        from kokoro_onnx.tokenizer import Tokenizer
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 1  # se paraleliza por proceso
        self.folder = folder
        self.session = ort.InferenceSession(
            os.path.join(folder, 'kokoro-quantized.onnx'), opts)
        self.tokenizer = Tokenizer()

    def say(self, text, cfg):
        style = np.fromfile(
            os.path.join(self.folder, 'voices', cfg['voice'] + '.bin'),
            dtype=np.float32).reshape(-1, 1, 256)
        tokens = self.tokenizer.tokenize(self.tokenizer.phonemize(text, 'es-419'))
        x = self.session.run(None, {
            'input_ids': np.array([[0, *tokens, 0]], dtype=np.int64),
            'style': style[len(tokens)],
            'speed': np.array([cfg['speed']], dtype=np.float32),
        })[0].ravel()
        if cfg['depth'] != 1.0:
            x = signal.resample_poly(x, 100, round(100 * cfg['depth']))
        return x.astype(np.float32)


def make_voice_chunk(job):
    folder, role, items = job
    kokoro = Kokoro(folder)
    for key, text in items:
        x = fade(normalize_rms(trim(kokoro.say(text, VOICES[role]))))
        with tempfile.TemporaryDirectory() as d:
            tmp = os.path.join(d, 'c.wav')
            write_wav(tmp, x)
            to_mp3(tmp, os.path.join(ROOT, 'voice', role, key + '.mp3'))


def make_voices(folder):
    items = list(PHRASES.items())
    workers = os.cpu_count() or 1
    jobs = []
    for role in VOICES:
        os.makedirs(os.path.join(ROOT, 'voice', role), exist_ok=True)
        jobs += [(folder, role, items[i::workers]) for i in range(workers)]
    with ProcessPoolExecutor(workers) as pool:
        list(pool.map(make_voice_chunk, jobs))
    print(f'voces: {len(PHRASES)} frases x {len(VOICES)}')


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
                   for role in VOICES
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
                 for role in VOICES)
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
    ap.add_argument('--only', choices=['sfx', 'voice'])
    ap.add_argument('--manifest-only', action='store_true')
    ap.add_argument('--kokoro', help='carpeta con kokoro-quantized.onnx y voices/')
    ap.add_argument('--sfx', help='carpeta sounds/ de @fastmotion/sfx')
    args = ap.parse_args()
    if not args.manifest_only:
        if args.only in (None, 'sfx') and not args.sfx:
            ap.error('falta --sfx')
        if args.only in (None, 'voice') and not args.kokoro:
            ap.error('falta --kokoro')
        if args.only in (None, 'sfx'):
            make_sfx(args.sfx)
        if args.only in (None, 'voice'):
            make_voices(args.kokoro)
    if args.manifest_only or args.only in (None, 'voice'):
        write_manifest()
