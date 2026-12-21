# Audio de la partida

```
sfx/                      efectos (WAV)
  card_place_1..3.wav     carta que cae sobre la mesa (se elige una al azar)
  cards_to_deck.wav       cartas que se recogen / se van al mazo
voice/player/<clave>.mp3  TU voz (cantos, respuestas, tantos)
voice/rival/<clave>.mp3   voz del rival (mismas claves)
```

## Origen de los audios
Se generan con `tools/generate_audio.py` (las instrucciones están al principio del archivo):

- **Voces:** Kokoro-82M, una red neuronal que corre en la computadora. Tu voz es `em_alex`;
  la del rival es `em_santa`, con el tono más grave.
- **Efectos:** capas de sonidos de cartas, papel y madera de *SFX Kit by Wyzowl*.

El español de Kokoro es neutro, no rioplatense. Para tener acento uruguayo (RF-20:
"locuciones típicas con audio folclórico"), reemplazá las voces por grabaciones reales
**con exactamente los mismos nombres de archivo** y recalculá las duraciones:

```
python3 tools/generate_audio.py --manifest-only
```

(el globo de texto dura lo que dura su voz; ese comando actualiza
`lib/features/game/audio/voice_durations.dart`).

## Claves de voz
`envido`, `envido_envido`, `real_envido`, `falta_envido`, `flor`, `contraflor`, `truco`,
`retruco` ("Quiero retruco"), `vale_cuatro` ("Quiero vale cuatro"), `quiero`, `quiero_dale`,
`no_quiero`, `no_no_quiero`, `con_flor_me_achico`, `me_voy_al_mazo`, `al_mazo`, `son_buenas`,
`tengo_0` … `tengo_59` (envido) y `flor_de_20` … `flor_de_87`.
El test `test/game_voices_test.dart` falla si falta alguno.

## Licencias
- Kokoro-82M: pesos Apache-2.0, permite uso comercial.
- SFX Kit by Wyzowl (paquete npm `@fastmotion/sfx`): CC0 1.0, sin atribución obligatoria.
- Cualquier grabación, banco de sonidos o voz de terceros que agregues debe permitir uso
  comercial; verificá su licencia antes de publicar.
