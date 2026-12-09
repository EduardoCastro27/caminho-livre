import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../services/guide_service.dart';
import '../services/location_service.dart';
import '../services/meeting_service.dart';
import '../services/moderation.dart';
import '../services/nearby_service.dart';
import '../services/profile_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guide_widgets.dart';
import '../widgets/moderation_widgets.dart';
import '../widgets/profile_photo.dart';
import '../widgets/safety_widgets.dart';
import 'chat_screen.dart';
import 'follow_person_screen.dart';
import 'verification_screen.dart';

/// Área do guia: pedidos recebidos, disponibilidade e região, e histórico
/// com as avaliações recebidas.
class GuideHubScreen extends StatelessWidget {
  const GuideHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Atendimentos'),
          actions: const [RoleSwitchButton(), ContrastButton()],
          bottom: const TabBar(
            labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            tabs: [
              Tab(text: 'Pedidos', icon: Icon(Icons.inbox_rounded)),
              Tab(text: 'Disponibilidade', icon: Icon(Icons.event_available)),
              Tab(text: 'Histórico', icon: Icon(Icons.history_rounded)),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: AppState.instance,
          builder: (context, _) {
            final state = AppState.instance;
            if (!state.firebaseReady || !state.isRegistered) {
              return const LoginRequired();
            }
            return _GuideDoc(
              uid: state.user!.uid,
              builder: (guide) => TabBarView(
                children: [
                  _RequestsTab(guide: guide),
                  _AvailabilityTab(guide: guide),
                  _HistoryTab(guide: guide),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Lê o perfil de guia da pessoa (pode ainda não existir).
class _GuideDoc extends StatelessWidget {
  const _GuideDoc({required this.uid, required this.builder});

  final String uid;
  final Widget Function(GuideInfo? guide) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('guides')
          .doc(uid)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData && !snap.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snap.data?.data();
        return builder(data == null ? null : GuideInfo.fromMap(uid, data));
      },
    );
  }
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({required this.guide});

  final GuideInfo? guide;

  Future<void> _respond(GuideRequest r, String status) async {
    final state = AppState.instance;
    try {
      await GuideService.respond(r, status);
      // Aceitou: a foto do guia vai para o pedido (se ele quiser mostrar).
      if (status == 'aceito' && state.profile.visibility.photo) {
        await ProfileService.shareWith(r, state.user!.uid);
      }
      state.announce(switch (status) {
        'aceito' =>
          'Pedido de ${r.requesterName} aceito. Combine pelo chat e, ao '
              'encontrar a pessoa, peça o código do encontro.',
        'recusado' => 'Pedido recusado.',
        _ => 'Acompanhamento concluído. Obrigado por ajudar!',
      }, assistive: false);
    } catch (_) {
      state.announce('Não foi possível atualizar o pedido.', assistive: false);
    }
  }

  /// Guia novo (menos de 3 avaliações): só encontros em lugar público e uma
  /// pessoa por vez. Devolve o motivo quando não pode aceitar.
  static String? _newGuideLimit(GuideInfo? guide, GuideRequest r, int active) {
    if (guide != null && !guide.isNew) return null;
    if (r.publicPlace == false) {
      return 'Guias novos só aceitam encontros em lugar público. Combine '
          'pelo chat um local público e peça um novo pedido.';
    }
    if (active > 0) {
      return 'Guias novos acompanham uma pessoa por vez. Conclua o '
          'acompanhamento atual antes de aceitar outro.';
    }
    return null;
  }

  /// Confere o código que a pessoa disse e inicia o acompanhamento.
  Future<void> _start(BuildContext context, GuideRequest r) async {
    final state = AppState.instance;
    if (r.codeTriesLeft == 0) {
      state.announce(
        'As tentativas acabaram. Peça a ${r.requesterName} para gerar outro '
        'código no aparelho.',
        assistive: false,
      );
      return;
    }
    final code = await askMeetingCode(context, r);
    if (code == null) return;
    try {
      final ok = await MeetingService.start(
        r,
        code,
        guidePhone: state.profile.phone,
      );
      final left = r.codeTriesLeft - 1;
      state.announce(
        ok
            ? 'Acompanhamento iniciado com ${r.requesterName}.'
            : left > 0
            ? 'Código errado. ${left == 1 ? 'Resta 1 tentativa' : 'Restam $left tentativas'}.'
            : 'Código errado. Peça a ${r.requesterName} para gerar outro '
                  'código.',
        assistive: false,
      );
    } catch (_) {
      state.announce(
        'Não foi possível conferir o código agora.',
        assistive: false,
      );
    }
  }

  Future<void> _end(BuildContext context, GuideRequest r) async {
    final reason = await askEndForSafety(context, byGuide: true);
    if (reason == null) return;
    final state = AppState.instance;
    try {
      await MeetingService.endForSafety(r, byGuide: true, reason: reason);
      state.announce(
        'Acompanhamento encerrado. Se precisar, use o SOS.',
        assistive: false,
      );
    } catch (_) {
      state.announce('Não foi possível encerrar agora.', assistive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.user!.uid;
    final available = guide?.active ?? false;
    return _LinksOf(
      uid: uid,
      builder: (links) => _BlockedOf(
        uid: uid,
        builder: (blocked) =>
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: AppQueries.instance.requestsForMe(uid),
              builder: (context, snapshot) {
                if (!snapshot.hasData && !snapshot.hasError) {
                  return const Center(child: CircularProgressIndicator());
                }
                final all = GuideRequest.sorted(
                  (snapshot.data?.docs ?? const []).map(GuideRequest.fromDoc),
                );
                final active = all.where((r) => r.active).toList();
                // Pedidos de quem o guia bloqueou não aparecem.
                final pending = all
                    .where(
                      (r) =>
                          r.status == 'pendente' &&
                          !blocked.contains(r.requesterId),
                    )
                    .toList();
                return PageBody(
                  children: [
                    ModerationBanner(uid: uid),
                    _AvailabilityBanner(guide: guide),
                    const SafetyTipsCard(forGuide: true),
                    const SizedBox(height: 12),
                    if (active.isNotEmpty) ...[
                      const SectionTitle('Acompanhando agora'),
                      for (final r in active)
                        _RequestCard(
                          request: r,
                          link: links[r.requesterId],
                          serviceRadius: guide?.serviceRadius,
                          actions: [
                            if (r.accepted)
                              FilledButton.icon(
                                onPressed: () => _start(context, r),
                                icon: const Icon(Icons.pin_rounded),
                                label: const Text('Encontrei: digitar código'),
                              ),
                            if (r.inProgress || r.sharingLocation)
                              FilledButton.icon(
                                onPressed: () =>
                                    FollowPersonScreen.open(context, r),
                                icon: const Icon(Icons.share_location_rounded),
                                label: const Text('Acompanhar trajeto'),
                              ),
                            FilledButton.tonalIcon(
                              onPressed: () => ChatScreen.open(context, r),
                              icon: const Icon(Icons.forum_rounded),
                              label: const Text('Conversar'),
                            ),
                            if (r.inProgress && r.requesterPhone.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => callPhone(r.requesterPhone),
                                icon: const Icon(Icons.call_rounded),
                                label: const Text('Ligar'),
                              ),
                            if (r.inProgress)
                              OutlinedButton(
                                onPressed: () => _respond(r, 'concluido'),
                                child: const Text('Concluir'),
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .error,
                              ),
                              onPressed: () => _end(context, r),
                              icon: const Icon(Icons.gpp_maybe_rounded),
                              label: const Text('Encerrar por segurança'),
                            ),
                            if (r.inProgress && links[r.requesterId] == null)
                              ProposeLinkButton(request: r),
                          ],
                        ),
                      const SizedBox(height: 12),
                    ],
                    SectionTitle(
                      'Novos pedidos',
                      subtitle: available
                          ? 'Aceite ou recuse. Quem pediu é avisado na hora.'
                          : 'Você está indisponível, mas ainda pode responder.',
                    ),
                    if (pending.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Nenhum pedido aguardando resposta.'),
                        ),
                      ),
                    for (final r in pending)
                      _RequestCard(
                        request: r,
                        link: links[r.requesterId],
                        serviceRadius: guide?.serviceRadius,
                        actions: [
                          FilledButton(
                            onPressed:
                                _newGuideLimit(guide, r, active.length) == null
                                ? () => _respond(r, 'aceito')
                                : null,
                            child: const Text('Aceitar'),
                          ),
                          OutlinedButton(
                            onPressed: () => _respond(r, 'recusado'),
                            child: const Text('Recusar'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => ChatScreen.open(context, r),
                            icon: const Icon(Icons.forum_rounded),
                            label: const Text('Conversar'),
                          ),
                          if (_newGuideLimit(guide, r, active.length)
                              case final why?)
                            Text(
                              why,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

/// Resumo de quem pediu: nota dada por outros guias e e-mail confirmado.
class _PersonLine extends StatefulWidget {
  const _PersonLine({required this.uid});

  final String uid;

  @override
  State<_PersonLine> createState() => _PersonLineState();
}

class _PersonLineState extends State<_PersonLine> {
  late final _summary = People.summary(widget.uid);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PersonSummary>(
      future: _summary,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Icon(
                s.emailVerified
                    ? Icons.mark_email_read_rounded
                    : Icons.person_rounded,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(s.label)),
            ],
          ),
        );
      },
    );
  }
}

/// Pessoas que o guia bloqueou.
class _BlockedOf extends StatelessWidget {
  const _BlockedOf({required this.uid, required this.builder});

  final String uid;
  final Widget Function(Set<String> blocked) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: Moderation.myBlocks(uid),
      builder: (context, snap) => builder({
        for (final d in snap.data?.docs ?? const [])
          d.data()['blocked'] as String? ?? '',
      }),
    );
  }
}

/// Vínculos do guia por pessoa (confirmados ou aguardando a pessoa).
class _LinksOf extends StatelessWidget {
  const _LinksOf({required this.uid, required this.builder});

  final String uid;
  final Widget Function(Map<String, GuideLink> byPerson) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: GuideLinks.ofGuide(uid),
      builder: (context, snap) => builder({
        for (final d in snap.data?.docs ?? const [])
          (d.data()['personId'] as String? ?? ''): GuideLink.fromDoc(d),
      }),
    );
  }
}

/// O guia propõe salvar quem atendeu como "pessoa que acompanho".
class ProposeLinkButton extends StatelessWidget {
  const ProposeLinkButton({super.key, required this.request});

  final GuideRequest request;

  Future<void> _propose(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Acompanhar ${request.requesterName}?'),
        content: Text(
          '${request.requesterName} recebe um convite e precisa confirmar. '
          'Depois disso, os pedidos de ajuda dessa pessoa chegam a você mesmo '
          'de longe. Você continua podendo aceitar ou recusar cada pedido e '
          'pode desfazer quando quiser.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enviar convite'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final state = AppState.instance;
    try {
      await GuideLinks.propose(request, state.publicName);
      state.announce(
        'Convite enviado. ${request.requesterName} precisa confirmar.',
        assistive: false,
      );
    } catch (_) {
      state.announce('Não foi possível enviar o convite.', assistive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => _propose(context),
      icon: const Icon(Icons.favorite_border_rounded),
      label: const Text('Salvar como pessoa que acompanho'),
    );
  }
}

/// Mostra se o guia aparece para quem precisa e leva à aba de ajuste.
class _AvailabilityBanner extends StatelessWidget {
  const _AvailabilityBanner({required this.guide});

  final GuideInfo? guide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = guide?.active ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        color: on ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
        child: ListTile(
          minTileHeight: 64,
          leading: Icon(
            on ? Icons.toggle_on_rounded : Icons.toggle_off_outlined,
            size: 36,
            color: on ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(
            on ? 'Você está disponível' : 'Você está indisponível',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(
            guide == null
                ? 'Preencha sua região e horários para receber pedidos.'
                : !guide!.verified
                ? 'Verifique sua identidade para aparecer para quem pede '
                      'ajuda.'
                : !on
                ? 'Seu perfil não aparece para quem pede ajuda.'
                : guide!.base == null
                ? 'Defina seu ponto de atendimento para aparecer para quem '
                      'está perto.'
                : 'Atende até ${NearbyService.radiusLabel(guide!.serviceRadius.toDouble())} '
                      'do seu ponto. Pessoas que você acompanha chegam de '
                      'qualquer distância.',
          ),
          trailing: TextButton(
            onPressed: () => DefaultTabController.of(context).animateTo(1),
            child: Text(guide == null ? 'Começar' : 'Ajustar'),
          ),
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.actions,
    this.link,
    this.serviceRadius,
  });

  final GuideRequest request;
  final List<Widget> actions;
  final GuideLink? link;
  final int? serviceRadius;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final scheme = Theme.of(context).colorScheme;
    final d = r.approxDistance;
    // Fora de 1 km (ou do raio do guia): avisar distância e tempo a pé.
    final far =
        d != null &&
        d > math.min(guideSearchRadius, (serviceRadius ?? 1000).toDouble());
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    RequestPhoto(
                      request: r,
                      personId: r.requesterId,
                      name: r.requesterName,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${r.requesterName} • ${r.statusLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    SafetyMenuButton(
                      targetId: r.requesterId,
                      targetName: r.requesterName,
                      where: 'pedido',
                      requestId: r.id,
                    ),
                  ],
                ),
                if (!r.active && r.status == 'pendente')
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'A foto, se houver, aparece depois que você aceitar.',
                    ),
                  ),
                if (link != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    link!.confirmed
                        ? 'Pessoa que você acompanha'
                        : 'Convite para acompanhar enviado',
                    style: TextStyle(
                      color: scheme.tertiary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                _PersonLine(uid: r.requesterId),
                RequestRoute(r),
                if (r.publicPlace != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Icon(
                          r.publicPlace!
                              ? Icons.storefront_rounded
                              : Icons.warning_amber_rounded,
                          size: 18,
                          color: r.publicPlace! ? null : scheme.error,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            r.publicPlace!
                                ? 'Encontro em lugar público'
                                : 'O ponto de encontro não é um lugar '
                                      'público. Combine pelo chat um local '
                                      'movimentado.',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: r.publicPlace! ? null : scheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (d != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: far ? const EdgeInsets.all(10) : EdgeInsets.zero,
                    decoration: far
                        ? BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          )
                        : null,
                    child: Text(
                      far
                          ? 'Longe do seu raio: ${distanceAndEta(d)}. Veja se '
                                'consegue chegar antes de aceitar.'
                          : 'Distância: ${distanceAndEta(d)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: far ? scheme.onErrorContainer : null,
                      ),
                    ),
                  ),
                if (r.requesterProfile.isNotEmpty)
                  Text('Perfil: ${r.requesterProfile}'),
                if (r.notes.isNotEmpty) Text('Obs.: ${r.notes}'),
                if (r.sharingLocation)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Icon(Icons.share_location_rounded, size: 18),
                        SizedBox(width: 6),
                        Expanded(child: Text('Compartilhando a localização')),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AvailabilityTab extends StatefulWidget {
  const _AvailabilityTab({required this.guide});

  final GuideInfo? guide;

  @override
  State<_AvailabilityTab> createState() => _AvailabilityTabState();
}

class _AvailabilityTabState extends State<_AvailabilityTab> {
  static const _skillOptions = [
    'Baixa visão / cegueira',
    'Cadeira de rodas',
    'Libras',
    'Pessoas idosas',
    'Travessias',
    'Transporte público',
  ];

  late final _region = TextEditingController(text: widget.guide?.region);
  late final _availability = TextEditingController(
    text: widget.guide?.availability,
  );
  late final _notes = TextEditingController(text: widget.guide?.notes);
  late List<String> _skills = [...?widget.guide?.skills];
  late int _serviceRadius = widget.guide?.serviceRadius ?? 1000;
  var _saving = false;
  var _locating = false;
  String? _locationNote;

  /// Usa a posição atual como ponto de atendimento (arredondado).
  Future<bool> _updateBase() async {
    setState(() {
      _locating = true;
      _locationNote = null;
    });
    final result = await LocationService.current();
    var ok = false;
    if (result.latLng != null) {
      try {
        await GuideLinks.setBase(AppState.instance.user!.uid, result.latLng!);
        ok = true;
      } catch (_) {
        _locationNote = 'Não foi possível salvar o ponto agora.';
      }
    } else {
      _locationNote = result.error;
    }
    if (mounted) setState(() => _locating = false);
    return ok;
  }

  @override
  void dispose() {
    _region.dispose();
    _availability.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save({required bool active}) async {
    if (active && _region.text.trim().isEmpty) {
      showMessage(context, 'Informe a região onde pode ajudar.');
      return;
    }
    final state = AppState.instance;
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('guides')
          .doc(state.user!.uid)
          .set({
            'name': state.publicName,
            'region': _region.text.trim(),
            'hideRatings': !state.profile.visibility.ratings,
            'hideRegion': !state.profile.visibility.region,
            'availability': _availability.text.trim(),
            'notes': _notes.text.trim(),
            'skills': _skills,
            'active': active,
            'serviceRadius': _serviceRadius,
            if (widget.guide == null) 'since': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      // Sem ponto de atendimento o guia não aparece na busca por perto.
      if (active && widget.guide?.base == null) await _updateBase();
      state.announce(
        active
            ? 'Você está disponível. Seu perfil aparece para quem precisa de '
                  'apoio.'
            : 'Você está indisponível. Seu perfil não aparece na lista.',
        assistive: false,
      );
    } catch (_) {
      state.announce(
        'Não foi possível salvar sua disponibilidade.',
        assistive: false,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.guide?.active ?? false;
    final verified = widget.guide?.verified ?? false;
    return PageBody(
      children: [
        VerificationCard(guide: widget.guide),
        const SizedBox(height: 12),
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.volunteer_activism_rounded),
            title: const Text(
              'Disponível para acompanhar',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              active
                  ? 'Seu perfil aparece para quem pede ajuda.'
                  : verified
                  ? 'Ligue quando puder receber pedidos.'
                  : 'Disponível depois da verificação de identidade.',
            ),
            value: active,
            // Sem o selo, só dá para desligar.
            onChanged: _saving || (!verified && !active)
                ? null
                : (v) => _save(active: v),
          ),
        ),
        const SizedBox(height: 16),
        SectionTitle(
          'Onde você atende',
          subtitle:
              'Quem pede ajuda encontra guias a até 1 km. Você aparece para '
              'quem estiver dentro do seu raio a partir deste ponto. Pessoas '
              'que você acompanha chegam de qualquer distância.',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.guide?.base == null
                      ? 'Ponto de atendimento ainda não definido.'
                      : 'Ponto de atendimento definido '
                            '${_ago(widget.guide!.baseAt)}.',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Guardamos o ponto arredondado (cerca de 100 m). Quem pede '
                  'ajuda vê só a distância aproximada.',
                ),
                if (_locationNote != null) ...[
                  const SizedBox(height: 6),
                  Text(_locationNote!),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _locating || widget.guide == null
                      ? null
                      : () async {
                          if (await _updateBase()) {
                            AppState.instance.announce(
                              'Ponto de atendimento atualizado.',
                              assistive: false,
                            );
                          }
                        },
                  icon: const Icon(Icons.my_location_rounded),
                  label: Text(
                    _locating
                        ? 'Buscando sua posição...'
                        : 'Usar minha localização atual',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Até onde você consegue ir',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: [
                    for (final r in serviceRadiusOptions)
                      ButtonSegment(
                        value: r,
                        label: Text(NearbyService.radiusLabel(r.toDouble())),
                      ),
                  ],
                  selected: {_serviceRadius},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) =>
                      setState(() => _serviceRadius = s.first),
                  style: SegmentedButton.styleFrom(
                    minimumSize: const Size(0, kTouchTarget),
                  ),
                ),
                if (widget.guide != null &&
                    _serviceRadius != widget.guide!.serviceRadius)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Toque em Salvar, abaixo, para aplicar.'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const SectionTitle(
          'Região e horários',
          subtitle: 'Quem pede ajuda vê estas informações no seu perfil.',
        ),
        TextField(
          controller: _region,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: 'Região onde pode ajudar',
            hintText: 'Ex.: Pedreira, Umarizal e Centro',
            prefixIcon: Icon(Icons.map_rounded),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _availability,
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: 'Dias e horários',
            hintText: 'Ex.: segunda a sexta, 14h às 19h',
            prefixIcon: Icon(Icons.schedule_rounded),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _notes,
          maxLines: 3,
          maxLength: 300,
          decoration: const InputDecoration(
            labelText: 'Como você pode ajudar',
            hintText: 'Ex.: acompanho pessoas com baixa visão em estações.',
          ),
        ),
        const Text(
          'Experiência com',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        ChoiceWrap(
          options: _skillOptions,
          isSelected: _skills.contains,
          onTap: (s) => setState(
            () => _skills = _skills.contains(s)
                ? (_skills..remove(s))
                : [..._skills, s],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _saving
              ? null
              : () =>
                    _save(active: active || (widget.guide == null && verified)),
          icon: const Icon(Icons.save_rounded),
          label: Text(
            widget.guide == null && verified
                ? 'Salvar e ficar disponível'
                : 'Salvar',
          ),
        ),
      ],
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.guide});

  final GuideInfo? guide;

  Future<void> _ratePerson(BuildContext context, GuideRequest r) async {
    final answer = await askRating(context, r.requesterName, aboutPerson: true);
    if (answer == null) return;
    final state = AppState.instance;
    try {
      await People.rate(r, answer.$1, comment: answer.$2);
      state.announce('Avaliação enviada. Obrigado!', assistive: false);
    } catch (_) {
      state.announce(
        'Não foi possível enviar a avaliação agora.',
        assistive: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uid = AppState.instance.user!.uid;
    return _LinksOf(
      uid: uid,
      builder: (links) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: AppQueries.instance.requestsForMe(uid),
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = GuideRequest.sorted(
            (snapshot.data?.docs ?? const []).map(GuideRequest.fromDoc),
          );
          final past = all.where((r) => !r.open).toList();
          // Convite só no atendimento concluído mais recente de cada pessoa.
          final offerLink = <String>{};
          final seenPeople = <String>{};
          for (final r in past) {
            if (r.done && seenPeople.add(r.requesterId)) offerLink.add(r.id);
          }
          final stats = GuideStats.of(all);
          final avg = stats.average;
          return PageBody(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Seu perfil de guia',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (guide?.verified ?? false) const VerifiedBadge(),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${stats.done} '
                        '${stats.done == 1 ? 'acompanhamento concluído' : 'acompanhamentos concluídos'}',
                      ),
                      const SizedBox(height: 4),
                      if (avg == null)
                        const Text('Ainda sem avaliações.')
                      else
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            RatingStars(avg),
                            Text(
                              '${formatRating(avg)} de 5 • ${stats.ratingCount} '
                              '${stats.ratingCount == 1 ? 'avaliação' : 'avaliações'}',
                            ),
                          ],
                        ),
                      if (!(guide?.verified ?? false)) ...[
                        const SizedBox(height: 10),
                        Text(
                          'A equipe do Via Livre confere os perfis de guia. '
                          'Depois disso, aparece o selo "Verificado pela equipe".',
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const SectionTitle(
                'Pessoas que você acompanha',
                subtitle:
                    'Os pedidos delas chegam a você mesmo de longe. Cada pessoa '
                    'confirma o convite, e qualquer um dos dois pode desfazer.',
              ),
              if (links.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Ninguém ainda. Depois de um atendimento concluído, toque '
                      'em "Salvar como pessoa que acompanho".',
                    ),
                  ),
                ),
              for (final link in links.values)
                Card(
                  child: ListTile(
                    minTileHeight: 64,
                    leading: Icon(
                      link.confirmed
                          ? Icons.favorite_rounded
                          : Icons.hourglass_top_rounded,
                      color: theme.colorScheme.tertiary,
                    ),
                    title: Text(
                      link.personName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      link.confirmed ? 'Confirmado' : 'Aguardando confirmação',
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        try {
                          await GuideLinks.remove(link);
                          AppState.instance.announce(
                            '${link.personName} saiu da sua lista.',
                            assistive: false,
                          );
                        } catch (_) {
                          AppState.instance.announce(
                            'Não foi possível remover agora.',
                            assistive: false,
                          );
                        }
                      },
                      child: const Text('Remover'),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const SectionTitle('Atendimentos anteriores'),
              if (past.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Nenhum atendimento encerrado ainda.'),
                  ),
                ),
              for (final r in past)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${r.requesterName} • ${r.statusLabel}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        RequestRoute(r),
                        if (r.rating != null) ...[
                          const SizedBox(height: 8),
                          RatingStars(r.rating!.toDouble()),
                          if (r.ratingComment.isNotEmpty)
                            Text('"${r.ratingComment}"'),
                        ] else if (r.done)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text('Ainda não avaliado.'),
                          ),
                        if (r.guideRating != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Text('Sua nota para a pessoa: '),
                              RatingStars(r.guideRating!.toDouble()),
                            ],
                          ),
                        ],
                        if (r.canGuideRate) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () => _ratePerson(context, r),
                              icon: const Icon(Icons.star_outline_rounded),
                              label: Text('Avaliar ${r.requesterName}'),
                            ),
                          ),
                        ],
                        if (offerLink.contains(r.id) &&
                            links[r.requesterId] == null) ...[
                          const SizedBox(height: 10),
                          ProposeLinkButton(request: r),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// "há 5 minutos", "há 3 horas", "há 2 dias".
String _ago(DateTime? at) {
  if (at == null) return 'agora';
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'agora';
  if (d.inHours < 1) {
    return 'há ${d.inMinutes} ${d.inMinutes == 1 ? 'minuto' : 'minutos'}';
  }
  if (d.inDays < 1) {
    return 'há ${d.inHours} ${d.inHours == 1 ? 'hora' : 'horas'}';
  }
  return 'há ${d.inDays} ${d.inDays == 1 ? 'dia' : 'dias'}';
}
