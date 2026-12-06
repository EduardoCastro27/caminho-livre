import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'location_service.dart';

/// Compartilha a posição de quem pediu ajuda com o guia, só enquanto o
/// pedido está aceito e a pessoa deixou ligado. Para sozinho quando o pedido
/// é concluído ou cancelado, e a posição é apagada do pedido ao parar.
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
    _status = ref.snapshots().listen((doc) {
      if (doc.data()?['status'] != 'aceito') unawaited(stop(clear: false));
    }, onError: (_) {});
  }

  Future<void> _send(Position p, {bool force = false}) async {
    final ref = _ref;
    if (ref == null) return;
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
  }

  /// Para de compartilhar. Com [clear], apaga a última posição do pedido.
  Future<void> stop({bool clear = true}) async {
    final ref = _ref;
    _ref = null;
    _lastSent = null;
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
