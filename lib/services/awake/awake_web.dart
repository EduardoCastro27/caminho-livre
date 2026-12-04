import 'dart:js_interop';
import 'dart:js_interop_unsafe';

const isWeb = true;

JSObject? _sentinel;
bool _wanted = false;
bool _listening = false;

Future<void> keepOn() async {
  _wanted = true;
  await _request();
  if (!_listening) {
    _listening = true;
    // O navegador solta o bloqueio quando a aba some; pede de novo na volta.
    final document = globalContext['document'] as JSObject;
    document.callMethod(
      'addEventListener'.toJS,
      'visibilitychange'.toJS,
      (() {
        final state = (document['visibilityState'] as JSString?)?.toDart;
        if (_wanted && state == 'visible') _request();
      }).toJS,
    );
  }
}

Future<void> _request() async {
  try {
    final navigator = globalContext['navigator'] as JSObject;
    final wakeLock = navigator['wakeLock'] as JSObject?;
    if (wakeLock == null) return;
    final promise = wakeLock.callMethod(
      'request'.toJS,
      'screen'.toJS,
    ) as JSPromise<JSObject>;
    _sentinel = await promise.toDart;
  } catch (_) {
    // Sem suporte ou negado (ex.: economia de bateria): segue sem bloqueio.
  }
}

Future<void> release() async {
  _wanted = false;
  final s = _sentinel;
  _sentinel = null;
  if (s == null) return;
  try {
    await (s.callMethod('release'.toJS) as JSPromise<JSAny?>).toDart;
  } catch (_) {}
}
