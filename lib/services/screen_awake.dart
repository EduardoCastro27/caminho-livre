import 'awake/awake_stub.dart'
    if (dart.library.js_interop) 'awake/awake_web.dart'
    as impl;

/// Mantém a tela acesa durante a gravação e a navegação no navegador.
///
/// No iPhone (PWA) o GPS para quando a tela apaga, porque o Safari não
/// permite localização em segundo plano. No Android o app usa o serviço em
/// primeiro plano e isto não faz nada.
class ScreenAwake {
  ScreenAwake._();

  static Future<void> on() => impl.keepOn();

  static Future<void> off() => impl.release();

  /// Verdadeiro no navegador, onde a tela precisa ficar acesa.
  static bool get needed => impl.isWeb;
}
