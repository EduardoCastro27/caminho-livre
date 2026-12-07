import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'guide_service.dart';

/// Encontro entre quem pediu e o guia: código de confirmação, início do
/// acompanhamento, telefone só depois do início e encerramento a qualquer
/// momento.
class MeetingService {
  MeetingService._();

  static final _db = FirebaseFirestore.instance;
  static final _random = Random.secure();

  /// Tentativas de código que o guia tem antes de precisar de um novo.
  static const maxTries = 5;

  /// Quatro dígitos, fáceis de falar e de digitar.
  static String newCode() =>
      List.generate(4, (_) => _random.nextInt(10)).join();

  static DocumentReference<Map<String, dynamic>> _codeDoc(GuideRequest r) =>
      r.reference!.collection('private').doc('meeting');

  /// O código fica num documento que só quem pediu pode ler. É criado na
  /// primeira vez que a pessoa vê o pedido aceito.
  static Future<String> codeFor(GuideRequest r) async {
    final doc = _codeDoc(r);
    final snap = await doc.get();
    final existing = snap.data()?['code'] as String?;
    if (existing != null) return existing;
    final code = newCode();
    await doc.set({'code': code, 'createdAt': FieldValue.serverTimestamp()});
    return code;
  }

  /// Quem pediu gera outro código (depois de tentativas erradas, por
  /// exemplo). As tentativas do guia voltam a zero.
  static Future<String> renewCode(GuideRequest r) async {
    final code = newCode();
    final batch = _db.batch()
      ..set(_codeDoc(r), {
        'code': code,
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..update(r.reference!, {
        'codeTries': 0,
        'startCode': FieldValue.delete(),
      });
    await batch.commit();
    return code;
  }

  /// O guia digita o código e, se estiver certo, inicia o acompanhamento.
  ///
  /// São duas gravações: a tentativa fica registrada (e contada) antes; só
  /// depois as regras conferem o código para mudar o status. Assim ninguém
  /// consegue testar códigos sem limite.
  static Future<bool> start(
    GuideRequest r,
    String code, {
    required String guidePhone,
  }) async {
    await r.reference!.update({
      'startCode': code.trim(),
      'codeTries': FieldValue.increment(1),
    });
    try {
      await r.reference!.update({
        'status': 'em_andamento',
        'startedAt': FieldValue.serverTimestamp(),
        if (guidePhone.trim().isNotEmpty) 'guidePhone': guidePhone.trim(),
      });
      return true;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  /// Quem pediu passa o telefone depois que o acompanhamento começou.
  static Future<void> shareRequesterPhone(GuideRequest r, String phone) =>
      r.reference!.update({'requesterPhone': phone.trim()});

  /// Qualquer um dos dois encerra, sem penalidade. A posição sai do pedido.
  static Future<void> endForSafety(
    GuideRequest r, {
    required bool byGuide,
    String reason = '',
  }) => r.reference!.update({
    'status': 'encerrado',
    'endedBy': byGuide ? 'guia' : 'solicitante',
    if (reason.trim().isNotEmpty) 'endReason': reason.trim(),
    'requesterLocation': FieldValue.delete(),
    'locationAt': FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

/// Link público do trajeto para os contatos de confiança
/// (`liveShares/{token}`). Quem tem o link vê a posição até o fim do
/// acompanhamento; o token é longo e aleatório e a lista não é pública.
class LiveShare {
  LiveShare._();

  static final _db = FirebaseFirestore.instance;
  static final _random = Random.secure();
  static const _alphabet =
      'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Endereço publicado do app.
  static const siteUrl = 'https://caminho-livre-mvp-20261120.web.app';

  static String newToken() => List.generate(
    24,
    (_) => _alphabet[_random.nextInt(_alphabet.length)],
  ).join();

  static String linkFor(String token) => '$siteUrl/?acompanhar=$token';

  static DocumentReference<Map<String, dynamic>> doc(String token) =>
      _db.collection('liveShares').doc(token);

  static Future<String> create({
    required String ownerId,
    required String ownerName,
    required GuideRequest request,
  }) async {
    final token = newToken();
    await doc(token).set({
      'ownerId': ownerId,
      'ownerName': ownerName,
      'guideName': request.guideName,
      'destination': request.destination,
      'active': true,
      'alert': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return token;
  }

  static Future<void> update(String token, LatLng p) => doc(token).update({
    'position': GeoPoint(p.latitude, p.longitude),
    'at': FieldValue.serverTimestamp(),
  });

  /// Sinaliza que a pessoa não respondeu "Está tudo bem?".
  static Future<void> setAlert(String token, bool alert) =>
      doc(token)
          .update({'alert': alert, 'alertAt': FieldValue.serverTimestamp()});

  /// Fim do acompanhamento: a posição sai do link.
  static Future<void> finish(String token) => doc(token).update({
    'active': false,
    'position': FieldValue.delete(),
    'at': FieldValue.serverTimestamp(),
  });
}

/// Texto para avisar os contatos de confiança.
String trustedContactsMessage({
  required String personName,
  required String guideName,
  required String link,
}) =>
    '$personName está em um acompanhamento com $guideName pelo Caminho Livre. '
    'Acompanhe o trajeto em tempo real: $link';

/// Link do mapa para uma posição (mensagem de SOS).
String mapsLink(LatLng p) =>
    'https://maps.google.com/?q=${p.latitude.toStringAsFixed(6)},'
    '${p.longitude.toStringAsFixed(6)}';
