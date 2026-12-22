# Audio de la partida

```
sfx/                      efectos (WAV)
  card_place_1..3.wav     carta que cae sobre la mesa (se elige una al azar)
  cards_to_deck.wav       cartas que se recogen / se van al mazo
voice/player/<clave>.mp3  TU voz (cantos, respuestas, tantos)
voice/rival/<clave>.mp3   voz del rival (mismas claves)
```

## Origen de los audios
- **Voces** (`tools/generate_voices.py`): Chatterbox multilingüe, una red neuronal que copia
  el timbre y el acento de grabaciones de dos hombres argentinos (`tools/voice_refs/`). Whisper
  comprueba que cada frase diga lo que corresponde.
- **Efectos** (`tools/generate_audio.py`): capas de sonidos de cartas, papel y madera de
  *SFX Kit by Wyzowl*.

Para usar grabaciones propias (RF-20: "locuciones típicas con audio folclórico"), reemplazá
los MP3 **con exactamente los mismos nombres de archivo**. Siempre que cambies las voces,
recalculá las duraciones:

```
python3 tools/generate_audio.py --manifest-only
```

(el globo de texto dura lo que dura su voz; ese comando actualiza
`lib/features/game/audio/voice_durations.dart`).

## Claves de voz
`envido`, `envido_envido`, `real_envido`, `falta_envido`, `flor`, `con_flor_envido`,
`contraflor_al_resto`, `truco`,
`retruco` ("Quiero retruco"), `vale_cuatro` ("Quiero vale cuatro"), `quiero`, `quiero_dale`,
`no_quiero`, `no_no_quiero`, `con_flor_quiero`, `con_flor_me_achico`, `me_voy_al_mazo`, `al_mazo`, `son_buenas`,
`tengo_0` … `tengo_59` (envido) y `flor_de_20` … `flor_de_87`.
El test `test/game_voices_test.dart` falla si falta alguno.

## Licencias
- Chatterbox (Resemble AI): MIT. Agrega a las voces una marca de agua inaudible que indica
  que son generadas.
- `tools/voice_refs/*.flac`: fragmentos de *Crowdsourced high-quality Argentinian Spanish
  speech data set* (Google, https://www.openslr.org/61/), locutores 9697 y 8784, unidos y
  convertidos a 24 kHz. Licencia CC BY-SA 4.0: hay que **atribuir la fuente**. El crédito
  está en la app, en `lib/features/menu/credits_screen.dart`; actualizalo si cambiás las voces.
- SFX Kit by Wyzowl (paquete npm `@fastmotion/sfx`): CC0 1.0, sin atribución obligatoria.
- Cualquier grabación, banco de sonidos o voz de terceros que agregues debe permitir uso
  comercial; verificá su licencia antes de publicar.
