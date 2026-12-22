# Arquitectura del Sistema - Truco Uruguayo

## 1. Visión General de la Arquitectura

El sistema implementa una arquitectura desacoplada basada en el principio **Clean Architecture** y **Servidor Autoritativo Zero-Trust**. 

```
+--------------------------------------------------------------------------+
|                              CLIENTE FLUTTER                             |
|  +-------------------+  +---------------------+  +--------------------+  |
|  |  Capa de UI       |  |  Gestión de Estado  |  |  Servicios Red/    |  |
|  |  (Widgets/Canvas) |  |  (Bloc / Cubit)     |  |  Almacenamiento    |  |
|  +---------+---------+  +----------+----------+  +---------+----------+  |
|            |                       |                       |             |
|            +-----------------------+                       |             |
|                                    v                       v             |
|                     +-----------------------------+  (WSS / REST)        |
|                     |     Motor Local (Offline)   |        |             |
|                     |     package:truco_core      |        |             |
|                     +-----------------------------+        |             |
+------------------------------------------------------------+-------------+
                                                             |
                                      +----------------------+
                                      v
+--------------------------------------------------------------------------+
|                       SERVIDOR AUTORITATIVO (BACKEND)                    |
|  +--------------------------------------------------------------------+  |
|  | Gateway WebSocket (WSS) / API REST (HTTPS con TLS 1.2 / 1.3)        |  |
|  +---------------------------------+----------------------------------+  |
|                                    |                                     |
|  +---------------------------------v----------------------------------+  |
|  | Orquestador de Partidas y Salas (Game Rooms Manager)               |  |
|  | -> Valida turnos, cantos y estado mediante:                       |  |
|  |    package:truco_core (Mismo motor de reglas que el cliente)       |  |
|  +-------------------+--------------------------------+---------------+  |
|                      |                                |                  |
|  +-------------------v---------------+  +-------------v---------------+  |
|  | Caché en Memoria (Redis)          |  | Persistencia Relacional     |  |
|  | - Mesas activas, colas matchmaking|  | - PostgreSQL (Usuarios,     |  |
|  | - Snapshots de reconexión rápida  |  |   Estadísticas, ELO, Logs)  |  |
|  +-----------------------------------+  +-----------------------------+  |
+--------------------------------------------------------------------------+
```

---

## 2. El Paquete Compartido: `core` (Single Source of Truth)

Para evitar desincronizaciones de reglas entre el juego offline y online:
1. `core` es una biblioteca pura de Dart (sin dependencias de `dart:ui`, `flutter`, ni `dart:io`).
2. Implementa de forma determinista:
   - **Modelos**: `Card`, `Suit`, `Sample`, `Player`, `Team`, `Hand`, `Round`.
   - **Jerarquía y Sustitución**: Ordenamiento de matas y piezas considerando la muestra y el Rey (12) sustituto.
   - **Evaluadores de Cantos**: Algoritmos exactos para Flor, Con Flor Envido, Contraflor al Resto, Envido, Real Envido, Falta Envido y Truco.
   - **Árbitro de Mano**: Resolución de rondas y pardas (empates) según P1 a P6 del SRS.

---

## 3. Protocolo de Comunicación en Tiempo Real (WebSockets)

Toda la comunicación de partida utiliza mensajes en formato JSON estandarizado:

El punto de entrada es `/ws`. Los nombres están en `core/lib/src/protocol/messages.dart`.

### 3.1 Cliente -> Servidor
- `HELLO`: primer mensaje (`{ token?, name? }`). Sin token crea una cuenta de invitado; con token retoma la cuenta y la partida en curso.
- `QUICK_MATCH` / `CANCEL_QUEUE`: busca rival (si no aparece nadie, juega un bot) o deja de buscar.
- `CREATE_ROOM` / `JOIN_ROOM`: sala privada con código (`{ code }`).
- `PLAY_CARD` (`{ cardId: "espada_2" }`), `CALL_BET` (`{ betType }`), `RESPOND_BET` (`{ response }`), `FOLD_HAND`: jugadas.
- `NEXT_HAND`: listo para la mano siguiente.
- `LEAVE_MATCH`: abandona y pierde.
- `HEARTBEAT`: el servidor lo contesta igual.

### 3.2 Servidor -> Cliente
- `WELCOME`: cuenta, saldo y premios vigentes. Trae el `token` sólo si la cuenta es nueva.
- `QUEUE_WAITING`, `QUEUE_CANCELLED`, `ROOM_CREATED`: estado de la espera.
- `MATCH_STARTED`: asiento propio, rival, si es un bot y cuántas monedas paga ganar.
- `EVENTS`: lo que acaba de pasar y la vista actualizada del destinatario (`HandView`), que incluye sus jugadas posibles.
- `RECONNECT_SNAPSHOT`: la vista completa, al volver de un corte.
- `OPPONENT_DISCONNECTED` / `OPPONENT_RECONNECTED`.
- `MATCH_ENDED`: ganador, motivo, monedas ganadas y saldo. Incluye las semillas de los mazos para auditar los repartos; no se revelan antes porque descubren cartas no mostradas.
- `ERROR`: `{ code, message }`.

---

## 4. Tolerancia a Fallos

1. **Un solo proceso**: las mesas activas viven en la memoria del servidor; PostgreSQL guarda cuentas, partidas e historial de monedas. Al reiniciarse, las partidas en curso se anulan. Redis y varios procesos quedan para cuando la cantidad de jugadores lo justifique.
2. **Ventana de reconexión de 45 segundos**: si se corta un jugador, su turno se congela y el rival ve la espera. Si no vuelve, pierde. Hay un máximo de 120 segundos por partida.
3. **Turnos de 30 segundos**: al vencer se juega solo (la carta más baja, o "No quiero"). A la tercera vez seguida, pierde.

La configuración está en [server/README.md](../server/README.md).
