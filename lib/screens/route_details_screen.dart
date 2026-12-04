import 'package:flutter/material.dart';

import '../services/geo.dart';
import '../services/route_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'active_navigation_screen.dart';
import 'home_shell.dart';

/// Linha do tempo dos trechos de uma rota, com aviso antecipado e a escolha
/// entre a rota original e a adequada ao perfil.
class RouteDetailsScreen extends StatefulWidget {
  const RouteDetailsScreen({
    super.key,
    required this.routes,
    required this.initialIndex,
    required this.destinationName,
  });

  final List<AccessibleRoute> routes;
  final int initialIndex;
  final String destinationName;

  @override
  State<RouteDetailsScreen> createState() => _RouteDetailsScreenState();
}

class _RouteDetailsScreenState extends State<RouteDetailsScreen> {
  late int _index = widget.initialIndex;

  AccessibleRoute get _route => widget.routes[_index];

  int get _recommendedIndex =>
      widget.routes.indexWhere((r) => r.isRecommended).clamp(0, 999);

  void _select(int i, String message) {
    setState(() => _index = i);
    AppState.instance.announce(message);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = _route;
    final firstHazard = route.hazards.isEmpty ? null : route.hazards.first;
    final profile = AppState.instance.profile;
    final betterExists = !route.isRecommended;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalhes da rota'),
        actions: const [ContrastButton()],
      ),
      body: PageBody(
        children: [
          // Aviso antecipado
          Semantics(
            liveRegion: true,
            child: LevelCard(
              level: route.overall,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(route.overall.icon, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          firstHazard == null
                              ? 'Caminho sem alertas'
                              : 'Aviso antecipado',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w900,
                            color: route.overall.onContainer(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    firstHazard == null
                        ? 'Nenhum obstáculo registrado pela comunidade neste '
                              'trajeto até agora. Os alertas continuam ativos '
                              'durante a navegação.'
                        : 'Em ${Geo.formatDistance(firstHazard.start)}: '
                              '${firstHazard.reason}. '
                              '${betterExists ? 'Existe uma rota mais adequada ao seu perfil.' : 'Deseja continuar ou pedir apoio de um guia?'}',
                    style: theme.textTheme.titleMedium,
                  ),
                  if (firstHazard?.personalNote != null) ...[
                    const SizedBox(height: 6),
                    Text(firstHazard!.personalNote!),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute<void>(
                            builder: (_) => ActiveNavigationScreen(
                              route: route,
                              destinationName: widget.destinationName,
                              alternatives: widget.routes,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.navigation_rounded),
                        label: const Text('Continuar com esta rota'),
                      ),
                      if (betterExists)
                        OutlinedButton.icon(
                          onPressed: () => _select(
                            _recommendedIndex,
                            'Rota adequada ao seu perfil selecionada: '
                            '${widget.routes[_recommendedIndex].metrics}.',
                          ),
                          icon: const Icon(Icons.alt_route_rounded),
                          label: const Text('Usar rota adequada'),
                        ),
                      if (firstHazard != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).popUntil((r) => r.isFirst);
                            homeTab.value = 1;
                          },
                          icon: const Icon(Icons.diversity_3_rounded),
                          label: const Text('Pedir um guia'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (widget.routes.length > 1) ...[
            const SectionTitle('Opções de rota'),
            for (final (i, r) in widget.routes.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  color: i == _index
                      ? theme.colorScheme.secondaryContainer
                      : null,
                  child: ListTile(
                    minTileHeight: 64,
                    selected: i == _index,
                    leading: Icon(
                      r.overall.icon,
                      color: r.overall.color(context),
                    ),
                    title: Text(
                      [
                        if (r.isRecommended) 'Adequada ao seu perfil',
                        if (r.isFastest) 'Mais curta',
                        if (r.isDetour) 'Desvia do trecho bloqueado',
                        if (!r.isRecommended && !r.isFastest && !r.isDetour)
                          'Alternativa',
                      ].join(' • '),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${r.metrics} • ${r.blockedCount} bloqueio(s), '
                      '${r.cautionCount} atenção',
                    ),
                    trailing: i == _index
                        ? const Icon(Icons.check_circle_rounded)
                        : null,
                    onTap: () => _select(i, 'Rota selecionada: ${r.metrics}.'),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],

          if (profile.hasAssistiveProfile)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                'Classificação ajustada ao seu perfil: ${profile.summary} '
                '(grau ${profile.difficulty.label.toLowerCase()}).',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),

          Row(
            children: [
              const Expanded(child: SectionTitle('Trechos do caminho')),
              Text(route.metrics, style: theme.textTheme.titleMedium),
            ],
          ),
          for (final (i, piece) in route.pieces.indexed)
            _TimelineItem(
              piece: piece,
              isLast: i == route.pieces.length - 1,
              destination: widget.destinationName,
            ),
          const SizedBox(height: 12),
          Text(
            'Os níveis vêm de registros da comunidade revisados pela '
            'moderação. Trechos sem registros aparecem como regulares — '
            'ajude a mapeá-los na aba Registrar.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.piece,
    required this.isLast,
    required this.destination,
  });

  final RoutePiece piece;
  final bool isLast;
  final String destination;

  @override
  Widget build(BuildContext context) {
    final notes = piece.hazards
        .map((h) => h.personalNote)
        .whereType<String>()
        .toSet();
    final upgraded = piece.hazards.any((h) => h.level != h.baseLevel);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        container: true,
        label:
            'Trecho ${piece.level.label}, ${Geo.formatDistance(piece.length)}, '
            '${piece.title}. ${piece.description}',
        excludeSemantics: true,
        child: LevelCard(
          level: piece.level,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IndicatorBadge(level: piece.level, solid: true),
                  const Spacer(),
                  Text(
                    Geo.formatDistance(piece.length),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isLast ? 'Chegada: $destination' : piece.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: piece.level.onContainer(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(piece.description),
              if (upgraded)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Nível elevado para o seu perfil de mobilidade.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              for (final note in notes)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(note),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
