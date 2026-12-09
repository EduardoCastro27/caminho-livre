import 'package:cloud_firestore/cloud_firestore.dart';

/// Motivos de denúncia, na ordem em que aparecem.
const reportReasons = [
  'Pediu dinheiro, Pix ou algo em troca',
  'Assédio ou comportamento inadequado',
  'Me senti inseguro(a)',
  'Não apareceu ou abandonou o trajeto',
  'Perfil falso ou golpe',
  photoReportReason,
  'Outro motivo',
];

/// Motivo usado ao denunciar uma foto de perfil.
const photoReportReason = 'Foto imprópria ou falsa';

/// Situação de uma denúncia (`reports`).
const reportStatusLabels = {
  'aberta': 'Aberta',
  'arquivada': 'Arquivada',
  'advertencia': 'Advertência enviada',
  'suspenso': 'Conta suspensa',
  'banido': 'Conta banida',
};

/// Medida da equipe sobre uma conta (`moderation/{uid}`), em degraus:
/// advertência, suspensão por um prazo e banimento.
class ModerationStatus {
  const ModerationStatus({this.status = '', this.until, this.reason = ''});

  final String status;
  final DateTime? until;
  final String reason;

  static const none = ModerationStatus();

  static ModerationStatus fromMap(Map<String, dynamic>? data) => data == null
      ? none
      : ModerationStatus(
          status: data['status'] as String? ?? '',
          until: (data['until'] as Timestamp?)?.toDate(),
          reason: data['reason'] as String? ?? '',
        );

  bool get banned => status == 'banido';

  bool suspendedAt(DateTime now) =>
      status == 'suspenso' && until != null && now.isBefore(until!);

  /// Sem poder pedir ajuda, atender, conversar ou ficar disponível.
  bool restrictedAt(DateTime now) => banned || suspendedAt(now);

  bool get warned => status == 'advertencia';

  String messageAt(DateTime now) {
    if (banned) {
      return 'Sua conta foi banida pela equipe e não pode mais pedir ou '
          'oferecer acompanhamento.';
    }
    if (suspendedAt(now)) {
      final d = until!;
      return 'Sua conta está suspensa até '
          '${d.day.toString().padLeft(2, '0')}/'
          '${d.month.toString().padLeft(2, '0')}. Até lá, não é possível '
          'pedir ou oferecer acompanhamento.';
    }
    if (warned) {
      return 'Você recebeu uma advertência da equipe. Novas denúncias podem '
          'levar à suspensão da conta.';
    }
    return '';
  }
}

/// Denúncias, bloqueios e a situação da conta.
class Moderation {
  Moderation._();

  static final _db = FirebaseFirestore.instance;

  static String blockId(String blocker, String blocked) =>
      '${blocker}_$blocked';

  /// Denuncia uma pessoa. A equipe revisa e, se for o caso, aplica uma
  /// medida. Quem foi denunciado não sabe quem denunciou.
  static Future<void> report({
    required String reporterId,
    required String targetId,
    required String targetName,
    required String reason,
    String details = '',
    String requestId = '',
    required String where,
  }) => _db.collection('reports').add({
    'reporterId': reporterId,
    'targetId': targetId,
    'targetName': targetName,
    'reason': reason,
    if (details.trim().isNotEmpty) 'details': details.trim(),
    if (requestId.isNotEmpty) 'requestId': requestId,
    'where': where,
    'status': 'aberta',
    'createdAt': FieldValue.serverTimestamp(),
  });

  /// Bloqueia: a pessoa some da lista e não consegue mais mandar pedidos.
  static Future<void> block({
    required String blocker,
    required String blocked,
    required String blockedName,
  }) => _db.collection('blocks').doc(blockId(blocker, blocked)).set({
    'blocker': blocker,
    'blocked': blocked,
    'blockedName': blockedName,
    'createdAt': FieldValue.serverTimestamp(),
  });

  static Future<void> unblock(String blocker, String blocked) =>
      _db.collection('blocks').doc(blockId(blocker, blocked)).delete();

  static Stream<QuerySnapshot<Map<String, dynamic>>> myBlocks(String uid) => _db
      .collection('blocks')
      .where('blocker', isEqualTo: uid)
      .limit(200)
      .snapshots();

  /// Ids das pessoas que [uid] bloqueou.
  static Future<Set<String>> blockedIds(String uid) async {
    final snap = await _db
        .collection('blocks')
        .where('blocker', isEqualTo: uid)
        .limit(200)
        .get();
    return {for (final d in snap.docs) d.data()['blocked'] as String? ?? ''}
      ..remove('');
  }

  static Stream<ModerationStatus> statusOf(String uid) => _db
      .collection('moderation')
      .doc(uid)
      .snapshots()
      .map((s) => ModerationStatus.fromMap(s.data()))
      .handleError((_) {});

  /// Medida da equipe (portal). [days] vale para a suspensão.
  static Future<void> apply({
    required String uid,
    required String status,
    required String reason,
    int days = 7,
    String reportId = '',
  }) async {
    final batch = _db.batch()
      ..set(_db.collection('moderation').doc(uid), {
        'status': status,
        'reason': reason,
        if (status == 'suspenso')
          'until': Timestamp.fromDate(DateTime.now().add(Duration(days: days))),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    if (reportId.isNotEmpty) {
      batch.update(_db.collection('reports').doc(reportId), {
        'status': status,
        'resolvedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  /// Retira a medida (a conta volta ao normal).
  static Future<void> lift(String uid) =>
      _db.collection('moderation').doc(uid).delete();

  /// A equipe tira uma foto de perfil imprópria ou falsa: apaga a foto, a
  /// cópia no pedido denunciado e a conferência do selo.
  static Future<void> removePhoto({
    required String uid,
    String requestId = '',
    String reportId = '',
  }) async {
    final guide = _db.collection('guides').doc(uid);
    final guideExists = (await guide.get()).exists;
    final batch = _db.batch()..delete(_db.collection('profilePhotos').doc(uid));
    if (requestId.isNotEmpty) {
      batch.delete(
        _db
            .collection('guideRequests')
            .doc(requestId)
            .collection('photos')
            .doc(uid),
      );
    }
    if (guideExists) batch.update(guide, {'photoVerified': false});
    if (reportId.isNotEmpty) {
      batch.update(_db.collection('reports').doc(reportId), {
        'status': 'arquivada',
        'resolvedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  static Future<void> archive(String reportId) =>
      _db.collection('reports').doc(reportId).update({
        'status': 'arquivada',
        'resolvedAt': FieldValue.serverTimestamp(),
      });
}
