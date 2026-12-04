import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Os três níveis de acessibilidade de um trecho.
///
/// No Firestore os valores são gravados em português, como já fazia o painel
/// administrativo: `acessivel`, `atencao` e `bloqueado`.
enum IndicatorLevel {
  safe('acessivel', 'Regular', 'Verde', Icons.check_circle_rounded),
  caution('atencao', 'Atenção', 'Laranja', Icons.warning_rounded),
  blocked('bloqueado', 'Bloqueado', 'Vermelho', Icons.block_rounded);

  const IndicatorLevel(
    this.storageValue,
    this.label,
    this.colorName,
    this.icon,
  );

  final String storageValue;
  final String label;
  final String colorName;
  final IconData icon;

  /// Explicação usada na legenda e na página de abertura.
  String get meaning => switch (this) {
    IndicatorLevel.safe =>
      'Caminho regular, dentro dos padrões mínimos de acessibilidade.',
    IndicatorLevel.caution => 'Trecho que requer atenção redobrada.',
    IndicatorLevel.blocked => 'Trajeto basicamente inacessível.',
  };

  int get weight => index;

  static IndicatorLevel? fromStorage(String? value) {
    for (final level in IndicatorLevel.values) {
      if (level.storageValue == value) return level;
    }
    return null;
  }

  IndicatorLevel max(IndicatorLevel other) =>
      other.weight > weight ? other : this;

  Color color(BuildContext context) {
    final c = context.indicators;
    return switch (this) {
      IndicatorLevel.safe => c.safe,
      IndicatorLevel.caution => c.caution,
      IndicatorLevel.blocked => c.blocked,
    };
  }

  Color onColor(BuildContext context) {
    final c = context.indicators;
    return switch (this) {
      IndicatorLevel.safe => c.onSafe,
      IndicatorLevel.caution => c.onCaution,
      IndicatorLevel.blocked => c.onBlocked,
    };
  }

  Color container(BuildContext context) {
    final c = context.indicators;
    return switch (this) {
      IndicatorLevel.safe => c.safeContainer,
      IndicatorLevel.caution => c.cautionContainer,
      IndicatorLevel.blocked => c.blockedContainer,
    };
  }

  Color onContainer(BuildContext context) {
    final c = context.indicators;
    return switch (this) {
      IndicatorLevel.safe => c.onSafeContainer,
      IndicatorLevel.caution => c.onCautionContainer,
      IndicatorLevel.blocked => c.onBlockedContainer,
    };
  }
}

/// Tipos de problema que a comunidade pode registrar, com o nível sugerido e
/// a legenda explicativa exibida nos alertas.
class ProblemType {
  const ProblemType(this.name, this.icon, this.defaultLevel, this.explanation);

  final String name;
  final IconData icon;
  final IndicatorLevel defaultLevel;
  final String explanation;

  /// Condições sugeridas no registro de trechos e pontos, em ordem de uso.
  static const all = <ProblemType>[
    ProblemType(
      'Degrau sem rampa',
      Icons.stairs_rounded,
      IndicatorLevel.blocked,
      'Degrau ou desnível sem rampa',
    ),
    ProblemType(
      'Calçada estreita',
      Icons.compress_rounded,
      IndicatorLevel.caution,
      'Calçada estreita, menos de 90 cm',
    ),
    ProblemType(
      'Piso irregular',
      Icons.waves_rounded,
      IndicatorLevel.caution,
      'Piso quebrado, solto ou irregular',
    ),
    ProblemType(
      'Obra',
      Icons.construction_rounded,
      IndicatorLevel.blocked,
      'Obra ocupando a calçada',
    ),
    ProblemType(
      'Rampa muito inclinada',
      Icons.trending_up_rounded,
      IndicatorLevel.caution,
      'Rampa íngreme, difícil de subir ou descer',
    ),
    ProblemType(
      'Sem piso tátil',
      Icons.texture_rounded,
      IndicatorLevel.caution,
      'Ausência de piso tátil direcional',
    ),
    ProblemType(
      'Buraco',
      Icons.report_rounded,
      IndicatorLevel.caution,
      'Buraco na calçada',
    ),
    ProblemType(
      'Sem rampa',
      Icons.accessible_forward_rounded,
      IndicatorLevel.blocked,
      'Travessia sem rampa de acesso',
    ),
    ProblemType(
      'Obstáculo na calçada',
      Icons.do_not_step_rounded,
      IndicatorLevel.caution,
      'Poste, lixeira ou objeto bloqueando a passagem',
    ),
    ProblemType(
      'Semáforo sem som',
      Icons.traffic_rounded,
      IndicatorLevel.caution,
      'Semáforo sem sinal sonoro',
    ),
    ProblemType(
      'Outro',
      Icons.more_horiz_rounded,
      IndicatorLevel.caution,
      'Outro problema relatado',
    ),
  ];

  static ProblemType? _exact(String name) {
    for (final type in all) {
      if (type.name == name) return type;
    }
    return null;
  }

  static ProblemType byName(String? name) {
    if (name == null) return all.last;
    final exact = _exact(name);
    if (exact != null) return exact;
    // Compatibilidade com as categorias usadas nas versões anteriores.
    final lower = name.toLowerCase();
    final legacy = lower.contains('degrau') || lower.contains('desnível')
        ? 'Degrau sem rampa'
        : lower.contains('inclinad')
        ? 'Rampa muito inclinada'
        : lower.contains('rampa')
        ? 'Sem rampa'
        : lower.contains('buraco')
        ? 'Buraco'
        : lower.contains('piso')
        ? 'Piso irregular'
        : lower.contains('calçada')
        ? 'Piso irregular'
        : lower.contains('obra')
        ? 'Obra'
        : lower.contains('obstáculo')
        ? 'Obstáculo na calçada'
        : 'Outro';
    return _exact(legacy)!;
  }

  /// Nível sugerido para um conjunto de condições: o mais grave entre elas.
  static IndicatorLevel suggestedLevel(Iterable<ProblemType> types) =>
      types.any((t) => t.defaultLevel == IndicatorLevel.blocked)
      ? IndicatorLevel.blocked
      : IndicatorLevel.caution;
}
