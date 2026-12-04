import '../models/community.dart';
import '../models/indicator.dart';
import 'geo.dart';

/// Uma linha do relatório para a prefeitura.
class CityRow {
  const CityRow({
    required this.kind,
    required this.level,
    required this.problem,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.confirmations,
    required this.contests,
    required this.openDays,
    required this.outdated,
  });

  final String kind;
  final IndicatorLevel level;
  final String problem;
  final String address;
  final double latitude;
  final double longitude;
  final int confirmations;
  final int contests;
  final int? openDays;
  final bool outdated;
}

/// Problemas em aberto mais confirmados pela comunidade, para cobrar o poder
/// público com dados: vermelhos primeiro, depois os mais confirmados e os
/// mais antigos.
class CityReport {
  CityReport._();

  static List<CityRow> rows(
    List<CommunityReport> reports,
    List<CommunitySegment> segments, {
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    int? days(Freshness f) =>
        f.createdAt == null ? null : today.difference(f.createdAt!).inDays;
    final rows = <CityRow>[
      for (final r in reports)
        if (!r.resolved && r.level != IndicatorLevel.safe)
          CityRow(
            kind: 'Ponto',
            level: r.level,
            problem: r.conditions.isEmpty ? r.type.name : r.conditionsLabel,
            address: r.address,
            latitude: r.point.latitude,
            longitude: r.point.longitude,
            confirmations: r.freshness.confirmCount,
            contests: r.freshness.contestCount,
            openDays: days(r.freshness),
            outdated: r.possiblyOutdated,
          ),
      for (final s in segments)
        if (!s.resolved &&
            s.level != null &&
            s.level != IndicatorLevel.safe &&
            s.points.length >= 2)
          () {
            final cum = Geo.cumulative(s.points);
            final mid = Geo.pointAt(s.points, cum, cum.last / 2);
            return CityRow(
              kind: 'Trecho (${Geo.formatDistance(cum.last)})',
              level: s.level!,
              problem: s.conditions.isEmpty ? s.reason : s.conditionsLabel,
              address: s.address,
              latitude: mid.latitude,
              longitude: mid.longitude,
              confirmations: s.freshness.confirmCount,
              contests: s.freshness.contestCount,
              openDays: days(s.freshness),
              outdated: s.possiblyOutdated,
            );
          }(),
    ];
    rows.sort((a, b) {
      final byLevel = b.level.index.compareTo(a.level.index);
      if (byLevel != 0) return byLevel;
      final byVotes = b.confirmations.compareTo(a.confirmations);
      if (byVotes != 0) return byVotes;
      return (b.openDays ?? 0).compareTo(a.openDays ?? 0);
    });
    return rows;
  }

  /// CSV com `;` (abre direto no Excel em português).
  static String csv(List<CityRow> rows) {
    String cell(Object? v) {
      final s = '${v ?? ''}';
      return s.contains(RegExp(r'[;"\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    }

    return [
      'Nível;Tipo;Problema;Endereço;Latitude;Longitude;Confirmações;'
          'Contestações;Dias em aberto;Possivelmente desatualizado;Mapa',
      for (final r in rows)
        [
          r.level.label,
          r.kind,
          r.problem,
          r.address,
          r.latitude.toStringAsFixed(6),
          r.longitude.toStringAsFixed(6),
          r.confirmations,
          r.contests,
          r.openDays,
          r.outdated ? 'sim' : 'não',
          'https://www.openstreetmap.org/?mlat=${r.latitude.toStringAsFixed(6)}'
              '&mlon=${r.longitude.toStringAsFixed(6)}#map=19/'
              '${r.latitude.toStringAsFixed(6)}/${r.longitude.toStringAsFixed(6)}',
        ].map(cell).join(';'),
    ].join('\n');
  }
}
