import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/queries.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'login_screen.dart';

const _statusLabels = {
  'pendente': 'Aguardando resposta',
  'aceito': 'Aceito',
  'recusado': 'Recusado',
  'cancelado': 'Cancelado',
  'concluido': 'Concluído',
};

/// Rede de apoio: lista de guias voluntários, pedidos de acompanhamento e
/// cadastro de quem quer ajudar.
class GuidesScreen extends StatelessWidget {
  const GuidesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Guias e rede de apoio'),
          actions: const [ContrastButton()],
          bottom: const TabBar(
            labelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            tabs: [
              Tab(text: 'Guias', icon: Icon(Icons.groups_rounded)),
              Tab(text: 'Pedir ajuda', icon: Icon(Icons.front_hand_rounded)),
              Tab(
                text: 'Ser guia',
                icon: Icon(Icons.volunteer_activism_rounded),
              ),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: AppState.instance,
          builder: (context, _) {
            final state = AppState.instance;
            if (!state.firebaseReady || !state.isRegistered) {
              return const _LoginRequired();
            }
            return const TabBarView(
              children: [_GuidesList(), _RequestTab(), _VolunteerTab()],
            );
          },
        ),
      ),
    );
  }
}

class _LoginRequired extends StatelessWidget {
  const _LoginRequired();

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
          'Para sua segurança, pedidos de acompanhamento e o cadastro de guias '
          'voluntários exigem uma conta.',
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

class _GuidesList extends StatelessWidget {
  const _GuidesList();

  @override
  Widget build(BuildContext context) {
    final myUid = AppState.instance.user!.uid;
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
        final guides = snapshot.data!.docs;
        return PageBody(
          children: [
            const SectionTitle(
              'Guias voluntários disponíveis',
              subtitle:
                  'Moradores, acompanhantes e voluntários que se ofereceram '
                  'para ajudar em trajetos e travessias.',
            ),
            if (guides.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Ainda não há guias ativos. Convide alguém de confiança '
                    'para se cadastrar na aba "Ser guia".',
                  ),
                ),
              ),
            for (final doc in guides)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _GuideCard(
                  data: doc.data(),
                  isMe: doc.id == myUid,
                  onRequest: doc.id == myUid
                      ? null
                      : () {
                          _RequestTab.preselected.value = doc.id;
                          DefaultTabController.of(context).animateTo(1);
                        },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.data, required this.isMe, this.onRequest});

  final Map<String, dynamic> data;
  final bool isMe;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final name = data['name'] as String? ?? 'Guia';
    final initials = name
        .split(' ')
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final skills = (data['skills'] as List<dynamic>? ?? []).whereType<String>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GradientAvatar(
                  radius: 28,
                  child: Text(
                    initials,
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
                        isMe ? '$name (você)' : name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text('Região: ${data['region'] ?? 'não informada'}'),
                      Text('Horários: ${data['availability'] ?? 'a combinar'}'),
                    ],
                  ),
                ),
              ],
            ),
            if ((data['notes'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              Text(data['notes'] as String),
            ],
            if (skills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final s in skills) Chip(label: Text(s))],
              ),
            ],
            if (onRequest != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onRequest,
                child: const Text('Solicitar acompanhamento'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RequestTab extends StatefulWidget {
  const _RequestTab();

  /// Guia escolhido na lista, para já vir selecionado no formulário.
  static final preselected = ValueNotifier<String?>(null);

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
    _guideId = _RequestTab.preselected.value;
    _RequestTab.preselected.addListener(_onPreselect);
  }

  void _onPreselect() =>
      setState(() => _guideId = _RequestTab.preselected.value);

  @override
  void dispose() {
    _RequestTab.preselected.removeListener(_onPreselect);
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
    final uid = AppState.instance.user!.uid;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.activeGuides,
      builder: (context, guidesSnap) {
        final guides = <String, String>{
          for (final d in guidesSnap.data?.docs ?? const [])
            if (d.id != uid) d.id: d.data()['name'] as String? ?? 'Guia',
        };
        if (_guideId != null && !guides.containsKey(_guideId)) _guideId = null;
        return Form(
          key: _formKey,
          child: PageBody(
            children: [
              _MyRequests(uid: uid),
              const SizedBox(height: 16),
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
                  for (final e in guides.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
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

class _MyRequests extends StatelessWidget {
  const _MyRequests({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsByMe(uid),
      builder: (context, snapshot) {
        final docs = [...?snapshot.data?.docs]
          ..sort((a, b) {
            final ta = a.data()['createdAt'] as Timestamp?;
            final tb = b.data()['createdAt'] as Timestamp?;
            return (tb?.millisecondsSinceEpoch ?? 0).compareTo(
              ta?.millisecondsSinceEpoch ?? 0,
            );
          });
        final active = docs
            .where((d) => ['pendente', 'aceito'].contains(d.data()['status']))
            .toList();
        if (active.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Seus pedidos'),
            for (final doc in active) _RequestStatusCard(doc: doc),
          ],
        );
      },
    );
  }
}

class _RequestStatusCard extends StatelessWidget {
  const _RequestStatusCard({required this.doc});

  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  @override
  Widget build(BuildContext context) {
    final data = doc.data();
    final status = data['status'] as String? ?? 'pendente';
    final accepted = status == 'aceito';
    final scheme = Theme.of(context).colorScheme;
    final phone = (data['guidePhone'] as String?)?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: Card(
          color: accepted ? scheme.secondaryContainer : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                        '${data['guideName']}: ${_statusLabels[status]}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('${data['origin']} → ${data['destination']}'),
                Text('Quando: ${data['schedule']}'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (accepted && phone.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () =>
                            launchUrl(Uri(scheme: 'tel', path: phone)),
                        icon: const Icon(Icons.call_rounded),
                        label: const Text('Ligar para o guia'),
                      ),
                    OutlinedButton(
                      onPressed: () => doc.reference.update({
                        'status': 'cancelado',
                        'updatedAt': FieldValue.serverTimestamp(),
                      }),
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

class _VolunteerTab extends StatefulWidget {
  const _VolunteerTab();

  @override
  State<_VolunteerTab> createState() => _VolunteerTabState();
}

class _VolunteerTabState extends State<_VolunteerTab> {
  static const _skillOptions = [
    'Baixa visão / cegueira',
    'Cadeira de rodas',
    'Libras',
    'Pessoas idosas',
    'Travessias',
    'Transporte público',
  ];

  final _region = TextEditingController();
  final _availability = TextEditingController();
  final _notes = TextEditingController();
  List<String> _skills = [];
  var _active = false;
  var _loading = true;
  var _saving = false;

  DocumentReference<Map<String, dynamic>> get _doc => FirebaseFirestore.instance
      .collection('guides')
      .doc(AppState.instance.user!.uid);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = (await _doc.get()).data();
      if (data != null) {
        _region.text = data['region'] as String? ?? '';
        _availability.text = data['availability'] as String? ?? '';
        _notes.text = data['notes'] as String? ?? '';
        _skills = (data['skills'] as List<dynamic>? ?? [])
            .whereType<String>()
            .toList();
        _active = data['active'] as bool? ?? false;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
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
      await _doc.set({
        'name': state.displayName,
        'region': _region.text.trim(),
        'availability': _availability.text.trim(),
        'notes': _notes.text.trim(),
        'skills': _skills,
        'active': active,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      setState(() => _active = active);
      state.announce(
        active
            ? 'Perfil de guia voluntário ativo. Obrigado por ajudar!'
            : 'Perfil de guia pausado.',
      );
    } catch (_) {
      state.announce('Não foi possível salvar seu perfil de guia.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final uid = AppState.instance.user!.uid;
    return PageBody(
      children: [
        if (_active) _IncomingRequests(uid: uid),
        SectionTitle(
          'Quero ser guia voluntário',
          subtitle: _active
              ? 'Seu perfil está visível para quem precisa de apoio.'
              : 'Ajude pessoas da sua região em trajetos e travessias.',
        ),
        TextField(
          controller: _region,
          decoration: const InputDecoration(
            labelText: 'Região onde pode ajudar',
            hintText: 'Ex.: Pedreira, Umarizal e Centro',
            prefixIcon: Icon(Icons.map_rounded),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _availability,
          decoration: const InputDecoration(
            labelText: 'Disponibilidade',
            hintText: 'Ex.: segunda a sexta, 14h às 19h',
            prefixIcon: Icon(Icons.schedule_rounded),
          ),
        ),
        const SizedBox(height: 12),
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
          onPressed: _saving ? null : () => _save(active: true),
          icon: const Icon(Icons.volunteer_activism_rounded),
          label: Text(
            _active ? 'Atualizar perfil de guia' : 'Ativar perfil de guia',
          ),
        ),
        if (_active) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _saving ? null : () => _save(active: false),
            child: const Text('Pausar disponibilidade'),
          ),
        ],
      ],
    );
  }
}

class _IncomingRequests extends StatelessWidget {
  const _IncomingRequests({required this.uid});

  final String uid;

  Future<void> _set(
    DocumentReference<Map<String, dynamic>> ref,
    String status,
  ) async {
    final state = AppState.instance;
    try {
      await ref.update({
        'status': status,
        if (status == 'aceito') 'guidePhone': state.profile.phone,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      state.announce('Pedido ${_statusLabels[status]?.toLowerCase()}.');
    } catch (_) {
      state.announce('Não foi possível atualizar o pedido.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: AppQueries.instance.requestsForMe(uid),
      builder: (context, snapshot) {
        final docs = (snapshot.data?.docs ?? const [])
            .where((d) => ['pendente', 'aceito'].contains(d.data()['status']))
            .toList();
        if (docs.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Pedidos recebidos'),
              for (final doc in docs)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${doc.data()['requesterName']} • ${_statusLabels[doc.data()['status']]}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${doc.data()['origin']} → ${doc.data()['destination']}',
                        ),
                        Text('Quando: ${doc.data()['schedule']}'),
                        if ((doc.data()['requesterProfile'] as String?)
                                ?.isNotEmpty ==
                            true)
                          Text('Perfil: ${doc.data()['requesterProfile']}'),
                        if ((doc.data()['notes'] as String?)?.isNotEmpty ==
                            true)
                          Text('Obs.: ${doc.data()['notes']}'),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (doc.data()['status'] == 'pendente') ...[
                              FilledButton(
                                onPressed: () => _set(doc.reference, 'aceito'),
                                child: const Text('Aceitar'),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    _set(doc.reference, 'recusado'),
                                child: const Text('Recusar'),
                              ),
                            ] else ...[
                              if ((doc.data()['requesterPhone'] as String?)
                                      ?.isNotEmpty ==
                                  true)
                                FilledButton.icon(
                                  onPressed: () => launchUrl(
                                    Uri(
                                      scheme: 'tel',
                                      path:
                                          doc.data()['requesterPhone']
                                              as String,
                                    ),
                                  ),
                                  icon: const Icon(Icons.call_rounded),
                                  label: const Text('Ligar'),
                                ),
                              OutlinedButton(
                                onPressed: () =>
                                    _set(doc.reference, 'concluido'),
                                child: const Text('Marcar como concluído'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
