import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:truco_client/app.dart';
import 'package:truco_client/features/game/controller/game_controller.dart';
import 'package:truco_client/features/game/controller/offline_game_controller.dart';
import 'package:truco_client/features/game/presentation/game_screen.dart';
import 'package:truco_client/features/modes/game_mode.dart';
import 'package:truco_client/features/ranked/ranked_service.dart';
import 'package:truco_core/truco_core.dart';

/// Servicio clasificatorio de mentira que "ya funciona": prueba que la
/// estructura deja enchufar una implementación real sin tocar la pantalla.
class _ReadyRankedService implements RankedService {
  @override
  RankedAvailability get availability => RankedAvailability.ready;

  @override
  Future<RankedProfile?> loadProfile() async =>
      const RankedProfile(rating: 1234, gamesPlayed: 10, wins: 7, losses: 3);

  @override
  Future<GameController> findMatch(GameMode mode) async =>
      OfflineGameController();
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  group('Menú principal', () {
    testWidgets('muestra el título y los botones Jugar, Partidas Elo y Reglas', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());

      expect(find.text('TRUCO URUGUAYO'), findsOneWidget);
      expect(find.text('Jugar'), findsOneWidget);
      expect(find.text('Partidas Elo'), findsOneWidget);
      expect(find.text('Reglas'), findsOneWidget);
      expect(find.text('Próximamente'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final size in const [
      Size(360, 640),
      Size(390, 844),
      Size(440, 956),
      Size(800, 600),
    ]) {
      testWidgets(
        'sin overflow en ${size.width.toInt()}x${size.height.toInt()}',
        (WidgetTester tester) async {
          _setSize(tester, size);
          await tester.pumpWidget(const TrucoApp());
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Jugar', () {
    testWidgets('lista los tres modos; dos están como Próximamente', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Jugar'));
      await tester.pumpAndSettle();

      expect(find.text('1 vs 1 contra el Bot'), findsOneWidget);
      expect(find.text('1 vs 1 contra jugador'), findsOneWidget);
      expect(find.text('2 vs 2'), findsOneWidget);
      expect(find.text('Próximamente'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin overflow en 360x640', (WidgetTester tester) async {
      _setSize(tester, const Size(360, 640));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Jugar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('un modo próximamente no abre la partida: avisa', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Jugar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('2 vs 2'));
      await tester.pump();

      expect(find.byType(GameScreen), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('próximamente'), findsOneWidget);
    });

    testWidgets('1 vs 1 contra el Bot abre la partida con su título', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Jugar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1 vs 1 contra el Bot'));
      await tester.pumpAndSettle();

      expect(find.byType(GameScreen), findsOneWidget);
      expect(find.text('1 vs 1 contra el Bot'), findsOneWidget); // AppBar
      expect(tester.takeException(), isNull);
    });

    testWidgets('el botón atrás pide confirmación y vuelve a los modos', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Jugar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 vs 1 contra el Bot'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('¿Abandonar la partida?'), findsOneWidget);

      // "Seguir jugando" se queda en la partida.
      await tester.tap(find.text('Seguir jugando'));
      await tester.pumpAndSettle();
      expect(find.byType(GameScreen), findsOneWidget);

      // "Abandonar" vuelve a la lista de modos.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abandonar'));
      await tester.pumpAndSettle();
      expect(find.byType(GameScreen), findsNothing);
      expect(find.text('Elegí cómo querés jugar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Partidas Elo', () {
    testWidgets('sin servidor: Elo vacío, modos clasificatorios y reglas', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Partidas Elo'));
      await tester.pumpAndSettle();

      expect(find.text('Tu Elo'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(
        find.text('Las partidas clasificatorias estarán disponibles pronto.'),
        findsOneWidget,
      );
      expect(find.text('Clasificatoria 1 vs 1'), findsOneWidget);
      expect(find.text('Clasificatoria 2 vs 2'), findsOneWidget);
      expect(
        find.text('Las partidas contra el Bot no suman Elo.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Clasificatoria 1 vs 1'));
      await tester.pump();
      expect(find.byType(GameScreen), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin overflow en 360x640', (WidgetTester tester) async {
      _setSize(tester, const Size(360, 640));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Partidas Elo'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('con un servicio listo muestra el perfil y abre la mesa', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(TrucoApp(rankedService: _ReadyRankedService()));
      await tester.tap(find.text('Partidas Elo'));
      await tester.pumpAndSettle();

      expect(find.text('1234'), findsOneWidget);
      expect(find.textContaining('10 partidas'), findsOneWidget);

      await tester.tap(find.text('Clasificatoria 1 vs 1'));
      await tester.pumpAndSettle();
      expect(find.byType(GameScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Reglas', () {
    testWidgets('abre la pantalla y muestra los 4 apartados pedidos', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Reglas'));
      await tester.pumpAndSettle();

      expect(find.text('Reglas'), findsWidgets);
      expect(find.text('Táctica y objetivo'), findsOneWidget);
      expect(find.text('Cartas'), findsOneWidget);
      expect(find.text('Valor del Envido'), findsOneWidget);
      expect(find.text('Valor de la Flor'), findsOneWidget);

      // Verificamos contenidos clave
      expect(find.textContaining('30 puntos'), findsWidgets);
      expect(find.textContaining('Mayor (30 pts)'), findsOneWidget);
      expect(find.textContaining('Perico (27 pts)'), findsOneWidget);
      expect(find.textContaining('Carta Sustituta'), findsOneWidget);
      expect(find.textContaining('Precedencia absoluta'), findsOneWidget);
      expect(find.textContaining('47 puntos'), findsOneWidget);
      expect(find.textContaining('Las Negras'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('los cantos y máximos coinciden con el motor del juego', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Reglas'));
      await tester.pumpAndSettle();

      const sample = Sample(TrucoCard(3, Suit.oro));
      int flor(List<TrucoCard> hand) =>
          FlorCalculator.evaluate(hand, sample).score;
      final maxPlain = flor(const [
        TrucoCard(7, Suit.copa),
        TrucoCard(6, Suit.copa),
        TrucoCard(5, Suit.copa),
      ]);
      final maxPieces = flor(const [
        TrucoCard(2, Suit.oro),
        TrucoCard(4, Suit.oro),
        TrucoCard(5, Suit.oro),
      ]);
      expect(find.textContaining('máx. $maxPlain pts'), findsOneWidget);
      expect(
        find.textContaining('Máximo absoluto de Flor: $maxPieces puntos'),
        findsOneWidget,
      );

      // Sólo se explican los cantos de flor que el juego permite.
      expect(find.textContaining('• Contraflor:'), findsOneWidget);
      expect(find.textContaining('• Con Flor me achico:'), findsOneWidget);
      expect(find.textContaining('Con Flor Envido'), findsNothing);
      expect(find.textContaining('al Resto'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final size in const [
      Size(360, 640),
      Size(390, 844),
      Size(440, 956),
    ]) {
      testWidgets(
        'sin overflow en ${size.width.toInt()}x${size.height.toInt()}',
        (WidgetTester tester) async {
          _setSize(tester, size);
          await tester.pumpWidget(const TrucoApp());
          await tester.tap(find.text('Reglas'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('botón atrás vuelve al menú principal', (
      WidgetTester tester,
    ) async {
      _setSize(tester, const Size(440, 956));
      await tester.pumpWidget(const TrucoApp());
      await tester.tap(find.text('Reglas'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('TRUCO URUGUAYO'), findsOneWidget);
      expect(find.text('Jugar'), findsOneWidget);
      expect(find.text('Reglas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Créditos', () {
    for (final size in const [Size(360, 640), Size(800, 600)]) {
      testWidgets(
        'desde el menú muestra el crédito de las voces en '
        '${size.width.toInt()}x${size.height.toInt()}',
        (WidgetTester tester) async {
          _setSize(tester, size);
          await tester.pumpWidget(const TrucoApp());
          await tester.ensureVisible(find.text('Créditos'));
          await tester.tap(find.text('Créditos'));
          await tester.pumpAndSettle();

          // Atribución exigida por la licencia de las grabaciones.
          expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
          expect(find.text('https://www.openslr.org/61/'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.scrollUntilVisible(
            find.text('Licencias de software'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Licencias de software'));
          await tester.pumpAndSettle();
          expect(find.byType(LicensePage), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
