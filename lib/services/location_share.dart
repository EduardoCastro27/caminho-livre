import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'package:latlong2/latlong.dart';

import 'location_service.dart';
import 'meeting_service.dart';

/// Compartilha a posição de quem pediu ajuda com o guia, só enquanto o
/// pedido está aceito ou em andamento e a pessoa deixou ligado. Para sozinho
/// quando o pedido é concluído, cancelado ou encerrado, e a posição é apagada
/// do pedido ao parar. Se houver um link do trajeto para os contatos
/// ([liveToken]), ele recebe a mesma posição.
class LocationShare extends ChangeNotifier {
  LocationShare._();

  static final instance = LocationShare._();

  /// Intervalo mínimo entre gravações, para poupar bateria e cota.
  static const minInterval = Duration(seconds: 10);

  DocumentReference<Map<String, dynamic>>? _ref;
  StreamSubscription<Position>? _positions;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _status;
  DateTime? _lastSent;
  String? error;

  /// Link público do trajeto (`liveShares/{token}`) que segue esta posição.
  String? liveToken;

  /// Tempo parado (menos de [stillMeters] do mesmo ponto) que dispara a
  /// pergunta "Está tudo bem?" durante o acompanhamento.
  static const stillLimit = Duration(minutes: 10);
  static const stillMeters = 25.0;

  /// Fica verdadeiro quando a pessoa está parada há [stillLimit] com o
  /// acompanhamento em andamento. A tela pergunta se está tudo bem.
  final stillAlert = ValueNotifier<bool>(false);

  (Position, DateTime)? _still;
  Timer? _stillTimer;
  var _inProgress = false;

  /// Reinicia a contagem quando a pessoa se move.
  @visibleForTesting
  void lastMoveCheck(Position p) {
    final anchor = _still;
    if (anchor == null ||
        Geolocator.distanceBetween(
              anchor.$1.latitude,
              anchor.$1.longitude,
              p.latitude,
              p.longitude,
            ) >
            stillMeters) {
      _still = (p, DateTime.now());
      if (stillAlert.value) stillAlert.value = false;
    }
  }

  void _checkStill() {
    final anchor = _still;
    if (!_inProgress || anchor == null || stillAlert.value) return;
    if (DateTime.now().difference(anchor.$2) >= stillLimit) {
      stillAlert.value = true;
    }
  }

  /// A pessoa respondeu que está tudo bem: a contagem recomeça.
  void confirmOk() {
    final anchor = _still;
    if (anchor != null) _still = (anchor.$1, DateTime.now());
    stillAlert.value = false;
  }

  String? get requestId => _ref?.id;

  bool isSharing(String requestId) => _ref?.id == requestId;

  Future<void> start(DocumentReference<Map<String, dynamic>> ref) async {
    await stop();
    final permission = await LocationService.ensurePermission();
    if (permission != null) {
      error = permission;
      notifyListeners();
      return;
    }
    error = null;
    _ref = ref;
    notifyListeners();
    final first = await LocationService.current();
    if (first.position != null) await _send(first.position!, force: true);
    _positions = LocationService.follow(
      distanceFilter: 10,
      background: 'Compartilhando sua localização com o guia',
    ).listen(_send, onError: (_) {});
    _stillTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkStill(),
    );
    _status = ref.snapshots().listen((doc) {
      final status = doc.data()?['status'];
      _inProgress = status == 'em_andamento';
      if (status != 'aceito' && status != 'em_andamento') {
        unawaited(stop(clear: false));
      }
    }, onError: (_) {});
  }

  /// Última posição lida (também usada pelo aviso de "parado há muito tempo").
  Position? last;

  /// Liga o link do trajeto a este compartilhamento e já envia a posição.
  Future<void> attachLive(String token) async {
    liveToken = token;
    notifyListeners();
    final p = last;
    if (p != null) {
      try {
        await LiveShare.update(token, LatLng(p.latitude, p.longitude));
      } catch (_) {}
    }
  }

  Future<void> _send(Position p, {bool force = false}) async {
    final ref = _ref;
    if (ref == null) return;
    last = p;
    lastMoveCheck(p);
    final now = DateTime.now();
    if (!force &&
        _lastSent != null &&
        now.difference(_lastSent!) < minInterval) {
      return;
    }
    _lastSent = now;
    try {
      await ref.update({
        'requesterLocation': GeoPoint(p.latitude, p.longitude),
        'locationAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Pedido encerrado ou sem conexão: o Firestore reenvia ou o status para.
    }
    final token = liveToken;
    if (token != null) {
      try {
        await LiveShare.update(token, LatLng(p.latitude, p.longitude));
      } catch (_) {}
    }
  }

  /// Para de compartilhar. Com [clear], apaga a última posição do pedido.
  Future<void> stop({bool clear = true}) async {
    final ref = _ref;
    final token = liveToken;
    _ref = null;
    liveToken = null;
    _lastSent = null;
    last = null;
    _still = null;
    _inProgress = false;
    _stillTimer?.cancel();
    _stillTimer = null;
    stillAlert.value = false;
    if (token != null) {
      try {
        await LiveShare.finish(token);
      } catch (_) {}
    }
    await _positions?.cancel();
    await _status?.cancel();
    _positions = null;
    _status = null;
    if (ref != null) {
      notifyListeners();
      if (clear) {
        try {
          await ref.update({
            'requesterLocation': FieldValue.delete(),
            'locationAt': FieldValue.delete(),
          });
        } catch (_) {}
      }
    }
  }
}
