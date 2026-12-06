import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../services/guide_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guide_widgets.dart';
import 'follow_person_screen.dart';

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

/// Pedidos recebidos que ainda pedem ação do guia.
int pendingForGuide(QuerySnapshot<Map<String, dynamic>>? snap) =>
    (snap?.docs ?? const [])
        .where((d) => d.data()['status'] == 'pendente')
        .length;

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({required this.guide});

  final GuideInfo? guide;

  Future<void> _respond(GuideRequest r, String status) async {
    final state = AppState.instance;
    try {
      await GuideService.respond(r, status, guidePhone: state.profile.phone);
      state.announce(switch (status) {
        'aceito' =>
          'Pedido de ${r.requesterName} aceito. Combine os detalhes pelo '
              'telefone.',
        'recusado' => 'Pedido recusado.',
        _ => 'Acompanhamento concluído. Obrigado por ajudar!',
      }, assistive: false);
    } catch (_) {
      state.announce('Não foi possível atualizar o pedido.', assistive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.user!.uid;
    final available = guide?.active ?? false;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsForMe(uid),
      builder: (context, snapshot) {
        if (!snapshot.hasData && !snapshot.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = GuideRequest.sorted(
          (snapshot.data?.docs ?? const []).map(GuideRequest.fromDoc),
        );
        final active = all.where((r) => r.accepted).toList();
        final pending = all.where((r) => r.status == 'pendente').toList();
        return PageBody(
          children: [
            _AvailabilityBanner(guide: guide),
            if (active.isNotEmpty) ...[
              const SectionTitle('Acompanhando agora'),
              for (final r in active)
                _RequestCard(
                  request: r,
                  actions: [
                    FilledButton.icon(
                      onPressed: () => FollowPersonScreen.open(context, r),
                      icon: const Icon(Icons.share_location_rounded),
                      label: const Text('Acompanhar trajeto'),
                    ),
                    if (r.requesterPhone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => callPhone(r.requesterPhone),
                        icon: const Icon(Icons.call_rounded),
                        label: const Text('Ligar'),
                      ),
                    OutlinedButton(
                      onPressed: () => _respond(r, 'concluido'),
                      child: const Text('Concluir'),
                    ),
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
                actions: [
                  FilledButton(
                    onPressed: () => _respond(r, 'aceito'),
                    child: const Text('Aceitar'),
                  ),
                  OutlinedButton(
                    onPressed: () => _respond(r, 'recusado'),
                    child: const Text('Recusar'),
                  ),
                ],
              ),
          ],
        );
      },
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
                : on
                ? 'Região: ${guide!.region}'
                : 'Seu perfil não aparece para quem pede ajuda.',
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
  const _RequestCard({required this.request, required this.actions});

  final GuideRequest request;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final r = request;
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
                Text(
                  '${r.requesterName} • ${r.statusLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                RequestRoute(r),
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
  var _saving = false;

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
            'name': state.displayName,
            'region': _region.text.trim(),
            'availability': _availability.text.trim(),
            'notes': _notes.text.trim(),
            'skills': _skills,
            'active': active,
            if (widget.guide == null) 'since': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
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
    return PageBody(
      children: [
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
                  : 'Ligue quando puder receber pedidos.',
            ),
            value: active,
            onChanged: _saving ? null : (v) => _save(active: v),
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
              : () => _save(active: active || widget.guide == null),
          icon: const Icon(Icons.save_rounded),
          label: Text(
            widget.guide == null
                ? 'Salvar e ficar disponível'
                : 'Salvar região e horários',
          ),
        ),
      ],
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.guide});

  final GuideInfo? guide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uid = AppState.instance.user!.uid;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsForMe(uid),
      builder: (context, snapshot) {
        if (!snapshot.hasData && !snapshot.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = GuideRequest.sorted(
          (snapshot.data?.docs ?? const []).map(GuideRequest.fromDoc),
        );
        final past = all.where((r) => !r.open).toList();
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
                        'A equipe do Caminho Livre confere os perfis de guia. '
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
