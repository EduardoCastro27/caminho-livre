import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Próximo estado do contador de envios (`rateLimits/{uid}`).
///
/// As mesmas contas são conferidas em `firestore.rules`: a janela dura 24 h a
/// partir do primeiro envio, e dentro dela cabem [RecordQuota.perWindow]
/// registros. Retorna `null` quando o limite foi atingido.
QuotaStep? nextQuota({
  required DateTime now,
  DateTime? windowStart,
  int count = 0,
}) {
  final expired =
      windowStart == null || !now.isBefore(windowStart.add(RecordQuota.window));
  if (expired) return const QuotaStep(newWindow: true, count: 1);
  if (count >= RecordQuota.perWindow) return null;
  return QuotaStep(newWindow: false, count: count + 1);
}

class QuotaStep {
  const QuotaStep({required this.newWindow, required this.count});

  final bool newWindow;
  final int count;
}

/// Limite de registros por pessoa, contra spam e vandalismo.
class RecordQuota {
  RecordQuota._();

  /// Igual ao limite em `firestore.rules`.
  static const perWindow = 20;
  static const window = Duration(hours: 24);

  static DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      FirebaseFirestore.instance.collection('rateLimits').doc(uid);

  /// Soma um envio ao contador no mesmo [batch] do registro. As regras só
  /// aceitam um registro novo se o contador for atualizado junto.
  /// Retorna `false` se a pessoa já chegou ao limite.
  static Future<bool> reserve(WriteBatch batch, String uid) async {
    final doc = _doc(uid);
    final snap = await doc.get();
    final data = snap.data();
    final step = nextQuota(
      now: DateTime.now(),
      windowStart: (data?['windowStart'] as Timestamp?)?.toDate(),
      count: (data?['count'] as num?)?.toInt() ?? 0,
    );
    if (step == null) return false;
    batch.set(doc, {
      'count': step.count,
      'windowStart': step.newWindow
          ? FieldValue.serverTimestamp()
          : data!['windowStart'],
      'lastWrite': FieldValue.serverTimestamp(),
    });
    return true;
  }
}

/// Direitos do titular (LGPD, art. 18): baixar e excluir os próprios dados.
class AccountService {
  AccountService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _mine(
    String collection,
    String field,
    String uid,
  ) async =>
      (await _db.collection(collection).where(field, isEqualTo: uid).get())
          .docs;

  /// Tudo o que está guardado na nuvem sobre a pessoa, em formato legível.
  static Future<Map<String, dynamic>> export(User user) async {
    final uid = user.uid;
    final results = await Future.wait([
      _db.collection('users').doc(uid).get(),
      _db.collection('guides').doc(uid).get(),
      _mine('occurrences', 'reporterId', uid),
      _mine('segments', 'reporterId', uid),
      _mine('guideRequests', 'requesterId', uid),
      _mine('guideRequests', 'guideId', uid),
      _mine('guideLinks', 'guideId', uid),
      _mine('guideLinks', 'personId', uid),
      _mine('liveShares', 'ownerId', uid),
      _mine('reports', 'reporterId', uid),
      _mine('blocks', 'blocker', uid),
      _db.collection('moderation').doc(uid).get(),
      _db.collection('verifications').doc(uid).get(),
      _db.collection('people').doc(uid).get(),
      _db.collection('profilePhotos').doc(uid).get(),
      _db
          .collection('users')
          .doc(uid)
          .collection('history')
          .orderBy('at')
          .get()
          .then((s) => s.docs),
    ]);
    final requests = [
      ...results[4] as List<QueryDocumentSnapshot<Map<String, dynamic>>>,
      ...results[5] as List<QueryDocumentSnapshot<Map<String, dynamic>>>,
    ];
    final messages = <Map<String, dynamic>>[];
    for (final r in requests) {
      final snap = await r.reference.collection('messages').get();
      for (final m in snap.docs) {
        messages.add({'pedido': r.id, ...m.data()});
      }
    }
    Map<String, dynamic>? data(Object? snap) =>
        (snap as DocumentSnapshot<Map<String, dynamic>>).data();
    List<Map<String, dynamic>> docs(Object? list) => [
      for (final d
          in list! as List<QueryDocumentSnapshot<Map<String, dynamic>>>)
        {'id': d.id, ...d.data()},
    ];
    return _plain({
      'geradoEm': DateTime.now().toIso8601String(),
      'conta': {
        'uid': uid,
        'email': user.email,
        'criadaEm': user.metadata.creationTime?.toIso8601String(),
      },
      'perfil': data(results[0]),
      'perfilDeGuia': data(results[1]),
      'pontosRegistrados': docs(results[2]),
      'trechosRegistrados': docs(results[3]),
      'pedidosDeAcompanhamentoFeitos': docs(results[4]),
      'pedidosDeAcompanhamentoRecebidos': docs(results[5]),
      'pessoasQueAcompanho': docs(results[6]),
      'meusGuiasDePreferencia': docs(results[7]),
      'linksDoTrajeto': docs(results[8]),
      'mensagensDosPedidos': messages,
      'denunciasQueFiz': docs(results[9]),
      'pessoasBloqueadas': docs(results[10]),
      'medidaDaEquipe': data(results[11]),
      'verificacaoDeIdentidade': data(results[12]),
      'resumoVistoPelosGuias': data(results[13]),
      'fotoDePerfil': data(results[14]),
      'historicoDeAlteracoes': docs(results[15]),
      'observacao':
          'Contatos de emergência, destinos recentes e, sem o seu '
          'consentimento, as informações de saúde ficam só no aparelho.',
    });
  }

  /// Converte tipos do Firestore em valores que viram JSON.
  static dynamic _plain(Object? value) => switch (value) {
    Timestamp t => t.toDate().toIso8601String(),
    GeoPoint g => {'lat': g.latitude, 'lng': g.longitude},
    Blob _ => '(imagem)',
    DocumentReference r => r.path,
    Map m => {for (final e in m.entries) '${e.key}': _plain(e.value)},
    List l => [for (final e in l) _plain(e)],
    _ => value,
  };

  /// Exclui a conta. Pede a senha de novo, porque o Firebase exige login
  /// recente para essa operação.
  ///
  /// [answered] são os registros que a pessoa confirmou ou contestou
  /// ("colecao/id"), para apagar essas respostas também.
  static Future<void> deleteAccount({
    required String password,
    required bool deleteRecords,
    Iterable<String> answered = const [],
  }) async {
    final user = FirebaseAuth.instance.currentUser!;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email!, password: password),
    );
    final uid = user.uid;

    final refs = <DocumentReference>[];
    if (deleteRecords) {
      for (final collection in ['occurrences', 'segments']) {
        for (final d in await _mine(collection, 'reporterId', uid)) {
          if (d.data()['hasPhoto'] == true) {
            refs.add(d.reference.collection('photo').doc('main'));
          }
          refs.add(d.reference);
        }
      }
    }
    for (final key in answered) {
      final parts = key.split('/');
      if (parts.length != 2) continue;
      refs.add(
        _db.collection(parts[0]).doc(parts[1]).collection('feedback').doc(uid),
      );
    }
    // Mensagens, fotos e código do encontro saem antes do pedido.
    for (final field in ['requesterId', 'guideId']) {
      for (final d in await _mine('guideRequests', field, uid)) {
        final messages = await d.reference.collection('messages').get();
        refs.addAll(messages.docs.map((m) => m.reference));
        final r = d.data();
        for (final person in {r['requesterId'], r['guideId']}) {
          if (person is String && person.isNotEmpty) {
            refs.add(d.reference.collection('photos').doc(person));
          }
        }
        if (field == 'requesterId') {
          refs.add(d.reference.collection('private').doc('meeting'));
        }
        refs.add(d.reference);
      }
    }
    for (final (collection, field) in [
      ('liveShares', 'ownerId'),
      ('reports', 'reporterId'),
      ('blocks', 'blocker'),
    ]) {
      refs.addAll(
        (await _mine(collection, field, uid)).map((d) => d.reference),
      );
    }
    for (final field in ['guideId', 'personId']) {
      refs.addAll(
        (await _mine('guideLinks', field, uid)).map((d) => d.reference),
      );
    }
    // Fotos da verificação de identidade, se ainda existirem.
    for (final kind in ['documento', 'selfie']) {
      refs.add(
        _db.collection('verifications').doc(uid).collection('images').doc(kind),
      );
    }
    refs
      ..add(_db.collection('people').doc(uid))
      ..add(_db.collection('verifications').doc(uid));

    // Lotes de até 450 exclusões (o limite do Firestore é 500).
    for (var i = 0; i < refs.length; i += 450) {
      final batch = _db.batch();
      for (final ref in refs.skip(i).take(450)) {
        batch.delete(ref);
      }
      await batch.commit();
    }
    // Por último, juntos: a foto sai com o perfil de guia, e o histórico
    // só pode sair com a conta (ver as regras).
    final history = await _db
        .collection('users')
        .doc(uid)
        .collection('history')
        .limit(400)
        .get();
    final last = _db.batch()
      ..delete(_db.collection('profilePhotos').doc(uid))
      ..delete(_db.collection('guides').doc(uid))
      ..delete(_db.collection('users').doc(uid));
    for (final h in history.docs) {
      last.delete(h.reference);
    }
    await last.commit();
    // O contador de envios só pode ser apagado depois que a janela de 24 h
    // termina; se ainda estiver aberta, ele fica sem ligação com a conta.
    try {
      await _db.collection('rateLimits').doc(uid).delete();
    } catch (_) {}
    await user.delete();
  }
}
