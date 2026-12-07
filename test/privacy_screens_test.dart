import 'package:caminho_livre/screens/privacy_policy_screen.dart';
import 'package:caminho_livre/screens/profile_screen.dart';
import 'package:caminho_livre/screens/register_basic_screen.dart';
import 'package:caminho_livre/state/app_state.dart';
import 'package:caminho_livre/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
  scaffoldMessengerKey: AppState.instance.messengerKey,
  theme: AppTheme.light(),
  home: home,
);

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppState.instance.load();
  });

  testWidgets('cadastro exige aceitar a política', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app(const RegisterBasicScreen()));
    expect(find.text('Li e aceito a política de privacidade'), findsOneWidget);

    await tester.tap(find.text('Continuar'));
    await tester.pump();
    expect(
      find.text('Para criar a conta, é preciso aceitar a política.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Li e aceito a política de privacidade'));
    await tester.pump();
    expect(
      find.text('Para criar a conta, é preciso aceitar a política.'),
      findsNothing,
    );
  });

  testWidgets('política de privacidade abre sem erro', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app(const PrivacyPolicyScreen()));
    await tester.scrollUntilVisible(
      find.text('Seus direitos'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Seus direitos'), findsOneWidget);
    expect(find.textContaining('Perfil > Seus dados'), findsWidgets);
  });

  testWidgets('perfil mostra a seção Seus dados', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app(const ProfileScreen()));
    await tester.pump();
    expect(find.text('Seus dados'), findsOneWidget);
    expect(find.text('Política de privacidade'), findsOneWidget);
  });
}
