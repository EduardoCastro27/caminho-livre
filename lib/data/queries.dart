import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/community.dart';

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
  late final Stream<QuerySnapshot<Map<String, dynamic>>> activeGuides = _db
      .collection('guides')
      .where('active', isEqualTo: true)
      .limit(50)
      .snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> requestsByMe(String uid) => _db
      .collection('guideRequests')
      .where('requesterId', isEqualTo: uid)
      .limit(20)
      .snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> requestsForMe(String uid) => _db
      .collection('guideRequests')
      .where('guideId', isEqualTo: uid)
      .limit(20)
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
