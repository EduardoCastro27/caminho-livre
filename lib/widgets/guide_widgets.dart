import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/user_profile.dart';
import '../screens/login_screen.dart';
import '../services/guide_service.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Pedido de conta antes de usar a rede de guias.
class LoginRequired extends StatelessWidget {
  const LoginRequired({super.key});

  @override
  Widget build(BuildContext context) {
    return PageBody(
      children: [
        const SizedBox(height: 24),
        Icon(
          Icons.diversity_3_rounded,
          size: 72,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Entre para usar a rede de apoio',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Para sua segurança, pedidos de acompanhamento e o perfil de guia '
          'exigem uma conta.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
          child: const Text('Entrar ou criar conta'),
        ),
      ],
    );
  }
}

/// Botão da barra superior para trocar de modo, só para quem usa os dois.
class RoleSwitchButton extends StatelessWidget {
  const RoleSwitchButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (!state.canSwitchRole) return const SizedBox.shrink();
        final next = state.isGuideMode ? AppRole.assisted : AppRole.guide;
        return IconButton(
          tooltip: 'Trocar para ${next.label}',
          icon: Icon(
            state.isGuideMode
                ? Icons.directions_walk_rounded
                : Icons.volunteer_activism_rounded,
          ),
          onPressed: state.switchRole,
        );
      },
    );
  }
}

/// Estrelas de 1 a 5, com descrição para leitor de tela.
class RatingStars extends StatelessWidget {
  const RatingStars(this.value, {super.key, this.size = 20});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Colors.amber.shade700;
    return Semantics(
      label: '${formatRating(value)} de 5 estrelas',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              value >= i
                  ? Icons.star_rounded
                  : value >= i - .5
                  ? Icons.star_half_rounded
                  : Icons.star_outline_rounded,
              size: size,
              color: color,
            ),
        ],
      ),
    );
  }
}

/// Selo "Verificado pela equipe".
/// Guia verificado, com a foto conferida e muitas avaliações boas.
class TrustedBadge extends StatelessWidget {
  const TrustedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            size: 16,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            'Guia confiável',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onTertiaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.verified_rounded,
            size: 16,
            color: scheme.onPrimaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            'Verificado pela equipe',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

String _monthYear(DateTime d) {
  const months = [
    'jan.',
    'fev.',
    'mar.',
    'abr.',
    'mai.',
    'jun.',
    'jul.',
    'ago.',
    'set.',
    'out.',
    'nov.',
    'dez.',
  ];
  return '${months[d.month - 1]} de ${d.year}';
}

/// Cartão de um guia: dados básicos, selo, avaliações, distância e ações.
class GuideProfileCard extends StatelessWidget {
  const GuideProfileCard({
    super.key,
    required this.guide,
    this.isMe = false,
    this.preferred = false,
    this.distance,
    this.onRemovePreferred,
    this.onRequest,
  });

  final GuideInfo guide;
  final bool isMe;

  /// Guia de preferência de quem está vendo (vínculo confirmado).
  final bool preferred;

  /// Metros até o ponto de atendimento do guia, se conhecidos.
  final double? distance;
  final VoidCallback? onRemovePreferred;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avg = guide.average;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GradientAvatar(
                  radius: 28,
                  child: Text(
                    guide.initials,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMe ? '${guide.name} (você)' : guide.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (preferred || guide.verified) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (preferred) const PreferredBadge(),
                            if (guide.verified) const VerifiedBadge(),
                            if (guide.trusted) const TrustedBadge(),
                          ],
                        ),
                      ],
                      const SizedBox(height: 4),
                      if (guide.hideRatings && !isMe)
                        const Text('Avaliações não exibidas pelo guia')
                      else
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            // O texto ao lado já diz a nota.
                            if (avg != null)
                              ExcludeSemantics(
                                child: RatingStars(avg, size: 18),
                              ),
                            Text(guide.ratingLabel),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (distance != null)
              Text(
                'Distância: ${distanceAndEta(distance!)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            if (!guide.hideRegion || isMe)
              Text(
                'Região: ${guide.region.isEmpty ? 'não informada' : guide.region}',
              ),
            Text(
              'Horários: ${guide.availability.isEmpty ? 'a combinar' : guide.availability}',
            ),
            if (guide.since != null)
              Text('Guia desde ${_monthYear(guide.since!)}'),
            if (guide.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(guide.notes),
            ],
            if (guide.skills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final s in guide.skills) Chip(label: Text(s))],
              ),
            ],
            if (onRequest != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onRequest,
                icon: const Icon(Icons.front_hand_rounded),
                label: const Text('Pedir acompanhamento'),
              ),
            ],
            if (onRemovePreferred != null)
              TextButton(
                onPressed: onRemovePreferred,
                child: const Text('Deixar de ser guia de preferência'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Linhas de origem, destino e horário de um pedido.
class RequestRoute extends StatelessWidget {
  const RequestRoute(this.request, {super.key});

  final GuideRequest request;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${request.origin} → ${request.destination}'),
        if (request.schedule.isNotEmpty) Text('Quando: ${request.schedule}'),
        if (request.createdAt != null)
          Text(
            'Pedido em ${request.createdAt!.day.toString().padLeft(2, '0')}/'
            '${request.createdAt!.month.toString().padLeft(2, '0')}/'
            '${request.createdAt!.year}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// Liga para um telefone.
Future<void> callPhone(String phone) => launchUrl(
  Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')),
);

/// Pergunta a nota (1 a 5) e um comentário opcional.
Future<(int, String)?> askRating(
  BuildContext context,
  String guideName, {
  bool aboutPerson = false,
}) => showDialog<(int, String)>(
  context: context,
  builder: (_) => _RatingDialog(guideName: guideName, aboutPerson: aboutPerson),
);

class _RatingDialog extends StatefulWidget {
  const _RatingDialog({required this.guideName, this.aboutPerson = false});

  final String guideName;

  /// O guia avalia quem acompanhou (a nota aparece só para outros guias).
  final bool aboutPerson;

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  var _stars = 0;
  final _comment = TextEditingController();

  static const _meaning = ['', 'Ruim', 'Regular', 'Bom', 'Muito bom', 'Ótimo'];

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Colors.amber.shade700;
    return AlertDialog(
      title: Text('Como foi com ${widget.guideName}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.aboutPerson
                  ? 'Sua avaliação entra no resumo que outros guias veem '
                        'antes de aceitar um pedido. Pontualidade e respeito '
                        'contam mais que tudo.'
                  : 'Sua avaliação aparece no perfil do guia e ajuda outras '
                        'pessoas a pedir ajuda com segurança.',
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i de 5: ${_meaning[i]}',
                    iconSize: 36,
                    isSelected: _stars >= i,
                    icon: Icon(Icons.star_outline_rounded, color: color),
                    selectedIcon: Icon(Icons.star_rounded, color: color),
                    onPressed: () => setState(() => _stars = i),
                  ),
              ],
            ),
            if (_stars > 0)
              Text(
                _meaning[_stars],
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              maxLines: 3,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Comentário (opcional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Agora não'),
        ),
        FilledButton(
          onPressed: _stars == 0
              ? null
              : () => Navigator.pop(context, (_stars, _comment.text)),
          child: const Text('Enviar avaliação'),
        ),
      ],
    );
  }
}

/// Selo "Guia de preferência".
class PreferredBadge extends StatelessWidget {
  const PreferredBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.favorite_rounded,
            size: 16,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            'Guia de preferência',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onTertiaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
