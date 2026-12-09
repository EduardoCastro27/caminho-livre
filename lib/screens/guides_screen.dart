import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../services/guide_finder.dart';
import '../services/guide_service.dart';
import '../services/location_share.dart';
import '../services/meeting_service.dart';
import '../services/profile_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guide_widgets.dart';
import '../widgets/moderation_widgets.dart';
import '../widgets/profile_photo.dart';
import '../widgets/safety_widgets.dart';
import 'chat_screen.dart';

/// Rede de apoio do modo guiado: guias disponíveis (os de preferência
/// primeiro), pedido de acompanhamento e histórico com avaliações.
class GuidesScreen extends StatelessWidget {
  const GuidesScreen({super.key});

  /// Guia escolhido na lista, para já vir selecionado no pedido.
  static final preselected = ValueNotifier<String?>(null);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Guias'),
          actions: const [RoleSwitchButton(), ContrastButton()],
          bottom: const TabBar(
            labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            tabs: [
              Tab(text: 'Guias', icon: Icon(Icons.groups_rounded)),
              Tab(text: 'Pedir ajuda', icon: Icon(Icons.front_hand_rounded)),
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
            return const TabBarView(
              children: [_GuidesList(), _RequestTab(), _HistoryTab()],
            );
          },
        ),
      ),
    );
  }
}

/// Convites de guias que querem acompanhar a pessoa: ela confirma ou recusa.
class _LinkInvites extends StatelessWidget {
  const _LinkInvites({required this.uid});

  final String uid;

  Future<void> _answer(GuideLink link, bool accept) async {
    final state = AppState.instance;
    try {
      if (accept) {
        await GuideLinks.confirm(link);
      } else {
        await GuideLinks.remove(link);
      }
      state.announce(
        accept
            ? '${link.guideName} agora é seu guia de preferência.'
            : 'Convite recusado.',
        speakIt: false,
      );
      unawaited(GuideFinder.instance.refresh(uid));
    } catch (_) {
      state.announce('Não foi possível responder agora.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: GuideLinks.ofPerson(uid),
      builder: (context, snap) {
        final invites = (snap.data?.docs ?? const [])
            .map(GuideLink.fromDoc)
            .where((l) => !l.confirmed)
            .toList();
        if (invites.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final link in invites)
              Semantics(
                liveRegion: true,
                child: Card(
                  color: scheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${link.guideName} quer ser seu guia de preferência',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Se você confirmar, seus pedidos de ajuda podem '
                          'chegar a ${link.guideName} mesmo de longe, e o '
                          'guia aparece primeiro na sua lista. Cada pedido '
                          'continua podendo ser aceito ou recusado, e você '
                          'pode desfazer quando quiser.',
                          style: TextStyle(color: scheme.onTertiaryContainer),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton(
                              onPressed: () => _answer(link, true),
                              child: const Text('Confirmar'),
                            ),
                            OutlinedButton(
                              onPressed: () => _answer(link, false),
                              child: const Text('Recusar'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}

/// Lista de guias: os de preferência primeiro (a qualquer distância), depois
/// os que atendem a até 1 km de onde a pessoa está, do mais perto ao mais
/// longe. O raio do mapa não muda esta busca.
class _GuidesList extends StatefulWidget {
  const _GuidesList();

  @override
  State<_GuidesList> createState() => _GuidesListState();
}

class _GuidesListState extends State<_GuidesList> {
  String get _uid => AppState.instance.user!.uid;

  @override
  void initState() {
    super.initState();
    GuideFinder.instance.refreshIfStale(_uid);
  }

  Future<void> _removePreferred(GuideInfo g) async {
    final state = AppState.instance;
    try {
      await FirebaseFirestore.instance
          .collection('guideLinks')
          .doc(GuideLink.idFor(g.id, _uid))
          .delete();
      state.announce(
        '${g.name} deixou de ser seu guia de preferência.',
        speakIt: false,
      );
      unawaited(GuideFinder.instance.refresh(_uid));
    } catch (_) {
      state.announce('Não foi possível desfazer agora.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final finder = GuideFinder.instance;
    return ListenableBuilder(
      listenable: finder,
      builder: (context, _) {
        final preferred = finder.matches.where((m) => m.preferred).toList();
        final nearby = finder.matches.where((m) => !m.preferred).toList();

        Widget card(GuideMatch m) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GuideProfileCard(
            guide: m.guide,
            preferred: m.preferred,
            distance: m.distance,
            onRemovePreferred: m.preferred
                ? () => _removePreferred(m.guide)
                : null,
            onRequest: () {
              GuidesScreen.preselected.value = m.guide.id;
              DefaultTabController.of(context).animateTo(1);
            },
          ),
        );

        return RefreshIndicator(
          onRefresh: () => finder.refresh(_uid),
          child: PageBody(
            children: [
              ModerationBanner(uid: _uid),
              _LinkInvites(uid: _uid),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      finder.loading
                          ? 'Buscando guias perto de você...'
                          : 'Guias a até 1 km de você',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: finder.loading
                        ? null
                        : () => finder.refresh(_uid),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Atualizar'),
                  ),
                ],
              ),
              if (finder.loading) const LinearProgressIndicator(),
              if (finder.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(finder.error!),
                  ),
                ),
              if (finder.me == null && !finder.loading)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '${finder.locationNote ?? 'Sem localização.'} Para ver '
                      'guias por perto, o app precisa saber onde você está. '
                      'Seus guias de preferência aparecem mesmo assim.',
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (preferred.isNotEmpty) ...[
                const SectionTitle(
                  'Seus guias de preferência',
                  subtitle: 'Recebem seus pedidos mesmo de longe.',
                ),
                for (final m in preferred) card(m),
                const SizedBox(height: 8),
              ],
              SectionTitle(
                'Guias por perto',
                subtitle:
                    'Disponíveis agora e que atendem até onde você está, do '
                    'mais perto ao mais longe.',
              ),
              if (nearby.isEmpty && !finder.loading)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Nenhum guia disponível a até 1 km agora. Tente '
                      'atualizar em alguns minutos ou peça a um guia de '
                      'preferência.',
                    ),
                  ),
                ),
              for (final m in nearby) card(m),
            ],
          ),
        );
      },
    );
  }
}

class _RequestTab extends StatefulWidget {
  const _RequestTab();

  @override
  State<_RequestTab> createState() => _RequestTabState();
}

class _RequestTabState extends State<_RequestTab> {
  final _formKey = GlobalKey<FormState>();
  final _origin = TextEditingController();
  final _destination = TextEditingController();
  final _schedule = TextEditingController(text: 'Agora');
  final _notes = TextEditingController();
  String? _guideId;
  var _sending = false;

  /// Ponto de encontro em lugar público e movimentado (recomendado).
  var _publicPlace = true;

  @override
  void initState() {
    super.initState();
    final p = AppState.instance.profile;
    if (p.street.isNotEmpty) {
      _origin.text = [p.street, p.number].where((e) => e.isNotEmpty).join(', ');
    }
    _guideId = GuidesScreen.preselected.value;
    GuidesScreen.preselected.addListener(_onPreselect);
    final user = AppState.instance.user!;
    GuideFinder.instance.refreshIfStale(user.uid);
    // O guia vê no pedido se o e-mail de quem pede está confirmado.
    People.syncEmail(user.uid, user.emailVerified).catchError((_) {});
  }

  void _onPreselect() =>
      setState(() => _guideId = GuidesScreen.preselected.value);

  @override
  void dispose() {
    GuidesScreen.preselected.removeListener(_onPreselect);
    for (final c in [_origin, _destination, _schedule, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send(GuideMatch match) async {
    if (!_formKey.currentState!.validate()) return;
    final state = AppState.instance;
    setState(() => _sending = true);
    try {
      final d = match.distance;
      final visibility = state.profile.visibility;
      final ref = await FirebaseFirestore.instance
          .collection('guideRequests')
          .add({
            'requesterId': state.user!.uid,
            'requesterName': state.publicName,
            'requesterProfile': visibility.needs ? state.profile.summary : '',
            'publicPlace': _publicPlace,
            'guideId': match.guide.id,
            'guideName': match.guide.name,
            'origin': _origin.text.trim(),
            'destination': _destination.text.trim(),
            'schedule': _schedule.text.trim(),
            'notes': _notes.text.trim(),
            // Só a distância aproximada: a posição vai depois do aceite.
            if (d != null) 'approxDistance': (d / 50).round() * 50,
            'status': 'pendente',
            'createdAt': FieldValue.serverTimestamp(),
          });
      // A foto vai junto, mas o guia só vê depois de aceitar.
      if (visibility.photo) {
        unawaited(
          ProfileService.shareWith(
            GuideRequest(id: ref.id, status: 'pendente'),
            state.user!.uid,
          ),
        );
      }
      state.announce(
        'Pedido enviado para ${match.guide.name}. Você será avisado aqui '
        'quando houver resposta.',
      );
      _notes.clear();
    } catch (_) {
      state.announce('Não foi possível enviar o pedido agora.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.user!.uid;
    final finder = GuideFinder.instance;
    return ListenableBuilder(
      listenable: finder,
      builder: (context, _) {
        final list = finder.matches;
        final chosen = _guideId == null ? null : finder.byId(_guideId!);
        return Form(
          key: _formKey,
          child: PageBody(
            children: [
              ModerationBanner(uid: uid),
              _OpenRequests(uid: uid),
              const SafetyTipsCard(),
              const SizedBox(height: 12),
              const SectionTitle(
                'Novo pedido de acompanhamento',
                subtitle:
                    'Informe de onde para onde e quando precisa de apoio. Sua '
                    'localização exata só vai para o guia depois que ele '
                    'aceitar.',
              ),
              DropdownButtonFormField<String>(
                initialValue: chosen?.guide.id,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Guia',
                  prefixIcon: Icon(Icons.person_search_rounded),
                ),
                items: [
                  for (final m in list)
                    DropdownMenuItem(
                      value: m.guide.id,
                      child: Text(
                        [
                          m.guide.name,
                          if (m.preferred) '(preferência)',
                          if (m.distance != null)
                            '• ${distanceLabel(m.distance!)}',
                        ].join(' '),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _guideId = v),
                validator: (v) => v == null ? 'Escolha um guia.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _origin,
                decoration: const InputDecoration(
                  labelText: 'Ponto de encontro',
                  prefixIcon: Icon(Icons.trip_origin_rounded),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Informe o ponto de encontro.'
                    : null,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _publicPlace,
                onChanged: (v) => setState(() => _publicPlace = v ?? false),
                title: const Text('É um lugar público e movimentado'),
                subtitle: Text(
                  _publicPlace
                      ? 'Ex.: ponto de ônibus, praça, entrada de loja ou '
                            'estação.'
                      : 'Prefira encontrar o guia em lugar público. O guia '
                            'verá que o ponto não é público.',
                ),
              ),
              const SizedBox(height: 4),
              TextFormField(
                controller: _destination,
                decoration: const InputDecoration(
                  labelText: 'Destino',
                  prefixIcon: Icon(Icons.flag_rounded),
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Informe o destino.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _schedule,
                decoration: const InputDecoration(
                  labelText: 'Quando',
                  hintText: 'Ex.: Agora, hoje às 16h',
                  prefixIcon: Icon(Icons.schedule_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Observações (opcional)',
                  hintText: 'Ex.: preciso de ajuda para atravessar a avenida.',
                ),
              ),
              FilledButton.icon(
                onPressed: _sending || list.isEmpty
                    ? null
                    : () => chosen == null
                          ? _formKey.currentState!.validate()
                          : _send(chosen),
                icon: const Icon(Icons.send_rounded),
                label: Text(
                  _sending ? 'Enviando...' : 'Enviar pedido de ajuda',
                ),
              ),
              if (list.isEmpty && !finder.loading)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Nenhum guia disponível a até 1 km agora, nem guias de '
                    'preferência.',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _OpenRequests extends StatelessWidget {
  const _OpenRequests({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsByMe(uid),
      builder: (context, snapshot) {
        final open = GuideRequest.sorted(
          (snapshot.data?.docs ?? const []).map(GuideRequest.fromDoc),
        ).where((r) => r.open).toList();
        if (open.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Seus pedidos em andamento'),
              for (final r in open)
                _OpenRequestCard(key: ValueKey(r.id), request: r),
            ],
          ),
        );
      },
    );
  }
}

class _OpenRequestCard extends StatefulWidget {
  const _OpenRequestCard({super.key, required this.request});

  final GuideRequest request;

  @override
  State<_OpenRequestCard> createState() => _OpenRequestCardState();
}

class _OpenRequestCardState extends State<_OpenRequestCard> {
  /// Código do encontro, para o chat não deixar enviá-lo.
  String? _code;

  GuideRequest get request => widget.request;

  Future<void> _cancel() async {
    final state = AppState.instance;
    try {
      if (LocationShare.instance.isSharing(request.id)) {
        await LocationShare.instance.stop(clear: false);
      }
      await GuideService.cancel(request);
      state.announce('Pedido cancelado.', speakIt: false);
    } catch (_) {
      state.announce('Não foi possível cancelar o pedido agora.');
    }
  }

  Future<void> _end() async {
    final reason = await askEndForSafety(context, byGuide: false);
    if (reason == null) return;
    final state = AppState.instance;
    try {
      if (LocationShare.instance.isSharing(request.id)) {
        await LocationShare.instance.stop(clear: false);
      }
      await MeetingService.endForSafety(
        request,
        byGuide: false,
        reason: reason,
      );
      state.announce(
        'Acompanhamento encerrado. Se precisar, use o botão SOS.',
        speakIt: false,
      );
    } catch (_) {
      state.announce('Não foi possível encerrar agora. Use o SOS se precisar.');
    }
  }

  Future<void> _sharePhone() async {
    final state = AppState.instance;
    try {
      await MeetingService.shareRequesterPhone(request, state.profile.phone);
      state.announce(
        'Seu telefone foi enviado para ${request.guideName}.',
        speakIt: false,
      );
    } catch (_) {
      state.announce('Não foi possível enviar o telefone agora.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = request;
    final myPhone = AppState.instance.profile.phone.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: Card(
          color: r.active ? scheme.secondaryContainer : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (r.active)
                      RequestPhoto(
                        request: r,
                        personId: r.guideId,
                        name: r.guideName,
                      )
                    else
                      Icon(Icons.hourglass_top_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${r.guideName}: ${r.statusLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    SafetyMenuButton(
                      targetId: r.guideId,
                      targetName: r.guideName,
                      where: 'pedido',
                      requestId: r.id,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                RequestRoute(r),
                if (r.accepted) ...[
                  const SizedBox(height: 10),
                  MeetingCodeCard(
                    request: r,
                    onCode: (c) => setState(() => _code = c),
                  ),
                ],
                if (r.inProgress) ...[
                  const SizedBox(height: 10),
                  LiveShareCard(request: r),
                ],
                if (r.active) ...[
                  const SizedBox(height: 8),
                  _ShareLocationTile(request: r),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          ChatScreen.open(context, r, secret: _code),
                      icon: const Icon(Icons.forum_rounded),
                      label: const Text('Conversar'),
                    ),
                    if (r.inProgress && r.guidePhone.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () => callPhone(r.guidePhone),
                        icon: const Icon(Icons.call_rounded),
                        label: const Text('Ligar para o guia'),
                      ),
                    if (r.inProgress &&
                        r.requesterPhone.isEmpty &&
                        myPhone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: _sharePhone,
                        icon: const Icon(Icons.phone_forwarded_rounded),
                        label: const Text('Passar meu telefone ao guia'),
                      ),
                    if (!r.inProgress)
                      OutlinedButton(
                        onPressed: _cancel,
                        child: const Text('Cancelar pedido'),
                      ),
                    if (r.active)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: scheme.error,
                        ),
                        onPressed: _end,
                        icon: const Icon(Icons.gpp_maybe_rounded),
                        label: const Text('Encerrar por segurança'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Liga e desliga o compartilhamento da posição com o guia.
class _ShareLocationTile extends StatelessWidget {
  const _ShareLocationTile({required this.request});

  final GuideRequest request;

  @override
  Widget build(BuildContext context) {
    final share = LocationShare.instance;
    return ListenableBuilder(
      listenable: share,
      builder: (context, _) {
        final on = share.isSharing(request.id);
        return Card(
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.share_location_rounded),
                title: const Text('Compartilhar minha localização com o guia'),
                subtitle: Text(
                  on
                      ? '${request.guideName} vê onde você está até o fim do '
                            'acompanhamento.'
                      : 'Só durante este acompanhamento. Desligue quando quiser.',
                ),
                value: on,
                onChanged: (v) {
                  if (v) {
                    share.start(request.reference!);
                    AppState.instance.announce(
                      'Compartilhando sua localização com ${request.guideName}.',
                      speakIt: false,
                    );
                  } else {
                    share.stop();
                    AppState.instance.announce(
                      'Localização não é mais compartilhada.',
                      speakIt: false,
                    );
                  }
                },
              ),
              if (share.error != null && !on)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(share.error!),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab();

  Future<void> _rate(BuildContext context, GuideRequest r) async {
    final answer = await askRating(context, r.guideName);
    if (answer == null) return;
    final state = AppState.instance;
    try {
      await GuideService.rate(r, answer.$1, comment: answer.$2);
      state.announce('Obrigado! Sua avaliação foi enviada.', speakIt: false);
    } catch (_) {
      state.announce('Não foi possível enviar a avaliação agora.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final uid = state.user!.uid;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsByMe(uid),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final past = GuideRequest.sorted(
          snapshot.data!.docs.map(GuideRequest.fromDoc),
        ).where((r) => !r.open).toList();
        return PageBody(
          children: [
            const SectionTitle(
              'Seus pedidos de ajuda',
              subtitle: 'Avalie quem acompanhou você.',
            ),
            if (past.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Nenhum pedido encerrado ainda.'),
                ),
              ),
            for (final r in past)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${r.guideName} • ${r.statusLabel}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          SafetyMenuButton(
                            targetId: r.guideId,
                            targetName: r.guideName,
                            where: 'historico',
                            requestId: r.id,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      RequestRoute(r),
                      if (r.rating != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Text('Sua avaliação: '),
                            RatingStars(r.rating!.toDouble()),
                          ],
                        ),
                        if (r.ratingComment.isNotEmpty)
                          Text('"${r.ratingComment}"'),
                      ],
                      if (r.canRate) ...[
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: () => _rate(context, r),
                          icon: const Icon(Icons.star_rounded),
                          label: const Text('Avaliar guia'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
