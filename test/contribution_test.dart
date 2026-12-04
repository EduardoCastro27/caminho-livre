import 'package:caminho_livre/models/community.dart';
import 'package:caminho_livre/models/indicator.dart';
import 'package:caminho_livre/services/voice_input_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('comandos de voz da gravação', () {
    test('reconhece as frases principais', () {
      expect(parseRecordingCommand('iniciar gravação'), RecordingCommand.start);
      expect(parseRecordingCommand('Começar'), RecordingCommand.start);
      expect(parseRecordingCommand('pausar gravação'), RecordingCommand.pause);
      expect(parseRecordingCommand('continuar'), RecordingCommand.resume);
      expect(
        parseRecordingCommand('finalizar gravação'),
        RecordingCommand.finish,
      );
      expect(parseRecordingCommand('terminar'), RecordingCommand.finish);
      expect(
        parseRecordingCommand('cancelar gravação'),
        RecordingCommand.cancel,
      );
    });

    test('ignora fala sem comando', () {
      expect(parseRecordingCommand('bom dia'), isNull);
      expect(parseRecordingCommand(null), isNull);
    });
  });

  group('atualidade dos registros', () {
    final now = DateTime(2026, 12, 1);

    test('confirmação recente mantém o registro atual', () {
      final f = Freshness(
        createdAt: DateTime(2026, 1, 1),
        lastConfirmedAt: DateTime(2026, 11, 20),
      );
      expect(f.possiblyOutdated(now: now), isFalse);
      expect(f.lastActivity, DateTime(2026, 11, 20));
    });

    test('muito tempo sem confirmação fica possivelmente desatualizado', () {
      final f = Freshness(createdAt: DateTime(2026, 5, 1));
      expect(f.possiblyOutdated(now: now), isTrue);
    });

    test('obra expira antes', () {
      final f = Freshness(createdAt: DateTime(2026, 10, 1));
      expect(f.possiblyOutdated(now: now), isFalse);
      expect(f.possiblyOutdated(isWork: true, now: now), isTrue);
    });

    test(
      'contestação depois da última confirmação marca como desatualizado',
      () {
        final f = Freshness(
          createdAt: DateTime(2026, 11, 1),
          lastConfirmedAt: DateTime(2026, 11, 10),
          lastContestedAt: DateTime(2026, 11, 15),
        );
        expect(f.contested, isTrue);
        expect(f.possiblyOutdated(now: now), isTrue);
      },
    );
  });

  test('nível sugerido é o mais grave das condições', () {
    expect(
      ProblemType.suggestedLevel([
        ProblemType.byName('Calçada estreita'),
        ProblemType.byName('Piso irregular'),
      ]),
      IndicatorLevel.caution,
    );
    expect(
      ProblemType.suggestedLevel([
        ProblemType.byName('Piso irregular'),
        ProblemType.byName('Degrau sem rampa'),
      ]),
      IndicatorLevel.blocked,
    );
    // Categoria antiga continua sendo entendida.
    expect(ProblemType.byName('Degrau').name, 'Degrau sem rampa');
  });
}
