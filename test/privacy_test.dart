import 'package:caminho_livre/models/user_profile.dart';
import 'package:caminho_livre/services/account_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('limite de envios', () {
    final start = DateTime(2026, 12, 4, 10);

    test('primeiro envio abre a janela', () {
      final step = nextQuota(now: start)!;
      expect(step.newWindow, isTrue);
      expect(step.count, 1);
    });

    test('dentro da janela soma um', () {
      final step = nextQuota(
        now: start.add(const Duration(hours: 3)),
        windowStart: start,
        count: 5,
      )!;
      expect(step.newWindow, isFalse);
      expect(step.count, 6);
    });

    test('bloqueia ao chegar no limite', () {
      expect(
        nextQuota(
          now: start.add(const Duration(hours: 23)),
          windowStart: start,
          count: RecordQuota.perWindow,
        ),
        isNull,
      );
    });

    test('depois de 24 h zera', () {
      final step = nextQuota(
        now: start.add(const Duration(hours: 24)),
        windowStart: start,
        count: RecordQuota.perWindow,
      )!;
      expect(step.newWindow, isTrue);
      expect(step.count, 1);
    });
  });

  group('dados de saúde', () {
    const profile = UserProfile(
      name: 'Ana',
      conditions: ['Cadeirante'],
      mobilityAids: ['Cadeira de rodas'],
    );

    test('sem consentimento não vão para a conta', () {
      final data = profile.toFirestore();
      for (final key in UserProfile.sensitiveKeys) {
        expect(data.containsKey(key), isFalse, reason: key);
      }
      expect(data['healthConsent'], isFalse);
      // Mas continuam salvos no aparelho.
      expect(profile.toJson()['conditions'], ['Cadeirante']);
    });

    test('com consentimento vão para a conta', () {
      final data = profile.copyWith(healthConsent: true).toFirestore();
      expect(data['conditions'], ['Cadeirante']);
      expect(data['mobilityAids'], ['Cadeira de rodas']);
    });

    test('perfil da nuvem sem consentimento mantém a saúde do aparelho', () {
      final remote = UserProfile.fromJson(const {'displayName': 'Ana'});
      final merged = remote.withLocalHealthFrom(profile);
      expect(merged.conditions, ['Cadeirante']);
      expect(merged.name, 'Ana');
    });

    test('o aparelho lembra o consentimento', () {
      final restored = UserProfile.fromJson(
        profile.copyWith(healthConsent: true).toJson(),
      );
      expect(restored.healthConsent, isTrue);
      expect(restored.conditions, ['Cadeirante']);
    });
  });
}
