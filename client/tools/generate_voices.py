#!/usr/bin/env python3
"""Genera las voces rioplatenses de la partida (tu voz y la del rival).

Usa Chatterbox multilingüe (licencia MIT), que copia el timbre y el acento de las
grabaciones de `voice_refs/`. A veces agrega ruido o cambia una palabra, así que cada
frase se genera hasta MAX_TRIES veces y Whisper comprueba que diga lo que corresponde.

Requisitos: ffmpeg, unos 5 GB de memoria por proceso y
    pip install chatterbox-tts==0.1.7 'setuptools<81' faster-whisper num2words soundfile

Modelos (se bajan a mano, en carpetas fuera del repo):
    --chatterbox  de huggingface.co/ResembleAI/chatterbox: ve.pt, s3gen.pt, conds.pt,
                  grapheme_mtl_merged_expanded_v1.json, Cangjie5_TC.json y
                  t3_mtl23ls_v3.safetensors guardado como t3_mtl23ls_v2.safetensors
                  (es el nombre que busca chatterbox-tts 0.1.7)
    --whisper     Whisper "small" en formato faster-whisper

Uso (desde la carpeta client/):
    python3 tools/generate_voices.py --chatterbox DIR --whisper DIR --work DIR
    ... --keys truco,quiero        # sólo esas frases
    python3 tools/generate_audio.py --manifest-only   # después: recalcular duraciones

En --work queda un WAV por frase: si se corta, al repetir el comando sigue desde ahí.
Las frases que no pasan el control se guardan igual y se listan en --work/revisar.txt.
"""
import argparse
import os
import re
import subprocess
import unicodedata
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from phrases import PHRASES

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'assets', 'audio', 'voice')
ROLES = ('player', 'rival')
SR = 24000
MAX_TRIES = 6
PROMPT = 'Truco uruguayo: envido, flor, contraflor, retruco, vale cuatro, mazo, me achico.'


def spoken(text):
    """Texto en palabras, sin tildes ni diferencias que no se oyen (z/s, b/v, h)."""
    from num2words import num2words
    text = re.sub(r'\d+', lambda m: num2words(int(m.group()), lang='es'), text.lower())
    text = unicodedata.normalize('NFD', text)
    text = re.sub(r'[^a-z]', '', text)
    return text.replace('z', 's').replace('v', 'b').replace('h', '')


def duration_range(text):
    letters = len(spoken(text))
    return 0.2 + 0.02 * letters, 0.45 + 0.08 * letters


def pieces(x):
    """El audio entero y, si hay pausas, cada comienzo hasta una pausa.

    El ruido que a veces agrega el modelo viene después de una pausa.
    """
    import librosa
    x, _ = librosa.effects.trim(x, top_db=35)
    spans = librosa.effects.split(x, top_db=30, frame_length=1024, hop_length=256)
    yield x
    for (_, end), (start, _) in reversed(list(zip(spans[:-1], spans[1:]))):
        if start - end > 0.12 * SR:
            yield x[:end + int(0.03 * SR)]


def finish(x):
    x = np.concatenate([np.zeros(int(0.02 * SR)), x, np.zeros(int(0.03 * SR))])
    n = int(0.008 * SR)
    gain = min(0.11 / np.sqrt(np.mean(x ** 2)), 0.92 / np.abs(x).max())
    x = (x * gain).astype(np.float32)
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def work(job):
    args, jobs = job
    import librosa
    import soundfile as sf
    import torch
    from chatterbox.mtl_tts import ChatterboxMultilingualTTS
    from faster_whisper import WhisperModel
    threads = max(1, (os.cpu_count() or 1) // args.workers)
    torch.set_num_threads(threads)
    tts = ChatterboxMultilingualTTS.from_local(args.chatterbox, 'cpu')
    asr = WhisperModel(args.whisper, device='cpu', compute_type='int8',
                       cpu_threads=threads)
    current = None
    for role, key in jobs:
        out = os.path.join(args.work, f'{role}_{key}.wav')
        if os.path.exists(out):
            continue
        if role != current:
            tts.prepare_conditionals(
                os.path.join(HERE, 'voice_refs', role + '.flac'), exaggeration=0.6)
            current = role
        text = PHRASES[key]
        words = re.sub(r'\d+', lambda m: number(m.group()), text)
        lo, hi = duration_range(text)
        fallback, heard = None, []
        for seed in range(1, MAX_TRIES + 1):
            torch.manual_seed(seed)
            x = tts.generate(words, language_id='es', exaggeration=0.6, cfg_weight=0.5,
                             temperature=0.7).squeeze().numpy()
            good = None
            for piece in pieces(x):
                if fallback is None or abs(len(piece) / SR - (lo + hi) / 2) < fallback[0]:
                    fallback = (abs(len(piece) / SR - (lo + hi) / 2), piece)
                if not lo <= len(piece) / SR <= hi:
                    heard.append(f'{len(piece) / SR:.2f}s')
                    continue
                segments, _ = asr.transcribe(
                    librosa.resample(piece, orig_sr=SR, target_sr=16000),
                    language='es', beam_size=1, initial_prompt=PROMPT)
                said = ' '.join(s.text for s in segments)
                heard.append(said.strip())
                if spoken(said) == spoken(text):
                    good = piece
                    break
            if good is not None:
                break
        sf.write(out + '.tmp', finish(good if good is not None else fallback[1]), SR,
                 format='WAV')
        os.replace(out + '.tmp', out)
        status = 'ok' if good is not None else 'REVISAR'
        print(status, role, key, seed, heard, flush=True)
        if good is None:
            with open(os.path.join(args.work, 'revisar.txt'), 'a') as f:
                f.write(f'{role} {key} {heard}\n')


def number(digits):
    from num2words import num2words
    return num2words(int(digits), lang='es')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--chatterbox', required=True)
    ap.add_argument('--whisper', required=True)
    ap.add_argument('--work', required=True)
    ap.add_argument('--keys')
    ap.add_argument('--workers', type=int, default=2)
    args = ap.parse_args()
    os.makedirs(args.work, exist_ok=True)
    keys = args.keys.split(',') if args.keys else list(PHRASES)
    jobs = [(role, key) for role in ROLES for key in keys]
    with ProcessPoolExecutor(args.workers) as pool:
        list(pool.map(work, [(args, jobs[i::args.workers]) for i in range(args.workers)]))
    for role, key in jobs:
        os.makedirs(os.path.join(OUT, role), exist_ok=True)
        subprocess.run(
            ['ffmpeg', '-nostdin', '-y', '-loglevel', 'error',
             '-i', os.path.join(args.work, f'{role}_{key}.wav'),
             '-ac', '1', '-b:a', '64k', os.path.join(OUT, role, key + '.mp3')],
            check=True)
    print(f'voces: {len(jobs)} archivos')
