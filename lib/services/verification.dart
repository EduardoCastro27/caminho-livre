import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Situação da verificação de identidade de um guia
/// (`verifications/{uid}`).
class VerificationInfo {
  const VerificationInfo({this.status = '', this.note = '', this.submittedAt});

  /// '' (não enviada), 'enviado', 'aprovado' ou 'recusado'.
  final String status;

  /// Motivo da recusa, escrito pela equipe.
  final String note;
  final DateTime? submittedAt;

  bool get sent => status == 'enviado';
  bool get approved => status == 'aprovado';
  bool get rejected => status == 'recusado';

  static VerificationInfo fromMap(Map<String, dynamic>? data) => data == null
      ? const VerificationInfo()
      : VerificationInfo(
          status: data['status'] as String? ?? '',
          note: data['note'] as String? ?? '',
          submittedAt: (data['submittedAt'] as Timestamp?)?.toDate(),
        );
}

/// Verificação manual pela equipe: o guia envia a foto de um documento e uma
/// selfie; a equipe confere no portal e dá o selo. As fotos são apagadas
/// depois da decisão.
class Verification {
  Verification._();

  static final _db = FirebaseFirestore.instance;

  /// Tamanho máximo de cada foto (igual às regras).
  static const maxImageBytes = 700000;

  static const kinds = ['documento', 'selfie'];

  static DocumentReference<Map<String, dynamic>> doc(String uid) =>
      _db.collection('verifications').doc(uid);

  static DocumentReference<Map<String, dynamic>> image(
    String uid,
    String kind,
  ) => doc(uid).collection('images').doc(kind);

  static Stream<VerificationInfo> of(String uid) =>
      doc(uid).snapshots().map((s) => VerificationInfo.fromMap(s.data()));

  /// Envia documento e selfie numa gravação só.
  static Future<void> submit({
    required String uid,
    required String name,
    required Uint8List document,
    required Uint8List selfie,
  }) async {
    final batch = _db.batch()
      ..set(image(uid, 'documento'), {
        'image': Blob(document),
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(image(uid, 'selfie'), {
        'image': Blob(selfie),
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(doc(uid), {
        'name': name,
        'status': 'enviado',
        'submittedAt': FieldValue.serverTimestamp(),
      });
    await batch.commit();
  }

  /// A equipe aprova (dá o selo) ou recusa. As fotos saem na mesma gravação.
  /// Com [photoMatches], a foto de perfil foi comparada com a selfie e o
  /// guia pode ganhar o selo de confiança.
  static Future<void> decide({
    required String uid,
    required bool approve,
    String note = '',
    bool photoMatches = false,
  }) async {
    final guide = _db.collection('guides').doc(uid);
    final guideExists = (await guide.get()).exists;
    final batch = _db.batch()
      ..update(doc(uid), {
        'status': approve ? 'aprovado' : 'recusado',
        'note': note.trim(),
        'reviewedAt': FieldValue.serverTimestamp(),
      });
    for (final kind in kinds) {
      batch.delete(image(uid, kind));
    }
    if (guideExists) {
      batch.update(guide, {
        'verified': approve,
        'verifiedAt': approve
            ? FieldValue.serverTimestamp()
            : FieldValue.delete(),
        'photoVerified': approve && photoMatches,
      });
    }
    await batch.commit();
  }
}
