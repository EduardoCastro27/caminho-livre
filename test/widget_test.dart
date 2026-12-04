import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:caminho_livre/main.dart';
import 'package:caminho_livre/state/app_state.dart';

void main() {
  testWidgets('mostra a página de abertura antes do login', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
    await tester.pumpWidget(const CaminhoLivreApp());
    await tester.pump();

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
    await tester.pumpWidget(const CaminhoLivreApp());
    await tester.pump();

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
