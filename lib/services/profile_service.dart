import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'guide_service.dart';

/// Quantos dias esperar entre trocas de cada dado (iguais às regras).
class ProfileLimits {
  ProfileLimits._();

  /// Nome e nome social: evita perfis que mudam de nome entre atendimentos.
  static const nameDays = 30;
  static const phoneDays = 7;

  /// Próxima data em que a troca é aceita, ou `null` se já pode.
  static DateTime? nextChange(DateTime? last, int days, DateTime now) {
    if (last == null) return null;
    final next = last.add(Duration(days: days));
    return now.isAfter(next) ? null : next;
  }
}

/// Uma alteração de nome ou contato (`users/{uid}/history`). Só a pessoa e
/// a equipe leem; ninguém edita.
class ChangeEntry {
  const ChangeEntry({
    required this.field,
    required this.oldValue,
    required this.newValue,
    this.at,
  });

  /// 'nome', 'nome social', 'telefone' ou 'e-mail'.
  final String field;
  final String oldValue;
  final String newValue;
  final DateTime? at;

  static ChangeEntry fromMap(Map<String, dynamic> data) => ChangeEntry(
    field: data['field'] as String? ?? '',
    oldValue: data['old'] as String? ?? '',
    newValue: data['new'] as String? ?? '',
    at: (data['at'] as Timestamp?)?.toDate(),
  );

  /// Frase curta para a lista de alterações.
  String get description {
    final from = oldValue.isEmpty ? '(vazio)' : oldValue;
    final to = newValue.isEmpty ? '(vazio)' : newValue;
    return field == 'e-mail'
        ? 'E-mail: troca pedida de $from para $to'
        : '${field[0].toUpperCase()}${field.substring(1)}: $from → $to';
  }
}

/// Situação de nome e contatos lida da conta (`users/{uid}`).
class AccountInfo {
  const AccountInfo({
    this.name = '',
    this.nickname = '',
    this.phone = '',
    this.nameChangedAt,
    this.phoneChangedAt,
  });

  final String name;
  final String nickname;
  final String phone;
  final DateTime? nameChangedAt;
  final DateTime? phoneChangedAt;

  static AccountInfo fromMap(Map<String, dynamic>? data) => data == null
      ? const AccountInfo()
      : AccountInfo(
          name: data['displayName'] as String? ?? '',
          nickname: data['nickname'] as String? ?? '',
          phone: data['phone'] as String? ?? '',
          nameChangedAt: (data['nameChangedAt'] as Timestamp?)?.toDate(),
          phoneChangedAt: (data['phoneChangedAt'] as Timestamp?)?.toDate(),
        );
}

/// Nome, contatos, histórico e foto de perfil.
class ProfileService {
  ProfileService._();

  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection('users').doc(uid);

  static CollectionReference<Map<String, dynamic>> _history(String uid) =>
      _user(uid).collection('history');

  static DocumentReference<Map<String, dynamic>> photoDoc(String uid) =>
      _db.collection('profilePhotos').doc(uid);

  static DocumentReference<Map<String, dynamic>> requestPhotoDoc(
    String requestId,
    String uid,
  ) => _db
      .collection('guideRequests')
      .doc(requestId)
      .collection('photos')
      .doc(uid);

  static Future<AccountInfo> account(String uid) async =>
      AccountInfo.fromMap((await _user(uid).get()).data());

  /// Alterações mais recentes primeiro.
  static Stream<List<ChangeEntry>> history(String uid, {int limit = 50}) =>
      _history(uid)
          .orderBy('at', descending: true)
          .limit(limit)
          .snapshots()
          .map((s) => [for (final d in s.docs) ChangeEntry.fromMap(d.data())]);

  /// Confirma a senha antes de mudar nome ou contatos.
  static Future<void> reauthenticate(String password) async {
    final user = FirebaseAuth.instance.currentUser!;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email!, password: password),
    );
  }

  static Map<String, dynamic> _entry(String field, String old, String next) => {
    'field': field,
    'old': old,
    'new': next,
    'at': FieldValue.serverTimestamp(),
  };

  /// Troca o nome ([real] = nome do documento) ou o nome social, com o
  /// registro no histórico na mesma gravação. Guia verificado que troca o
  /// nome real perde o selo e fica indisponível até se verificar de novo.
  /// [publicName] é o nome que os outros passam a ver.
  static Future<void> changeName({
    required String uid,
    required bool real,
    required String oldValue,
    required String newValue,
    required String publicName,
  }) async {
    final guideRef = _db.collection('guides').doc(uid);
    final guide = await guideRef.get();
    final entry = _history(uid).doc();
    final batch = _db.batch()
      ..set(entry, _entry(real ? 'nome' : 'nome social', oldValue, newValue))
      ..set(_user(uid), {
        real ? 'displayName' : 'nickname': newValue,
        'nameChangedAt': FieldValue.serverTimestamp(),
        'lastChangeId': entry.id,
      }, SetOptions(merge: true));
    if (guide.exists) {
      final verified = guide.data()?['verified'] == true;
      batch.update(guideRef, {
        'name': publicName,
        'updatedAt': FieldValue.serverTimestamp(),
        if (real && verified) ...{
          'verified': false,
          'verifiedAt': FieldValue.delete(),
          'photoVerified': false,
          'active': false,
        },
      });
    }
    await batch.commit();
    if (real) {
      await FirebaseAuth.instance.currentUser?.updateDisplayName(newValue);
    }
  }

  static Future<void> changePhone({
    required String uid,
    required String oldValue,
    required String newValue,
  }) async {
    final entry = _history(uid).doc();
    final batch = _db.batch()
      ..set(entry, _entry('telefone', oldValue, newValue))
      ..set(_user(uid), {
        'phone': newValue,
        'phoneChangedAt': FieldValue.serverTimestamp(),
        'lastChangeId': entry.id,
      }, SetOptions(merge: true));
    await batch.commit();
  }

  /// Manda o link de confirmação para o e-mail novo. A troca só vale depois
  /// do clique; o Firebase avisa o e-mail antigo, com um link para desfazer.
  static Future<void> changeEmail({
    required String uid,
    required String oldValue,
    required String newValue,
  }) async {
    final user = FirebaseAuth.instance.currentUser!;
    await user.verifyBeforeUpdateEmail(newValue);
    await _history(uid).add(_entry('e-mail', oldValue, newValue));
  }

  /// Depois de confirmar o e-mail novo, a conta passa a mostrar o novo.
  static Future<void> syncEmail(String uid, String email) =>
      _user(uid).set({'email': email}, SetOptions(merge: true));

  // ------------------------------------------------------------- foto

  static Stream<Uint8List?> photoOf(String uid) =>
      photoDoc(uid)
          .snapshots()
          .map((s) => (s.data()?['image'] as Blob?)?.bytes)
          .handleError((_) {});

  static Future<Uint8List?> loadPhoto(String uid) async {
    try {
      final snap = await photoDoc(uid).get();
      return (snap.data()?['image'] as Blob?)?.bytes;
    } catch (_) {
      return null;
    }
  }

  /// Grava a foto (já recortada). A conferência com a selfie volta a ficar
  /// pendente, e a foto nova vai para os acompanhamentos em aberto.
  static Future<void> savePhoto(
    String uid,
    Uint8List bytes, {
    required bool share,
  }) async {
    final guideRef = _db.collection('guides').doc(uid);
    final guide = await guideRef.get();
    final batch = _db.batch()
      ..set(photoDoc(uid), {
        'image': Blob(bytes),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    if (guide.exists && guide.data()?['photoVerified'] == true) {
      batch.update(guideRef, {'photoVerified': false});
    }
    await batch.commit();
    if (share) {
      for (final id in await _openRequestIds(uid)) {
        await requestPhotoDoc(
          id,
          uid,
        ).set({'image': Blob(bytes), 'at': FieldValue.serverTimestamp()});
      }
    } else {
      await _removeShared(uid);
    }
  }

  /// Apaga a foto e as cópias nos acompanhamentos.
  static Future<void> removePhoto(String uid) async {
    final guideRef = _db.collection('guides').doc(uid);
    final guide = await guideRef.get();
    final batch = _db.batch()..delete(photoDoc(uid));
    if (guide.exists && guide.data()?['photoVerified'] == true) {
      batch.update(guideRef, {'photoVerified': false});
    }
    await batch.commit();
    await _removeShared(uid);
  }

  /// Leva a foto para um pedido: só a outra parte vê, e só com o pedido
  /// aceito ou em andamento (as regras conferem).
  static Future<void> shareWith(GuideRequest request, String uid) async {
    final bytes = await loadPhoto(uid);
    if (bytes == null) return;
    try {
      await requestPhotoDoc(
        request.id,
        uid,
      ).set({'image': Blob(bytes), 'at': FieldValue.serverTimestamp()});
    } catch (_) {}
  }

  /// Foto da outra parte no pedido, se ela compartilhou.
  static Stream<Uint8List?> requestPhoto(String requestId, String uid) =>
      requestPhotoDoc(requestId, uid)
          .snapshots()
          .map((s) => (s.data()?['image'] as Blob?)?.bytes)
          .handleError((_) {});

  static Future<List<String>> _openRequestIds(String uid) async {
    final ids = <String>{};
    for (final field in const ['requesterId', 'guideId']) {
      try {
        final snap = await _db
            .collection('guideRequests')
            .where(field, isEqualTo: uid)
            .where('status', whereIn: ['pendente', 'aceito', 'em_andamento'])
            .limit(50)
            .get();
        ids.addAll(snap.docs.map((d) => d.id));
      } catch (_) {}
    }
    return ids.toList();
  }

  static Future<void> _removeShared(String uid) async {
    for (final id in await _openRequestIds(uid)) {
      try {
        await requestPhotoDoc(id, uid).delete();
      } catch (_) {}
    }
  }
}
