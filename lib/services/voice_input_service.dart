import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Comandos de voz aceitos durante a gravação de um trecho.
enum RecordingCommand { start, pause, resume, finish, cancel }

/// Interpreta uma frase falada. Aceita variações naturais ("começar a gravar",
/// "pausa", "terminar"), sem exigir a frase exata.
RecordingCommand? parseRecordingCommand(String? text) {
  if (text == null) return null;
  final t = text
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');
  bool has(List<String> words) => words.any(t.contains);
  // A ordem importa: "cancelar gravação" não deve virar "iniciar".
  if (has(['cancel', 'descart', 'desist'])) return RecordingCommand.cancel;
  if (has(['finaliz', 'termin', 'conclu', 'encerr', 'parar', 'pare'])) {
    return RecordingCommand.finish;
  }
  if (has(['pausa', 'pause', 'espera', 'aguard'])) {
    return RecordingCommand.pause;
  }
  if (has(['retom', 'continu', 'volta'])) return RecordingCommand.resume;
  if (has(['inici', 'comec', 'grava', 'start'])) return RecordingCommand.start;
  return null;
}

/// Reconhecimento de voz em português, usado para comandos e para ditar
/// descrições. Funciona no Android e no Chrome; em outras plataformas
/// [available] fica falso e a interface esconde os botões de voz.
class VoiceInput {
  VoiceInput._();

  static final VoiceInput instance = VoiceInput._();

  final _stt = SpeechToText();
  bool _initialized = false;
  bool available = false;
  Completer<String?>? _pending;
  String _lastWords = '';

  bool get isListening => _stt.isListening;

  Future<bool> init() async {
    if (_initialized) return available;
    _initialized = true;
    try {
      available = await _stt.initialize(
        onStatus: (status) {
          if (status == SpeechToText.doneStatus ||
              status == SpeechToText.notListeningStatus) {
            _complete(_lastWords.isEmpty ? null : _lastWords);
          }
        },
        onError: (_) => _complete(null),
      );
    } catch (_) {
      available = false;
    }
    return available;
  }

  void _complete(String? words) {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(words);
  }

  /// Escuta uma fala e devolve o texto reconhecido (ou nulo se nada foi
  /// entendido). [listenFor] limita a duração total.
  Future<String?> listenOnce({
    Duration listenFor = const Duration(seconds: 8),
    Duration pauseFor = const Duration(seconds: 3),
    ValueChanged<String>? onPartial,
  }) async {
    if (!await init()) return null;
    await stop();
    _lastWords = '';
    final pending = _pending = Completer<String?>();
    try {
      await _stt.listen(
        onResult: (result) {
          _lastWords = result.recognizedWords;
          onPartial?.call(_lastWords);
          if (result.finalResult) _complete(_lastWords);
        },
        listenOptions: SpeechListenOptions(
          localeId: kIsWeb ? 'pt-BR' : 'pt_BR',
          listenFor: listenFor,
          pauseFor: pauseFor,
          partialResults: true,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
        ),
      );
    } catch (_) {
      _complete(null);
    }
    return pending.future.timeout(
      listenFor + const Duration(seconds: 2),
      onTimeout: () => _lastWords.isEmpty ? null : _lastWords,
    );
  }

  Future<void> stop() async {
    try {
      if (_stt.isListening) await _stt.stop();
    } catch (_) {}
  }
}
