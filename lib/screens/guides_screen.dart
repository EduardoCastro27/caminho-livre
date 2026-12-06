import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../services/guide_service.dart';
import '../services/location_share.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guide_widgets.dart';

/// Rede de apoio do modo guiado: guias disponíveis (os de confiança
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

List<GuideInfo> _guidesFrom(
  QuerySnapshot<Map<String, dynamic>>? snap,
  String myUid,
) {
  final list = [
    for (final d in snap?.docs ?? const [])
      if (d.id != myUid) GuideInfo.fromMap(d.id, d.data()),
  ];
  // Verificados e mais bem avaliados primeiro.
  list.sort((a, b) {
    if (a.verified != b.verified) return a.verified ? -1 : 1;
    return (b.average ?? 0).compareTo(a.average ?? 0);
  });
  return list;
}

class _GuidesList extends StatelessWidget {
  const _GuidesList();

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final myUid = state.user!.uid;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.activeGuides,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const PageBody(
            children: [Text('Não foi possível carregar os guias agora.')],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final guides = _guidesFrom(snapshot.data, myUid);
        final trusted = guides
            .where((g) => state.isTrustedGuide(g.id))
            .toList();
        final others = guides
            .where((g) => !state.isTrustedGuide(g.id))
            .toList();
        final away = state.profile.trustedGuides.length - trusted.length;

        Widget card(GuideInfo g) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GuideProfileCard(
            guide: g,
            trusted: state.isTrustedGuide(g.id),
            onToggleTrusted: () => state.toggleTrustedGuide(g.id, g.name),
            onRequest: () {
              GuidesScreen.preselected.value = g.id;
              DefaultTabController.of(context).animateTo(1);
            },
          ),
        );

        return PageBody(
          children: [
            if (trusted.isNotEmpty || away > 0) ...[
              const SectionTitle(
                'Seus guias de confiança',
                subtitle: 'Toque no coração de um guia para guardá-lo aqui.',
              ),
              for (final g in trusted) card(g),
              if (away > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    away == 1
                        ? '1 guia de confiança está indisponível agora.'
                        : '$away guias de confiança estão indisponíveis agora.',
                  ),
                ),
            ],
            SectionTitle(
              trusted.isEmpty
                  ? 'Guias disponíveis'
                  : 'Outros guias disponíveis',
              subtitle:
                  'Moradores, acompanhantes e voluntários que se ofereceram '
                  'para ajudar em trajetos e travessias.',
            ),
            if (others.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Nenhum outro guia disponível agora. Convide alguém de '
                    'confiança a criar uma conta e escolher "Ser guia".',
                  ),
                ),
              ),
            for (final g in others) card(g),
          ],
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

  @override
  void initState() {
    super.initState();
    final p = AppState.instance.profile;
    if (p.street.isNotEmpty) {
      _origin.text = [p.street, p.number].where((e) => e.isNotEmpty).join(', ');
    }
    _guideId = GuidesScreen.preselected.value;
    GuidesScreen.preselected.addListener(_onPreselect);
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

  Future<void> _send(Map<String, String> guideNames) async {
    if (!_formKey.currentState!.validate()) return;
    final state = AppState.instance;
    setState(() => _sending = true);
    try {
      await FirebaseFirestore.instance.collection('guideRequests').add({
        'requesterId': state.user!.uid,
        'requesterName': state.displayName,
        'requesterPhone': state.profile.phone,
        'requesterProfile': state.profile.summary,
        'guideId': _guideId,
        'guideName': guideNames[_guideId] ?? 'Guia',
        'origin': _origin.text.trim(),
        'destination': _destination.text.trim(),
        'schedule': _schedule.text.trim(),
        'notes': _notes.text.trim(),
        'status': 'pendente',
        'createdAt': FieldValue.serverTimestamp(),
      });
      state.announce(
        'Pedido enviado para ${guideNames[_guideId]}. Você será avisado aqui '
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
    final state = AppState.instance;
    final uid = state.user!.uid;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.activeGuides,
      builder: (context, guidesSnap) {
        final list = _guidesFrom(guidesSnap.data, uid)
          ..sort(
            (a, b) =>
                (state.isTrustedGuide(a.id) ? 0 : 1) -
                (state.isTrustedGuide(b.id) ? 0 : 1),
          );
        final guides = {for (final g in list) g.id: g.name};
        if (_guideId != null && !guides.containsKey(_guideId)) _guideId = null;
        return Form(
          key: _formKey,
          child: PageBody(
            children: [
              _OpenRequests(uid: uid),
              const SectionTitle(
                'Novo pedido de acompanhamento',
                subtitle:
                    'Informe de onde para onde e quando precisa de apoio.',
              ),
              DropdownButtonFormField<String>(
                initialValue: _guideId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Guia',
                  prefixIcon: Icon(Icons.person_search_rounded),
                ),
                items: [
                  for (final g in list)
                    DropdownMenuItem(
                      value: g.id,
                      child: Text(
                        [
                          g.name,
                          if (state.isTrustedGuide(g.id)) '(de confiança)',
                          if (g.verified) '• verificado',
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
              const SizedBox(height: 12),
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
                onPressed: _sending || guides.isEmpty
                    ? null
                    : () => _send(guides),
                icon: const Icon(Icons.send_rounded),
                label: Text(
                  _sending ? 'Enviando...' : 'Enviar pedido de ajuda',
                ),
              ),
              if (guides.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Nenhum guia disponível no momento.'),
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
              for (final r in open) _OpenRequestCard(request: r),
            ],
          ),
        );
      },
    );
  }
}

class _OpenRequestCard extends StatelessWidget {
  const _OpenRequestCard({required this.request});

  final GuideRequest request;

  Future<void> _cancel(BuildContext context) async {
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accepted = request.accepted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: Card(
          color: accepted ? scheme.secondaryContainer : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      accepted
                          ? Icons.check_circle_rounded
                          : Icons.hourglass_top_rounded,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${request.guideName}: ${request.statusLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                RequestRoute(request),
                if (accepted) ...[
                  const SizedBox(height: 8),
                  _ShareLocationTile(request: request),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (accepted && request.guidePhone.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () => callPhone(request.guidePhone),
                        icon: const Icon(Icons.call_rounded),
                        label: const Text('Ligar para o guia'),
                      ),
                    OutlinedButton(
                      onPressed: () => _cancel(context),
                      child: const Text('Cancelar pedido'),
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

/// Liga e desliga o compartilhamento da posição com o guia.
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
              subtitle:
                  'Avalie quem acompanhou você e guarde quem é de confiança.',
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
                      Text(
                        '${r.guideName} • ${r.statusLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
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
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (r.canRate)
                            FilledButton.icon(
                              onPressed: () => _rate(context, r),
                              icon: const Icon(Icons.star_rounded),
                              label: const Text('Avaliar guia'),
                            ),
                          if (r.done && r.guideId.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => state.toggleTrustedGuide(
                                r.guideId,
                                r.guideName,
                              ),
                              icon: Icon(
                                state.isTrustedGuide(r.guideId)
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                              ),
                              label: Text(
                                state.isTrustedGuide(r.guideId)
                                    ? 'Guia de confiança'
                                    : 'Guardar como de confiança',
                              ),
                            ),
                        ],
                      ),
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
