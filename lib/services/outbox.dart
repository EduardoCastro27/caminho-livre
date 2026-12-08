import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_service.dart';

/// Registro esperando para ser enviado.
///
/// Os dados ficam em JSON no aparelho: pontos como `[lat, lng]` e a foto em
/// base64. `createdAt` é preenchido pelo servidor na hora do envio.
class PendingRecord {
  const PendingRecord({
    required this.id,
    required this.collection,
    required this.data,
    required this.savedAt,
    this.photo,
  });

  /// Id do documento, escolhido antes do envio: reenviar não duplica.
  final String id;
  final String collection;
  final Map<String, dynamic> data;
  final DateTime savedAt;
  final String? photo;

  bool get isSegment => collection == 'segments';

  Map<String, dynamic> toJson() => {
    'id': id,
    'collection': collection,
    'data': data,
    'savedAt': savedAt.toIso8601String(),
    'photo': ?photo,
  };

  static PendingRecord? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'], collection = json['collection'];
    final data = json['data'];
    if (id is! String || collection is! String || data is! Map) return null;
    return PendingRecord(
      id: id,
      collection: collection,
      data: Map<String, dynamic>.from(data),
      savedAt: DateTime.tryParse('${json['savedAt']}') ?? DateTime.now(),
      photo: json['photo'] as String?,
    );
  }

  /// Converte para os tipos do Firestore.
  Map<String, dynamic> firestoreData() => {
    for (final e in data.entries)
      e.key: e.key == 'points'
          ? [
              for (final p in (e.value as List).cast<List<dynamic>>())
                GeoPoint((p[0] as num).toDouble(), (p[1] as num).toDouble()),
            ]
          : e.value,
    'createdAt': FieldValue.serverTimestamp(),
  };
}

/// Resultado de uma tentativa de envio.
enum SendResult { sent, offline, quotaFull, rejected }

/// Fila de envios que sobrevive a falta de sinal e ao fechamento do app.
///
/// Cada registro é gravado no aparelho antes de qualquer tentativa. O envio
/// só acontece depois de uma leitura no servidor dar certo (prova de que há
/// conexão), e confere se o documento já existe, para que uma tentativa
/// anterior que chegou ao servidor sem resposta não vire duplicado.
class Outbox extends ChangeNotifier {
  Outbox._();

  static final Outbox instance = Outbox._();

  static const _key = 'via_livre_outbox_v1';

  /// Chave usada antes da troca de nome: lida uma vez para não perder
  /// registros que ainda não foram enviados.
  static const _legacyKey = 'caminho_livre_outbox_v1';

  /// Limite de itens guardados (fotos ocupam espaço no aparelho).
  static const maxItems = 15;

  List<PendingRecord> _items = const [];
  Timer? _retry;
  bool _flushing = false;

  /// Avisado quando o servidor recusa um registro da fila (ex.: regra mudou).
  void Function(PendingRecord record)? onRejected;

  List<PendingRecord> get items => _items;
  bool get isEmpty => _items.isEmpty;
  bool get isFull => _items.length >= maxItems;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key) ?? prefs.getString(_legacyKey);
      if (raw != null) {
        _items = (jsonDecode(raw) as List<dynamic>)
            .map(PendingRecord.fromJson)
            .whereType<PendingRecord>()
            .toList();
      }
    } catch (_) {
      _items = const [];
    }
    notifyListeners();
    _schedule();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode([for (final i in _items) i.toJson()]),
      );
    } catch (_) {}
  }

  /// Guarda o registro no aparelho e tenta enviar na hora.
  Future<SendResult> add(PendingRecord record) async {
    _items = [..._items, record];
    await _save();
    notifyListeners();
    final result = await _send(record);
    if (result == SendResult.sent || result == SendResult.rejected) {
      await _remove(record.id);
    }
    _schedule();
    return result;
  }

  Future<void> discard(String id) => _remove(id);

  Future<void> _remove(String id) async {
    _items = [
      for (final i in _items)
        if (i.id != id) i,
    ];
    await _save();
    notifyListeners();
  }

  /// Tenta enviar tudo o que está na fila. Retorna quantos foram enviados.
  Future<int> flush() async {
    if (_flushing || _items.isEmpty) return 0;
    _flushing = true;
    var sent = 0;
    try {
      for (final record in [..._items]) {
        final result = await _send(record);
        if (result == SendResult.offline || result == SendResult.quotaFull) {
          break;
        }
        if (result == SendResult.sent) sent++;
        if (result == SendResult.rejected) onRejected?.call(record);
        await _remove(record.id);
      }
    } finally {
      _flushing = false;
      _schedule();
    }
    return sent;
  }

  /// Tenta de novo a cada minuto enquanto houver algo na fila.
  void _schedule() {
    _retry?.cancel();
    _retry = _items.isEmpty
        ? null
        : Timer(const Duration(minutes: 1), () => unawaited(flush()));
  }

  Future<SendResult> _send(PendingRecord record) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return SendResult.offline;
    final db = FirebaseFirestore.instance;
    final doc = db.collection(record.collection).doc(record.id);
    try {
      // Leitura no servidor: confirma a conexão e evita duplicar.
      final existing = await doc
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 12));
      if (existing.exists) return SendResult.sent;

      final batch = db.batch()..set(doc, record.firestoreData());
      if (!await RecordQuota.reserve(batch, user.uid)) {
        return SendResult.quotaFull;
      }
      if (record.photo != null) {
        batch.set(doc.collection('photo').doc('main'), {
          'image': Blob(Uint8List.fromList(base64Decode(record.photo!))),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit().timeout(const Duration(seconds: 25));
      return SendResult.sent;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') return SendResult.offline;
      // Uma tentativa anterior pode ter chegado ao servidor nesse meio tempo.
      try {
        final again = await doc.get(const GetOptions(source: Source.server));
        if (again.exists) return SendResult.sent;
      } catch (_) {
        return SendResult.offline;
      }
      return SendResult.rejected;
    } catch (_) {
      // Sem conexão ou tempo esgotado: fica na fila.
      return SendResult.offline;
    }
  }
}
