import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/community.dart';
import '../models/indicator.dart';
import '../services/geo.dart';
import '../services/validation_queue.dart';
import '../widgets/common.dart';
import '../widgets/map_layers.dart';

/// Fila de validação do portal: envios parecidos aparecem juntos, e quem
/// tem mais apoio da comunidade vem primeiro. Validar publica o registro
/// como "Validado pela equipe" e une os envios repetidos a ele.
class ValidationSection extends StatelessWidget {
  const ValidationSection({super.key});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('occurrences').snapshots(),
      builder: (context, occ) =>
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('segments').snapshots(),
            builder: (context, seg) {
              if (occ.hasError || seg.hasError) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Não foi possível carregar os registros.'),
                  ),
                );
              }
              if (!occ.hasData || !seg.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final reports = occ.data!.docs
                  .map(CommunityReport.fromFirestore)
                  .whereType<CommunityReport>()
                  .toList();
              final segments = seg.data!.docs
                  .map(CommunitySegment.fromFirestore)
                  .whereType<CommunitySegment>()
                  .toList();
              final all = <CommunityRecord>[...reports, ...segments];
              int count(String status) =>
                  all.where((r) => r.status == status).length;
              final groups = ValidationQueue.build(reports, segments);
              final strong = groups
                  .where((g) => g.support >= ValidationQueue.strongSupport)
                  .length;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, c) => GridView.count(
                      crossAxisCount: c.maxWidth > 720 ? 4 : 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: c.maxWidth > 720 ? 2.4 : 1.7,
                      children: [
                        _Metric(
                          'Aguardando',
                          '${groups.length}',
                          Icons.pending_actions_rounded,
                        ),
                        _Metric(
                          'Com muito apoio',
                          '$strong',
                          Icons.local_fire_department_rounded,
                        ),
                        _Metric(
                          'Validados',
                          '${count('confirmada')}',
                          Icons.verified_user_outlined,
                        ),
                        _Metric(
                          'Resolvidos',
                          '${count('resolvida')}',
                          Icons.check_circle_outline,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Fila de validação',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const Text(
                    'Envios do mesmo lugar aparecem juntos. Os com mais envios e '
                    'confirmações vêm primeiro.',
                  ),
                  const SizedBox(height: 12),
                  if (groups.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Nada aguardando validação.'),
                      ),
                    )
                  else
                    for (final g in groups)
                      _GroupCard(key: ValueKey(g.primary.id), group: g),
                ],
              );
            },
          ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.icon);

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({super.key, required this.group});

  final ValidationGroup group;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  late IndicatorLevel _level = widget.group.level == IndicatorLevel.safe
      ? IndicatorLevel.caution
      : widget.group.level;
  var _busy = false;

  ValidationGroup get g => widget.group;

  DocumentReference<Map<String, dynamic>> _ref(CommunityRecord r) =>
      FirebaseFirestore.instance.collection(r.collection).doc(r.id);

  Future<void> _apply(String done, void Function(WriteBatch) fill) async {
    setState(() => _busy = true);
    try {
      final batch = FirebaseFirestore.instance.batch();
      fill(batch);
      await batch.commit();
      if (mounted) _snack(done);
    } catch (_) {
      if (mounted) {
        _snack(
          'Não foi possível salvar. Confira a permissão de administrador.',
        );
        setState(() => _busy = false);
      }
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Publica como validado e une os envios repetidos ao principal.
  Future<void> _validate() => _apply(
    g.similar.isEmpty
        ? 'Validado e publicado no mapa.'
        : 'Validado. ${g.similar.length} envio(s) repetido(s) unidos a ele.',
    (batch) {
      batch.update(_ref(g.primary), {
        'status': 'confirmada',
        'severity': _level.storageValue,
        'updatedAt': FieldValue.serverTimestamp(),
        if (g.similar.isNotEmpty)
          'confirmCount': FieldValue.increment(g.mergedConfirmations),
      });
      for (final r in g.similar) {
        batch.update(_ref(r), {
          'status': 'duplicada',
          'mergedInto': g.primary.id,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    },
  );

  Future<void> _resolve() => _apply('Marcado como resolvido.', (batch) {
    for (final r in g.all) {
      batch.update(_ref(r), {
        'status': 'resolvida',
        // Trecho resolvido fica com a cor de "regular" no mapa.
        if (r is CommunitySegment) 'severity': 'acessivel',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  });

  Future<void> _reject() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rejeitar este registro?'),
        content: Text(
          g.submissions == 1
              ? 'Ele sai do mapa de todos.'
              : 'Os ${g.submissions} envios saem do mapa de todos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rejeitar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _apply('Rejeitado.', (batch) {
      for (final r in g.all) {
        batch.update(_ref(r), {
          'status': 'rejeitada',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = g.primary;
    final isLine = p is CommunitySegment;
    final title = p.conditions.isNotEmpty
        ? p.conditionsLabel
        : p is CommunityReport
        ? p.type.name
        : 'Trecho';
    final address = switch (p) {
      CommunityReport r => r.address,
      CommunitySegment s => s.address,
      _ => '',
    };
    final description = switch (p) {
      CommunityReport r => r.description,
      CommunitySegment s => s.description,
      _ => '',
    };
    final days = g.oldest == null
        ? null
        : DateTime.now().difference(g.oldest!).inDays;
    final strong = g.support >= ValidationQueue.strongSupport;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: strong
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.primary, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth > 760;
            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IndicatorBadge(
                      level: g.level,
                      label: isLine ? 'Trecho' : 'Ponto',
                    ),
                    if (strong)
                      Chip(
                        avatar: const Icon(
                          Icons.local_fire_department_rounded,
                          size: 18,
                        ),
                        label: const Text('Muito apoio'),
                        backgroundColor: scheme.primaryContainer,
                        labelStyle: TextStyle(color: scheme.onPrimaryContainer),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (address.isNotEmpty) Text(address),
                if (description.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('"${description.trim()}"'),
                  ),
                const SizedBox(height: 8),
                Text(
                  [
                    g.submissions == 1
                        ? '1 envio'
                        : '${g.submissions} envios de pessoas diferentes',
                    '${g.confirmations} confirmação(ões)',
                    if (days != null) 'há $days dia(s)',
                    if (g.all.any((r) => r.hasPhoto)) 'com foto',
                  ].join(' • '),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                const Text('Nível no mapa'),
                const SizedBox(height: 6),
                SegmentedButton<IndicatorLevel>(
                  segments: const [
                    ButtonSegment(
                      value: IndicatorLevel.caution,
                      label: Text('Atenção'),
                      icon: Icon(Icons.warning_rounded),
                    ),
                    ButtonSegment(
                      value: IndicatorLevel.blocked,
                      label: Text('Bloqueado'),
                      icon: Icon(Icons.block_rounded),
                    ),
                  ],
                  selected: {_level},
                  onSelectionChanged: _busy
                      ? null
                      : (s) => setState(() => _level = s.first),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _validate,
                      icon: const Icon(Icons.verified_user_rounded),
                      label: Text(
                        g.similar.isEmpty
                            ? 'Validar e publicar'
                            : 'Validar e unir ${g.submissions} envios',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _resolve,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Já foi resolvido'),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _reject,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Rejeitar'),
                    ),
                  ],
                ),
              ],
            );
            final map = _MiniMap(group: g, level: _level);
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: info),
                      const SizedBox(width: 16),
                      SizedBox(width: 320, height: 240, child: map),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: 200, child: map),
                      const SizedBox(height: 12),
                      info,
                    ],
                  );
          },
        ),
      ),
    );
  }
}

/// Mapa pequeno com todos os envios do grupo.
class _MiniMap extends StatelessWidget {
  const _MiniMap({required this.group, required this.level});

  final ValidationGroup group;
  final IndicatorLevel level;

  @override
  Widget build(BuildContext context) {
    final pts = group.points;
    final center = pts.isEmpty
        ? const LatLng(0, 0)
        : LatLng(
            pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length,
            pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length,
          );
    final spread = pts.length < 2
        ? 0.0
        : pts.map((p) => Geo.meters(center, p)).reduce((a, b) => a > b ? a : b);
    final bounds = spread > 15 ? boundsOf(pts) : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: FlutterMap(
        options: MapOptions(
          initialCenter: center,
          initialZoom: 18,
          initialCameraFit: bounds == null
              ? null
              : CameraFit.bounds(
                  bounds: bounds,
                  padding: const EdgeInsets.all(28),
                  maxZoom: 19,
                ),
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
          ),
        ),
        children: [
          osmTiles(),
          PolylineLayer(
            polylines: [
              for (final r in group.all)
                if (r is CommunitySegment)
                  Polyline(
                    points: r.points,
                    strokeWidth: 6,
                    color: level.color(context),
                    pattern: patternFor(level),
                  ),
            ],
          ),
          MarkerLayer(
            markers: [
              for (final r in group.all)
                if (r is CommunityReport)
                  Marker(
                    point: r.point,
                    width: 40,
                    height: 40,
                    child: WarningPin(level: level, size: 34),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
