import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'guide_service.dart';
import 'location_service.dart';
import 'moderation.dart';

/// Guias disponíveis para quem pede ajuda: os de preferência (a qualquer
/// distância) e os que atendem a até 1 km da posição atual, sempre com esse
/// raio, qualquer que seja o raio do mapa.
class GuideFinder extends ChangeNotifier {
  GuideFinder._();

  static final instance = GuideFinder._();

  /// Depois disso, abrir a lista busca de novo.
  static const staleAfter = Duration(minutes: 2);

  LatLng? me;
  List<GuideMatch> matches = const [];
  Set<String> preferredIds = const {};
  bool loading = false;

  /// Aviso quando a localização não está disponível.
  String? locationNote;
  String? error;
  DateTime? _at;
  String? _uid;

  GuideMatch? byId(String id) {
    for (final m in matches) {
      if (m.guide.id == id) return m;
    }
    return null;
  }

  void refreshIfStale(String uid) {
    final at = _at;
    if (loading) return;
    if (uid != _uid ||
        at == null ||
        DateTime.now().difference(at) > staleAfter) {
      // Fora do build: quem chama costuma estar em initState.
      Future.microtask(() => refresh(uid));
    }
  }

  Future<void> refresh(String uid) async {
    loading = true;
    error = null;
    _uid = uid;
    notifyListeners();
    try {
      final located = await LocationService.current();
      me = located.latLng;
      locationNote = located.error;

      final links = await FirebaseFirestore.instance
          .collection('guideLinks')
          .where('personId', isEqualTo: uid)
          .where('status', isEqualTo: 'aceito')
          .limit(30)
          .get();
      preferredIds = {
        for (final d in links.docs) d.data()['guideId'] as String? ?? '',
      }..remove('');

      final blocked = await Moderation.blockedIds(uid)
          .catchError((_) => <String>{});
      final found = await Future.wait([
        if (me != null) GuideLinks.near(me!),
        if (preferredIds.isNotEmpty) GuideLinks.byIds(preferredIds),
      ]);
      // Quem a pessoa bloqueou some da lista.
      matches = rankGuides(
        guides: found.expand((l) => l).where((g) => !blocked.contains(g.id)),
        preferredIds: preferredIds,
        me: me,
        myUid: uid,
      );
      _at = DateTime.now();
    } catch (_) {
      error = 'Não foi possível buscar guias agora. Tente de novo.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Ao sair da conta, nada fica guardado.
  void clear() {
    me = null;
    matches = const [];
    preferredIds = const {};
    _at = null;
    _uid = null;
    notifyListeners();
  }
}
