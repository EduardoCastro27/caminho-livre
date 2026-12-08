import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:via_livre/main.dart';
import 'package:via_livre/screens/opening_screen.dart';
import 'package:via_livre/state/app_state.dart';

/// Deixa a animação de abertura terminar.
Future<void> passOpening(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(OpeningScreen.duration);
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('a abertura mostra o nome e some sozinha', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
    await tester.pumpWidget(const ViaLivreApp());
    await tester.pump(OpeningScreen.duration * 0.95);
    expect(find.text('Via Livre'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Abrindo o aplicativo')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OpeningScreen), findsNothing);
  });

  testWidgets('um toque pula a abertura', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
    await tester.pumpWidget(const ViaLivreApp());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(OpeningScreen));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OpeningScreen), findsNothing);
    expect(find.text('Criar conta gratuita'), findsWidgets);
  });

  testWidgets('mostra a página de abertura antes do login', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
    await tester.pumpWidget(const ViaLivreApp());
    await passOpening(tester);

    expect(
      find.text('Saiba como está o caminho antes de sair de casa'),
      findsOneWidget,
    );
    expect(find.text('Criar conta gratuita'), findsWidgets);
    expect(find.text('Explorar como visitante'), findsWidgets);
  });

  testWidgets('modo visitante abre o app com as quatro abas', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
    await tester.pumpWidget(const ViaLivreApp());
    await passOpening(tester);

    await tester.tap(find.text('Explorar como visitante').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Para onde vamos?'), findsOneWidget);
    expect(find.text('Buscar'), findsOneWidget);
    for (final tab in ['Início', 'Guias', 'Registrar', 'Perfil']) {
      expect(find.text(tab), findsWidgets);
    }
    expect(find.text('SOS'), findsOneWidget);
  });
}
