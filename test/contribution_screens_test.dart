import 'package:caminho_livre/screens/contribution_details_screen.dart';
import 'package:caminho_livre/screens/route_recording_screen.dart';
import 'package:caminho_livre/state/app_state.dart';
import 'package:caminho_livre/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
  scaffoldMessengerKey: AppState.instance.messengerKey,
  theme: AppTheme.light(),
  home: home,
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
  });

  testWidgets('detalhes do trecho mostram as quatro etapas sem erro', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        const ContributionDetailsScreen(
          line: [LatLng(-1.4554, -48.4902), LatLng(-1.4556, -48.4894)],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('1. O que você encontrou?'), findsOneWidget);
    expect(find.text('2. Nível de acessibilidade'), findsOneWidget);
    expect(find.text('3. Foto (opcional)'), findsOneWidget);
    expect(find.text('4. Descrição (opcional)'), findsOneWidget);
    expect(find.text('Enviar para o mapa'), findsOneWidget);

    // Escolher uma condição grave sugere o nível vermelho.
    await tester.tap(find.text('Degrau sem rampa'));
    await tester.pump();
    expect(
      find.text('Sugerimos pelo que você marcou. Você pode trocar.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('gravação começa pela explicação e pelo botão grande', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const RouteRecordingScreen()));
    await tester.pump();
    expect(find.text('Gravar trecho'), findsWidgets);
    expect(find.text('Grave caminhando, descreva depois'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
