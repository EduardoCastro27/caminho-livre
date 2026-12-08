import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'firebase_options.dart';
import 'screens/home_shell.dart';
import 'screens/landing_screen.dart';
import 'screens/opening_screen.dart';
import 'screens/track_screen.dart';
import 'services/feedback_service.dart';
import 'services/outbox.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (_) {
    // Sem Firebase o app abre em modo local (sem login nem dados da comunidade).
  }
  // Link do trajeto aberto por um contato de confiança: só o mapa, sem login.
  final track = Uri.base.queryParameters['acompanhar'];
  if (kIsWeb && track != null && track.isNotEmpty && Firebase.apps.isNotEmpty) {
    runApp(TrackApp(token: track));
    return;
  }
  await AppState.instance.load();
  if (Firebase.apps.isNotEmpty) {
    // Guarda no aparelho o que já foi carregado do mapa, para abrir sem
    // sinal. No Android e no iOS isso já vem ligado.
    if (kIsWeb) {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
      );
    }
    final outbox = Outbox.instance;
    outbox.onRejected = (_) => AppState.instance.announce(
      'Um registro guardado no aparelho foi recusado pelo servidor e '
      'descartado.',
      tone: AlertTone.warning,
    );
    await outbox.load();
    unawaited(outbox.flush());
    // Tenta de novo ao voltar para o app (o sinal pode ter voltado).
    AppLifecycleListener(onResume: () => unawaited(outbox.flush()));
  }
  runApp(const ViaLivreApp());
}

class ViaLivreApp extends StatelessWidget {
  const ViaLivreApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        return MaterialApp(
          title: 'Via Livre',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: state.messengerKey,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.darkMode ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) {
            // Aplica a escala de texto escolhida sobre a do sistema.
            final media = MediaQuery.of(context);
            final system = media.textScaler.scale(1);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(
                  (system * state.textScale.factor).clamp(1.0, 2.4),
                ),
              ),
              child: child!,
            );
          },
          home: const OpeningGate(child: RootGate()),
        );
      },
    );
  }
}

/// App reduzido para quem recebeu o link do trajeto.
class TrackApp extends StatelessWidget {
  const TrackApp({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Via Livre • Trajeto',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: TrackScreen(token: token),
  );
}

/// Mostra a página de abertura para quem ainda não entrou nem escolheu
/// explorar como visitante; caso contrário, o app principal.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) => AppState.instance.canUseApp
          ? const HomeShell()
          : const LandingScreen(),
    );
  }
}
