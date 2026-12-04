import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../data/queries.dart';
import '../models/community.dart';
import '../services/geo.dart';
import '../services/location_service.dart';
import '../services/nearby_service.dart';
import '../services/outbox.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import 'login_screen.dart';
import 'point_mark_screen.dart';
import 'route_recording_screen.dart';

/// Mapa colaborativo: gravar trechos, marcar pontos e validar registros.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  Future<void> _open(BuildContext context, Widget screen) async {
    final state = AppState.instance;
    if (!state.isRegistered) {
      state.announce('Entre na sua conta para registrar trechos e pontos.');
      return;
    }
    if (!await ensureRecordingPrivacy(context)) return;
    if (!context.mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppState.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar'),
        actions: const [ContrastButton()],
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) => PageBody(
          children: [
            Text(
              'Encontrou um lugar difícil de passar? Registre em segundos. '
              'Os detalhes você preenche depois, com calma.',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            if (!state.isRegistered) ...[
              Card(
                color: scheme.secondaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text(
                    'Entre na sua conta para enviar registros.',
                  ),
                  trailing: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const LoginScreen(),
                      ),
                    ),
                    child: const Text('Entrar'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            _ActionCard(
              icon: Icons.route_rounded,
              title: 'Gravar trecho',
              subtitle:
                  'Caminhe pelo percurso difícil enquanto o app grava. '
                  'Também por voz: "iniciar gravação".',
              strong: true,
              onTap: () => _open(context, const RouteRecordingScreen()),
            ),
            const SizedBox(height: 12),
            _ActionCard(
              icon: Icons.add_location_alt_rounded,
              title: 'Marcar um ponto',
              subtitle:
                  'Para um obstáculo isolado: degrau, buraco, poste no meio '
                  'da calçada.',
              onTap: () => _open(context, const PointMarkScreen()),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => ensureRecordingPrivacy(context, force: true),
              icon: const Icon(Icons.lock_outline_rounded),
              label: const Text('Como usamos sua localização'),
            ),
            if (state.firebaseReady) const _PendingCard(),
            const SizedBox(height: 20),
            if (state.firebaseReady) const _NearbyToValidate(),
          ],
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.strong = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final g = context.gradients;
    final fg = strong ? g.onStrong : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        color: strong ? null : theme.colorScheme.surfaceContainerLowest,
        elevation: strong ? 3 : 1,
        child: Ink(
          decoration: BoxDecoration(
            gradient: strong ? g.strong : g.soft,
            borderRadius: BorderRadius.circular(24),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Icon(icon, size: 44, color: fg),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(subtitle, style: TextStyle(color: fg)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: fg, size: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Registros próximos (pontos e trechos) para confirmar ou contestar.
class _NearbyToValidate extends StatefulWidget {
  const _NearbyToValidate();

  @override
  State<_NearbyToValidate> createState() => _NearbyToValidateState();
}

class _NearbyToValidateState extends State<_NearbyToValidate> {
  LatLng? _me;

  @override
  void initState() {
    super.initState();
    LocationService.current().then((r) {
      if (!mounted) return;
      final me = r.latLng;
      if (me != null) RegionFeed.instance.focus(me);
      setState(() => _me = me);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final radius = state.alertRadius;
    return StreamBuilder<List<CommunityReport>>(
      stream: RegionFeed.instance.reportsStream,
      initialData: RegionFeed.instance.reports,
      builder: (context, reportSnap) => StreamBuilder<List<CommunitySegment>>(
        stream: RegionFeed.instance.segmentsStream,
        initialData: RegionFeed.instance.segments,
        builder: (context, segmentSnap) {
          final me = _me;
          // Só o que está dentro do raio e que a pessoa ainda não respondeu,
          // poucos por vez, do mais próximo para o mais distante.
          final shown = me == null
              ? const <NearbyItem>[]
              : NearbyService.around(
                      me: me,
                      radius: radius,
                      reports: reportSnap.data ?? const [],
                      segments: segmentSnap.data ?? const [],
                    )
                    .where(
                      (i) =>
                          !i.record.resolved &&
                          !state.answeredValidations.contains(i.key),
                    )
                    .take(5)
                    .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(
                'Passou por aqui? Confirme',
                subtitle:
                    'Registros no seu raio de '
                    '${NearbyService.radiusLabel(radius)} que você ainda não '
                    'respondeu. Os sem confirmação recente aparecem como '
                    '"possivelmente desatualizados".',
              ),
              if (me == null)
                const Text(
                  'Ative a localização para ver os registros perto de você.',
                )
              else if (shown.isEmpty)
                const Text('Nada para confirmar no seu raio agora. Obrigado!'),
              for (final item in shown)
                _ValidateCard(item: item, distance: item.distance),
            ],
          );
        },
      ),
    );
  }
}

class _ValidateCard extends StatelessWidget {
  const _ValidateCard({required this.item, this.distance});

  final NearbyItem item;
  final double? distance;

  @override
  Widget build(BuildContext context) {
    final r = item.record;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IndicatorBadge(level: item.level, label: item.kind),
                  if (distance != null)
                    Text(
                      Geo.formatDistance(distance!),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (r.conditions.isNotEmpty && r.conditionsLabel != item.title)
                Text(r.conditionsLabel),
              if (item.address.isNotEmpty) Text(item.address),
              const SizedBox(height: 6),
              FreshnessInfo(record: r),
              RecordPhotoButton(record: r),
              const SizedBox(height: 6),
              ValidationButtons(record: r),
            ],
          ),
        ),
      ),
    );
  }
}

/// Registros guardados no aparelho esperando conexão.
class _PendingCard extends StatefulWidget {
  const _PendingCard();

  @override
  State<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends State<_PendingCard> {
  var _trying = false;

  Future<void> _retry() async {
    setState(() => _trying = true);
    final outbox = Outbox.instance;
    final sent = await outbox.flush();
    if (!mounted) return;
    setState(() => _trying = false);
    AppState.instance.announce(
      outbox.isEmpty
          ? 'Tudo enviado. Obrigado!'
          : sent > 0
          ? '$sent enviado(s). Os outros seguem esperando conexão.'
          : 'Ainda sem conexão. Tentamos de novo sozinhos a cada minuto.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Outbox.instance,
      builder: (context, _) {
        final n = Outbox.instance.items.length;
        if (n == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            color: scheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.cloud_upload_rounded,
                        color: scheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          n == 1
                              ? '1 registro esperando conexão'
                              : '$n registros esperando conexão',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Estão guardados no aparelho e são enviados sozinhos '
                    'quando o sinal voltar.',
                    style: TextStyle(color: scheme.onTertiaryContainer),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _trying ? null : _retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(_trying ? 'Enviando...' : 'Enviar agora'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
