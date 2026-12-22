# Decisiones de reglas implementadas en `truco_core`

Reglas que el SRS (v0.2.0) o el MVP dejan ambiguas y que el motor ya resolvió de
una forma concreta. **Ninguna está validada con jugadores**: las marcadas
`[VERIFICAR]` deben confirmarse antes de congelar el motor. Cambiar cualquiera
es un cambio local en `core/lib/src/game/hand.dart` o `rules/`.

| # | Regla | Decisión implementada | Estado |
|---|-------|----------------------|--------|
| 1 | Malas / buenas | Un jugador está en malas mientras tiene **menos de 15**; con 15 ya está en buenas | [VERIFICAR] |
| 2 | Falta Envido | `puntero < 15 ? 15 - puntero : 30 - puntero` (puntero = el que va ganando) | [VERIFICAR] |
| 3 | Escalera de envido | Envido → (Envido una sola vez) → Real → Falta. Tras Real sólo Falta | [VERIFICAR] |
| 4 | Envido "no quiero" | 1 punto si es el canto inicial; si no, lo acumulado antes del último revire | SRS |
| 5 | Envido con Flor | Quien tiene flor no puede cantar envido y, si el rival lo canta, sólo puede responder Flor (que lo anula) | [VERIFICAR] |
| 6 | Quién muestra el tanto | El mano declara siempre; el pie sólo muestra si iguala o supera ("son buenas") | [VERIFICAR] |
| 7 | Ventana de envido/flor | Sólo 1ª ronda y antes de que ese jugador tire su carta. Excepción: al responder un Truco ("el envido está primero") puede cantar aunque ya haya tirado | [VERIFICAR] |
| 8 | Envido tras Truco | Con Truco **aceptado** ya no se canta envido; con Truco **pendiente** sí (envido está primero); revirar a Retruco cuenta como aceptarlo | [VERIFICAR] |
| 9 | Flor sin flor rival | 3 puntos inmediatos | SRS |
| 10 | Ambos con flor, rival sólo la reconoce | Cada uno cobra 3 (el SRS no lo define) | [VERIFICAR] |
| 11 | Con Flor Envido querido | Gana la flor más alta (empate: el mano) y cobra 5; la otra no suma. Sólo lo abre quien responde a la Flor, y se puede subir a Contraflor al Resto | Pedido por Facu (21/12/2026); los 5 puntos son los de [Wikipedia](https://es.wikipedia.org/wiki/Truco_uruguayo) |
| 12 | Con Flor me achico | 3 puntos para quien cantó la última apuesta de flor, aunque haya sido una subida | Texto de reglas de Facu |
| 13 | Contraflor al Resto querida | Define la partida: la flor más alta (empate: el mano) cobra los puntos que le faltan para llegar a 30. Reemplaza a la Contraflor de 6 puntos | Texto de reglas de Facu (21/12/2026). Otros reglamentos dan los puntos que le faltan al puntero |
| 14 | Derecho a subir el Truco | Sólo quien dijo "Quiero" puede subir al siguiente nivel | [VERIFICAR] |
| 15 | Irse al mazo | Sólo en el turno propio sin cantos pendientes; el rival cobra el nivel de truco aceptado (1 si no hay) | [VERIFICAR] |
| 16 | Abre tras parda | Quien tiró primero en la ronda empatada (SRS) | SRS |
| 17 | Envido con pieza y 2 cartas del mismo palo (flor desactivada en mesa) | Pieza + carta facial más alta | [VERIFICAR] |
| 18 | Marcador | Se limita al objetivo (30); una mano termina de inmediato si un envido/flor lleva a 30 | [VERIFICAR] |
| 19 | Timeout | Responder "No Quiero" / "Con Flor me achico"; reconocer la flor; si no, tirar la carta de menor jerarquía (RNF-DIS-03) | SRS |
| 20 | Reparto | Mazo barajado con SHA-256 en modo contador y Fisher-Yates sin sesgo. A recibe posiciones 0,2,4; B 1,3,5; muestra 6 | decisión técnica |
| 21 | Flor con 2 o 3 piezas | La pieza mayor entera + la última cifra de las demás + cartas comunes (2, 4 y 5: 47) | Confirmado por Facu (21/12/2026) |

## Diferencias con `docs/ARQUITECTURA.md`

- No existe la respuesta `REVIRAR`: subir una apuesta es otro `CALL_BET` con el canto superior.
- Se agregó la respuesta `CON_FLOR_ME_ACHICO` y los cantos `CON_FLOR_ENVIDO`, `CONTRAFLOR_AL_RESTO`, `REAL_ENVIDO`, `FALTA_ENVIDO`, `VALE_CUATRO`.
- Se usan `playerId` = `a` | `b`; el servidor deberá mapear usuarios a asiento.
- Mensajes nuevos de lobby y revelación de semilla: ver `Protocol` en `core/lib/src/protocol/messages.dart`.

## Elo (partidas clasificatorias)

Implementado en `core/lib/src/ranking/elo.dart` (compartido por cliente y servidor).
El SRS pide Elo (RF-02, RF-12, RF-19) pero no fija números: **todo esto es una propuesta
pendiente de validar**.

| # | Regla | Decisión implementada | Estado |
|---|-------|----------------------|--------|
| E1 | Puntaje inicial | 1000 | [VERIFICAR] |
| E2 | Factor K | 32; **48 durante las primeras 10 partidas** (jugador nuevo) | [VERIFICAR] |
| E3 | Piso | Nadie baja de 100 | [VERIFICAR] |
| E4 | Probabilidad esperada | Fórmula Elo estándar (400 puntos = 10 a 1) | estándar |
| E5 | Equipos (2v2, 3v3) | Se usa el promedio del equipo contra el del rival; cada integrante se mueve con su propio K | [VERIFICAR] |
| E6 | Qué partidas suman | Sólo clasificatorias contra personas. Las de Bot **no** (RF-02) | SRS |
| E7 | Cuenta | Las clasificatorias exigen cuenta registrada (RF-01) | SRS |
| E8 | Quién lo aplica | Siempre el servidor autoritativo; el cliente sólo lo usa para anticipar "+X / −Y" | decisión técnica |
| E9 | Ligas / temporadas | No implementadas (RF-19) | pendiente |
