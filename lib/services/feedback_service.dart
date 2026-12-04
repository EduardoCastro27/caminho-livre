import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/user_profile.dart';

enum AlertTone { info, warning, danger, success }

/// Feedback assistivo multimodal: voz, vibração e sinal sonoro.
class FeedbackService {
  FeedbackService._();

  static final FeedbackService instance = FeedbackService._();

  FlutterTts? _tts;
  bool _ready = false;

  Future<FlutterTts?> _engine() async {
    if (_ready) return _tts;
    _ready = true;
    try {
      final tts = FlutterTts();
      await tts.setLanguage('pt-BR');
      await tts.setSpeechRate(0.5);
      await tts.awaitSpeakCompletion(false);
      _tts = tts;
    } catch (_) {
      _tts = null; // Plataforma sem síntese de voz.
    }
    return _tts;
  }

  Future<void> speak(String text) async {
    final tts = await _engine();
    if (tts == null) return;
    try {
      await tts.stop();
      await tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }

  Future<void> vibrate(AlertTone tone) async {
    try {
      switch (tone) {
        case AlertTone.danger:
          await HapticFeedback.heavyImpact();
          await Future<void>.delayed(const Duration(milliseconds: 140));
          await HapticFeedback.heavyImpact();
          await Future<void>.delayed(const Duration(milliseconds: 140));
          await HapticFeedback.heavyImpact();
        case AlertTone.warning:
          await HapticFeedback.mediumImpact();
          await Future<void>.delayed(const Duration(milliseconds: 160));
          await HapticFeedback.mediumImpact();
        case AlertTone.info:
        case AlertTone.success:
          await HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  Future<void> chime(AlertTone tone) async {
    try {
      await SystemSound.play(
        tone == AlertTone.info || tone == AlertTone.success
            ? SystemSoundType.click
            : SystemSoundType.alert,
      );
    } catch (_) {}
  }

  /// Emite o alerta pelos canais que a pessoa escolheu.
  Future<void> alert(
    String message,
    FeedbackPreferences prefs, {
    AlertTone tone = AlertTone.info,
    bool speakIt = true,
  }) async {
    if (prefs.vibration) unawaited(vibrate(tone));
    if (prefs.sounds) unawaited(chime(tone));
    if (prefs.voice && speakIt) await speak(message);
  }
}
