import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'indicator.dart';

/// Situações de um registro no Firestore.
///
/// `publicada`: enviada pela comunidade e já visível no mapa, aguardando
/// confirmações. `confirmada`: revisada pela moderação. `resolvida`: o
/// problema deixou de existir.
const publishedStatuses = ['publicada', 'confirmada', 'resolvida'];

/// Datas usadas para saber se um registro ainda é confiável.
class Freshness {
  const Freshness({
    this.createdAt,
    this.updatedAt,
    this.lastConfirmedAt,
    this.lastContestedAt,
    this.confirmCount = 0,
    this.contestCount = 0,
  });

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastConfirmedAt;
  final DateTime? lastContestedAt;

  /// Sem confirmação há mais tempo que isto, o registro fica "possivelmente
  /// desatualizado". Obras costumam terminar antes, por isso têm prazo menor.
  static const maxAge = Duration(days: 120);
  static const maxAgeWork = Duration(days: 45);

  /// Última atualização ou confirmação conhecida.
  DateTime? get lastActivity {
    DateTime? latest;
    for (final d in [createdAt, updatedAt, lastConfirmedAt]) {
      if (d != null && (latest == null || d.isAfter(latest))) latest = d;
    }
    return latest;
  }

  bool get contested {
    final contestedAt = lastContestedAt;
    if (contestedAt == null) return false;
    final confirmed = lastConfirmedAt;
    return confirmed == null || contestedAt.isAfter(confirmed);
  }

  bool possiblyOutdated({bool isWork = false, DateTime? now}) {
    if (contested) return true;
    final last = lastActivity;
    if (last == null) return false;
    final age = (now ?? DateTime.now()).difference(last);
    return age > (isWork ? maxAgeWork : maxAge);
  }

  static Freshness fromData(Map<String, dynamic> data) {
    DateTime? date(String key) => (data[key] as Timestamp?)?.toDate();
    return Freshness(
      createdAt: date('createdAt'),
      updatedAt: date('updatedAt'),
      lastConfirmedAt: date('lastConfirmedAt'),
      lastContestedAt: date('lastContestedAt'),
      confirmCount: (data['confirmCount'] as num?)?.toInt() ?? 0,
      contestCount: (data['contestCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Quantas pessoas disseram "Ainda existe" e "Foi resolvido".
  final int confirmCount;
  final int contestCount;
}

/// Partes comuns a pontos e trechos registrados pela comunidade.
mixin CommunityRecord {
  String get id;
  String get collection;
  String get status;
  List<ProblemType> get conditions;
  Freshness get freshness;
  bool get hasPhoto;

  bool get resolved => status == 'resolvida';

  /// Ainda não revisado pela moderação, apenas pela comunidade.
  bool get awaitingReview => status == 'publicada';

  /// Revisado e aprovado pela moderação.
  bool get validated => status == 'confirmada';

  bool get possiblyOutdated => freshness.possiblyOutdated(
    isWork: conditions.any((c) => c.name == 'Obra'),
  );

  String get conditionsLabel => conditions.map((c) => c.name).join(', ');
}

List<ProblemType> _conditions(Map<String, dynamic> data, String? fallback) {
  final names = (data['conditions'] as List<dynamic>? ?? [])
      .whereType<String>()
      .toList();
  if (names.isEmpty && fallback != null) names.add(fallback);
  return names.map(ProblemType.byName).toSet().toList();
}

/// Obstáculo pontual registrado pela comunidade (coleção `occurrences`).
class CommunityReport with CommunityRecord {
  const CommunityReport({
    required this.id,
    required this.type,
    required this.level,
    required this.point,
    required this.address,
    required this.description,
    required this.status,
    this.conditions = const [],
    this.freshness = const Freshness(),
    this.hasPhoto = false,
  });

  @override
  final String id;
  final ProblemType type;
  final IndicatorLevel level;
  final LatLng point;
  final String address;
  final String description;
  @override
  final String status;
  @override
  final List<ProblemType> conditions;
  @override
  final Freshness freshness;
  @override
  final bool hasPhoto;

  @override
  String get collection => 'occurrences';

  DateTime? get createdAt => freshness.createdAt;

  /// Ocorrências resolvidas deixam de gerar alertas.
  IndicatorLevel get effectiveLevel => resolved ? IndicatorLevel.safe : level;

  String get reason =>
      description.trim().isEmpty ? type.explanation : description.trim();

  static CommunityReport? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) return null;
    final lat = (data['latitude'] as num?)?.toDouble();
    final lng = (data['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    final type = ProblemType.byName(data['category'] as String?);
    return CommunityReport(
      id: doc.id,
      type: type,
      level:
          IndicatorLevel.fromStorage(data['severity'] as String?) ??
          type.defaultLevel,
      point: LatLng(lat, lng),
      address: data['address'] as String? ?? 'Localização não informada',
      description: data['description'] as String? ?? '',
      status: data['status'] as String? ?? 'pendente',
      conditions: _conditions(data, type.name),
      freshness: Freshness.fromData(data),
      hasPhoto: data['hasPhoto'] as bool? ?? false,
    );
  }
}

/// Trecho gravado caminhando (`segments`).
class CommunitySegment with CommunityRecord {
  const CommunitySegment({
    required this.id,
    required this.points,
    required this.level,
    required this.description,
    required this.status,
    this.address = '',
    this.conditions = const [],
    this.freshness = const Freshness(),
    this.hasPhoto = false,
  });

  @override
  final String id;
  final List<LatLng> points;
  final IndicatorLevel? level;
  final String description;
  @override
  final String status;
  final String address;
  @override
  final List<ProblemType> conditions;
  @override
  final Freshness freshness;
  @override
  final bool hasPhoto;

  @override
  String get collection => 'segments';

  /// Tipo principal, usado para ajustar o nível ao perfil da pessoa.
  ProblemType get type =>
      conditions.isEmpty ? ProblemType.byName(null) : conditions.first;

  String get reason {
    if (description.trim().isNotEmpty) return description.trim();
    if (conditions.isNotEmpty) return conditionsLabel;
    return level?.meaning ?? 'Trecho mapeado pela comunidade';
  }

  static CommunitySegment? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) return null;
    final points = (data['points'] as List<dynamic>? ?? [])
        .whereType<GeoPoint>()
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList();
    if (points.length < 2) return null;
    final status = data['status'] as String? ?? 'pendente';
    return CommunitySegment(
      id: doc.id,
      points: points,
      // Trecho resolvido sem severidade salva (dados antigos) é acessível.
      // Trecho publicado pela comunidade usa o nível que a pessoa escolheu.
      level:
          IndicatorLevel.fromStorage(data['severity'] as String?) ??
          (status == 'resolvida'
              ? IndicatorLevel.safe
              : IndicatorLevel.fromStorage(
                  data['suggestedSeverity'] as String?,
                )),
      description: data['description'] as String? ?? '',
      status: status,
      address: data['address'] as String? ?? '',
      conditions: _conditions(data, null),
      freshness: Freshness.fromData(data),
      hasPhoto: data['hasPhoto'] as bool? ?? false,
    );
  }
}
