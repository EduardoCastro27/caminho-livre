import 'package:caminho_livre/admin/reports_section.dart';
import 'package:caminho_livre/services/moderation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 7, 12);

  group('Medidas da equipe', () {
    test('suspensão vale até a data e depois some', () {
      final s = ModerationStatus.fromMap({
        'status': 'suspenso',
        'until': Timestamp.fromDate(DateTime(2026, 12, 14)),
        'reason': 'Pediu Pix',
      });
      expect(s.restrictedAt(now), isTrue);
      expect(s.messageAt(now), contains('suspensa até 14/12'));
      expect(s.restrictedAt(DateTime(2026, 12, 15)), isFalse);
      expect(s.messageAt(DateTime(2026, 12, 15)), isEmpty);
    });

    test('banimento não expira; advertência só avisa', () {
      final ban = ModerationStatus.fromMap({'status': 'banido'});
      expect(ban.restrictedAt(DateTime(2030)), isTrue);
      final warn = ModerationStatus.fromMap({'status': 'advertencia'});
      expect(warn.restrictedAt(now), isFalse);
      expect(warn.messageAt(now), contains('advertência'));
      expect(ModerationStatus.fromMap(null).messageAt(now), isEmpty);
    });

    test('id do bloqueio é quem bloqueou + bloqueado', () {
      expect(Moderation.blockId('a', 'b'), 'a_b');
    });
  });

  test('contas com sinais de alerta, das mais preocupantes às menos', () {
    ReportItem report(String target, {String status = 'aberta'}) => ReportItem(
      id: 'r$target$status',
      targetId: target,
      targetName: target.toUpperCase(),
      reason: 'x',
      status: status,
    );
    final list = accountSignals(
      reports: [
        report('ana'),
        report('ana', status: 'arquivada'),
        report('rui'),
      ],
      requests: [
        {'status': 'cancelado', 'requesterId': 'bia', 'requesterName': 'Bia'},
        {'status': 'cancelado', 'requesterId': 'bia', 'requesterName': 'Bia'},
        {'status': 'cancelado', 'requesterId': 'bia', 'requesterName': 'Bia'},
        {
          'status': 'encerrado',
          'endedBy': 'solicitante',
          'requesterId': 'bia',
          'guideId': 'rui',
          'guideName': 'Rui',
        },
        {'status': 'cancelado', 'requesterId': 'leo', 'requesterName': 'Leo'},
      ],
    );
    expect(list.map((s) => s.uid), ['ana', 'rui', 'bia']);
    expect(list.first.reports, 2);
    expect(list.first.openReports, 1);
    expect(list[1].endedByOther, 1);
    expect(list[2].cancels, 3);
  });
}
