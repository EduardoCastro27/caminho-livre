import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import '../models/community.dart';
import '../services/geo.dart';
import '../services/geohash.dart';

/// Consultas Firestore compartilhadas pela interface.
///
/// `Query.snapshots()` devolve um stream broadcast: manter uma única instância
/// por consulta faz com que telas e widgets diferentes escutem o mesmo
/// listener, em vez de abrir uma leitura independente para cada um.
///
/// Acesse apenas depois de `Firebase.initializeApp` (os widgets já validam
/// `Firebase.apps.isEmpty` antes de usar).
class AppQueries {
  AppQueries._();

  static final AppQueries instance = AppQueries._();

  /// Limite do feed de ocorrências e dos marcadores do mapa.
  static const int occurrencesLimit = 200;

  /// Limite de trechos carregados para desenho e listagem.
  static const int segmentsLimit = 200;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Query<Map<String, dynamic>> get _occurrencesQuery => _db
      .collection('occurrences')
      .where('status', whereIn: publishedStatuses)
      .orderBy('createdAt', descending: true)
      .limit(occurrencesLimit);

  /// Trechos publicados. A consulta não ordena por data para não exigir um
  /// índice composto em `segments`.
  Query<Map<String, dynamic>> get _segmentsQuery => _db
      .collection('segments')
      .where('status', whereIn: publishedStatuses)
      .limit(segmentsLimit);

  /// Ocorrências visíveis no mapa (publicadas, confirmadas ou resolvidas).
  late final Stream<QuerySnapshot<Map<String, dynamic>>> approvedOccurrences =
      _occurrencesQuery.snapshots();

  late final Stream<QuerySnapshot<Map<String, dynamic>>> approvedSegments =
      _segmentsQuery.snapshots();

  late final Stream<List<CommunityReport>> reports = approvedOccurrences.map(
    (snap) => snap.docs
        .map(CommunityReport.fromFirestore)
        .whereType<CommunityReport>()
        .toList(),
  );

  late final Stream<List<CommunitySegment>> segments = approvedSegments.map(
    (snap) => snap.docs
        .map(CommunitySegment.fromFirestore)
        .whereType<CommunitySegment>()
        .toList(),
  );

  /// Leitura única usada no cálculo de rotas.
  Future<(List<CommunityReport>, List<CommunitySegment>)>
  communityData() async {
    try {
      final results = await Future.wait([
        _occurrencesQuery.get(),
        _segmentsQuery.get(),
      ]);
      return (
        results[0].docs
            .map(CommunityReport.fromFirestore)
            .whereType<CommunityReport>()
            .toList(),
        results[1].docs
            .map(CommunitySegment.fromFirestore)
            .whereType<CommunitySegment>()
            .toList(),
      );
    } catch (_) {
      return (const <CommunityReport>[], const <CommunitySegment>[]);
    }
  }

  /// Guias voluntários com perfil ativo.
  /// Um stream novo por chamada: cada tela recebe o resultado atual.
  Stream<QuerySnapshot<Map<String, dynamic>>> get activeGuides => _db
      .collection('guides')
      .where('active', isEqualTo: true)
      .limit(50)
      .snapshots();

  /// Pedidos feitos pela pessoa.
  Stream<QuerySnapshot<Map<String, dynamic>>> requestsByMe(String uid) => _db
      .collection('guideRequests')
      .where('requesterId', isEqualTo: uid)
      .limit(50)
      .snapshots();

  /// Pedidos recebidos pelo guia.
  Stream<QuerySnapshot<Map<String, dynamic>>> requestsForMe(String uid) => _db
      .collection('guideRequests')
      .where('guideId', isEqualTo: uid)
      .limit(100)
      .snapshots();

  Future<int> contributionsOf(String uid) async {
    try {
      final snap = await _db
          .collection('occurrences')
          .where('reporterId', isEqualTo: uid)
          .count()
          .get();
      return snap.count ?? 0;
    } catch (_) {
      return 0;
    }
  }
}

/// Registros da comunidade ao redor de um ponto, carregados por região.
///
/// Em vez de baixar os mais recentes da cidade inteira, consulta só as faixas
/// de geohash que cobrem [loadRadius] em volta do foco (a pessoa ou o ponto
/// do mapa que ela está olhando). Ao andar ou arrastar o mapa para longe, as
/// consultas são refeitas.
class RegionFeed {
  RegionFeed._();

  static final RegionFeed instance = RegionFeed._();

  /// Cobre o maior raio de cobertura (5 km) com folga.
  static const loadRadius = 6000.0;

  /// Trechos são indexados pelo ponto do meio; a folga cobre a outra ponta.
  static const segmentPadding = 1500.0;

  static const _perQuery = 200;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  LatLng? _center;
  final _subs = <StreamSubscription<Object?>>[];
  final _reportParts = <int, List<CommunityReport>>{};
  final _segmentParts = <int, List<CommunitySegment>>{};

  List<CommunityReport> reports = const [];
  List<CommunitySegment> segments = const [];

  final _reports = StreamController<List<CommunityReport>>.broadcast();
  final _segments = StreamController<List<CommunitySegment>>.broadcast();

  Stream<List<CommunityReport>> get reportsStream => _reports.stream;
  Stream<List<CommunitySegment>> get segmentsStream => _segments.stream;

  LatLng? get center => _center;

  /// Faixas de consulta de uma coleção ao redor de [center].
  static Iterable<Query<Map<String, dynamic>>> regionQueries(
    FirebaseFirestore db,
    String collection,
    LatLng center,
    double radius,
  ) => Geohash.queryBounds(center, radius).map(
    (b) => db
        .collection(collection)
        .where('status', whereIn: publishedStatuses)
        .orderBy('geohash')
        .startAt([b.$1])
        .endBefore([b.$2])
        .limit(_perQuery),
  );

  /// Muda o foco. Só refaz as consultas quando o novo ponto se afasta do
  /// atual, para não recarregar a cada passo.
  void focus(LatLng point) {
    final c = _center;
    if (c != null && Geo.meters(c, point) < loadRadius * 0.4) return;
    _center = point;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    _reportParts.clear();
    _segmentParts.clear();

    var i = 0;
    for (final q in regionQueries(_db, 'occurrences', point, loadRadius)) {
      final key = i++;
      _subs.add(
        q.snapshots().listen((snap) {
          _reportParts[key] = snap.docs
              .map(CommunityReport.fromFirestore)
              .whereType<CommunityReport>()
              .toList();
          reports = _merge(_reportParts.values, (r) => r.id);
          _reports.add(reports);
        }, onError: (_) {}),
      );
    }
    i = 0;
    for (final q in regionQueries(
      _db,
      'segments',
      point,
      loadRadius + segmentPadding,
    )) {
      final key = i++;
      _subs.add(
        q.snapshots().listen((snap) {
          _segmentParts[key] = snap.docs
              .map(CommunitySegment.fromFirestore)
              .whereType<CommunitySegment>()
              .toList();
          segments = _merge(_segmentParts.values, (s) => s.id);
          _segments.add(segments);
        }, onError: (_) {}),
      );
    }
  }

  static List<T> _merge<T>(Iterable<List<T>> parts, String Function(T) id) {
    final seen = <String>{};
    return [
      for (final part in parts)
        for (final item in part)
          if (seen.add(id(item))) item,
    ];
  }

  /// Leitura única para calcular rotas entre [from] e [to].
  Future<(List<CommunityReport>, List<CommunitySegment>)> between(
    LatLng from,
    LatLng to,
  ) async {
    final mid = LatLng(
      (from.latitude + to.latitude) / 2,
      (from.longitude + to.longitude) / 2,
    );
    final radius = Geo.meters(from, to) / 2 + 600;
    try {
      final results = await Future.wait([
        for (final q in regionQueries(_db, 'occurrences', mid, radius)) q.get(),
      ]);
      final segResults = await Future.wait([
        for (final q in regionQueries(
          _db,
          'segments',
          mid,
          radius + segmentPadding,
        ))
          q.get(),
      ]);
      return (
        _merge(
          results.map(
            (s) => s.docs
                .map(CommunityReport.fromFirestore)
                .whereType<CommunityReport>()
                .toList(),
          ),
          (r) => r.id,
        ),
        _merge(
          segResults.map(
            (s) => s.docs
                .map(CommunitySegment.fromFirestore)
                .whereType<CommunitySegment>()
                .toList(),
          ),
          (s) => s.id,
        ),
      );
    } catch (_) {
      return (const <CommunityReport>[], const <CommunitySegment>[]);
    }
  }
}
