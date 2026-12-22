# Servidor de partidas - Truco Uruguayo

Servidor autoritativo en Dart. Reparte las cartas, valida cada jugada con el
mismo motor que la app (`truco_core`), busca rival, lleva las cuentas y paga las
monedas. Cada jugador recibe sólo sus cartas.

## Probarlo en la computadora

Hace falta el SDK de Flutter (incluye Dart).

```sh
# 1. Servidor, sin base de datos (todo se pierde al cerrarlo)
cd server
dart pub get
dart run bin/server.dart

# 2. App, en otra terminal
cd client
flutter run --dart-define=TRUCO_SERVER=ws://localhost:8080
```

En el emulador de Android la computadora es `ws://10.0.2.2:8080`. En un teléfono
de la misma red Wi-Fi, la IP de la computadora (`ws://192.168.x.x:8080`). Para
jugar contra uno mismo hacen falta dos dispositivos, o la app en Windows y otra
en el navegador (`-d chrome`): comparten servidor, pero no cuenta.

Sin `TRUCO_SERVER` la app muestra el modo online como "Próximamente". Las
versiones `--release` sólo aceptan `wss://` (conexión cifrada).

## Configuración

Variables de entorno; todas son opcionales.

| Variable | Por defecto | Qué hace |
| --- | --- | --- |
| `PORT` | 8080 | Puerto |
| `DATABASE_URL` | (memoria) | `postgresql://usuario:clave@host/base`. Exige TLS salvo `?sslmode=disable` |
| `HUMAN_REWARD` | 2 | Monedas por ganarle a una persona |
| `BOT_REWARD` | 1 | Monedas por ganarle al bot |
| `BOT_FALLBACK_SECONDS` | 20 | Cuánto se busca una persona antes de poner un bot |
| `MAX_BOT_REWARDS_PER_DAY` | 10 | Victorias contra el bot que pagan, por jugador en 24 h |
| `MAX_MATCHES_PER_PAIR` | 5 | Veces que la búsqueda cruza a los mismos dos en 24 h |
| `TURN_SECONDS` | 30 | Tiempo por turno |
| `RECONNECT_SECONDS` | 45 | Espera por cada corte de conexión |
| `RECONNECT_TOTAL_SECONDS` | 120 | Espera total por cortes en una partida |
| `NEXT_HAND_SECONDS` | 10 | Espera máxima entre manos |
| `MAX_NEW_ACCOUNTS_PER_HOUR` | 20 | Cuentas nuevas por IP |
| `CLIENT_IP_HEADER` | (ninguno) | Encabezado con la IP real si hay un proxy delante (`Fly-Client-IP` en Fly.io) |

## Reglas de las monedas

- Entrar a una partida no cuesta nada y perder no resta.
- Pagan las partidas de la búsqueda. Las salas con código, no: dos amigos podrían
  dejarse ganar para juntar monedas.
- Los topes diarios existen por lo mismo: las monedas se van a vender, así que no
  puede ser gratis fabricarlas en cantidad.
- Pasado el tope contra el bot se puede seguir jugando, sin premio.
- Cada movimiento queda en la tabla `ledger`; el saldo es siempre su suma.
- Una partida paga una sola vez. Si el servidor se cae, las que estaban en curso
  se anulan.

## Límites conocidos

- Es **un único proceso**: las mesas y la búsqueda viven en memoria. No se pueden
  correr dos copias a la vez.
- La cuenta es de invitado y vive en el dispositivo: si se borra la app, se pierde.
  Antes de vender monedas hay que poder vincularla a Google o Apple, y guardar el
  token en Keychain / Keystore.

## Pruebas

```sh
dart test                      # sin base de datos
TEST_DATABASE_URL='postgresql://postgres@localhost/prueba?sslmode=disable' dart test
```
