import 'package:latlong2/latlong.dart';

import '../models/community.dart';
import '../models/indicator.dart';
import 'duplicate_service.dart';
import 'geo.dart';

/// Um problema na fila de validação: o registro principal e os envios
/// parecidos (mesmo lugar) feitos por outras pessoas.
class ValidationGroup {
  ValidationGroup(this.primary, this.similar);

  final CommunityRecord primary;
  final List<CommunityRecord> similar;

  List<CommunityRecord> get all => [primary, ...similar];

  /// Quantas vezes o problema foi enviado.
  int get submissions => 1 + similar.length;

  /// Confirmações somadas de todos os envios.
  int get confirmations =>
      all.fold(0, (sum, r) => sum + r.freshness.confirmCount);

  /// Apoio da comunidade: cada envio e cada confirmação contam um.
  int get support => submissions + confirmations;

  IndicatorLevel get level {
    var worst = IndicatorLevel.safe;
    for (final r in all) {
      final l = ValidationQueue.levelOf(r);
      if (l.index > worst.index) worst = l;
    }
    return worst;
  }

  DateTime? get oldest {
    DateTime? first;
    for (final r in all) {
      final d = r.freshness.createdAt;
      if (d != null && (first == null || d.isBefore(first))) first = d;
    }
    return first;
  }

  /// Pontos para desenhar no mini mapa.
  List<LatLng> get points => [
    for (final r in all)
      ...switch (r) {
        CommunityReport p => [p.point],
        CommunitySegment s => s.points,
        _ => const <LatLng>[],
      },
  ];

  /// Confirmações que o principal deve somar ao unir os parecidos: as deles
  /// e um voto por envio.
  int get mergedConfirmations =>
      similar.fold(0, (sum, r) => sum + r.freshness.confirmCount + 1);
}

/// Monta a fila de validação do portal: junta envios do mesmo lugar e põe
/// primeiro o que tem mais apoio da comunidade.
class ValidationQueue {
  ValidationQueue._();

  /// Envios com apoio a partir deste valor ganham destaque.
  static const strongSupport = 3;

  static IndicatorLevel levelOf(CommunityRecord r) => switch (r) {
    CommunityReport p => p.level,
    CommunitySegment s => s.level ?? IndicatorLevel.caution,
    _ => IndicatorLevel.caution,
  };

  static List<ValidationGroup> build(
    List<CommunityReport> reports,
    List<CommunitySegment> segments,
  ) {
    bool pending(CommunityRecord r) =>
        r.status == 'publicada' || r.status == 'pendente';
    final groups = <ValidationGroup>[
      ..._cluster<CommunityReport>(
        reports.where(pending).toList(),
        (a, b) => Geo.meters(a.point, b.point) <= Duplicates.pointRadius,
      ),
      ..._cluster<CommunitySegment>(
        segments.where(pending).toList(),
        (a, b) =>
            Duplicates.overlap(a.points, b.points) >= Duplicates.lineOverlap ||
            Duplicates.overlap(b.points, a.points) >= Duplicates.lineOverlap,
      ),
    ];
    groups.sort((a, b) {
      final bySupport = b.support.compareTo(a.support);
      if (bySupport != 0) return bySupport;
      final byLevel = b.level.index.compareTo(a.level.index);
      if (byLevel != 0) return byLevel;
      final ao = a.oldest, bo = b.oldest;
      if (ao == null || bo == null) return 0;
      return ao.compareTo(bo);
    });
    return groups;
  }

  /// Agrupa por proximidade (componentes ligados). O principal é o mais
  /// confirmado; no empate, o mais antigo.
  static List<ValidationGroup> _cluster<T extends CommunityRecord>(
    List<T> items,
    bool Function(T a, T b) same,
  ) {
    final seen = <int>{};
    final out = <ValidationGroup>[];
    for (var i = 0; i < items.length; i++) {
      if (seen.contains(i)) continue;
      final members = <T>[];
      final stack = [i];
      seen.add(i);
      while (stack.isNotEmpty) {
        final k = stack.removeLast();
        members.add(items[k]);
        for (var j = 0; j < items.length; j++) {
          if (!seen.contains(j) && same(items[k], items[j])) {
            seen.add(j);
            stack.add(j);
          }
        }
      }
      members.sort((a, b) {
        final byVotes = b.freshness.confirmCount.compareTo(
          a.freshness.confirmCount,
        );
        if (byVotes != 0) return byVotes;
        final ad = a.freshness.createdAt, bd = b.freshness.createdAt;
        if (ad == null || bd == null) return 0;
        return ad.compareTo(bd);
      });
      out.add(ValidationGroup(members.first, members.skip(1).toList()));
    }
    return out;
  }
}
