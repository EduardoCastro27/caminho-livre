import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../screens/account_details_screen.dart';
import '../services/moderation.dart';
import '../services/safety.dart';

/// Denúncia vista no portal.
class ReportItem {
  const ReportItem({
    required this.id,
    required this.targetId,
    required this.targetName,
    required this.reason,
    this.details = '',
    this.requestId = '',
    this.where = '',
    this.status = 'aberta',
    this.createdAt,
  });

  final String id;
  final String targetId;
  final String targetName;
  final String reason;
  final String details;
  final String requestId;
  final String where;
  final String status;
  final DateTime? createdAt;

  bool get open => status == 'aberta';

  static ReportItem fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final data = d.data();
    return ReportItem(
      id: d.id,
      targetId: data['targetId'] as String? ?? '',
      targetName: data['targetName'] as String? ?? 'Pessoa',
      reason: data['reason'] as String? ?? '',
      details: data['details'] as String? ?? '',
      requestId: data['requestId'] as String? ?? '',
      where: data['where'] as String? ?? '',
      status: data['status'] as String? ?? 'aberta',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Sinais de alerta de uma conta: denúncias recebidas e encerramentos.
class AccountSignals {
  AccountSignals(this.uid, this.name);

  final String uid;
  String name;
  int reports = 0;
  int openReports = 0;
  int cancels = 0;

  /// Acompanhamentos que a outra parte encerrou por segurança.
  int endedByOther = 0;

  int get score => reports * 3 + endedByOther * 2 + cancels;
}

/// Junta denúncias e pedidos por conta, das mais preocupantes às menos.
List<AccountSignals> accountSignals({
  required Iterable<ReportItem> reports,
  required Iterable<Map<String, dynamic>> requests,
}) {
  final byUid = <String, AccountSignals>{};
  AccountSignals of(String uid, String name) =>
      byUid.putIfAbsent(uid, () => AccountSignals(uid, name));
  for (final r in reports) {
    if (r.targetId.isEmpty) continue;
    final s = of(r.targetId, r.targetName)..reports += 1;
    if (r.open) s.openReports += 1;
  }
  for (final q in requests) {
    final status = q['status'];
    final requester = q['requesterId'] as String? ?? '';
    final guide = q['guideId'] as String? ?? '';
    if (status == 'cancelado' && requester.isNotEmpty) {
      of(requester, q['requesterName'] as String? ?? 'Pessoa').cancels += 1;
    }
    if (status == 'encerrado') {
      // Quem "sofreu" o encerramento é a outra parte.
      final byGuide = q['endedBy'] == 'guia';
      final other = byGuide ? requester : guide;
      final name = byGuide ? q['requesterName'] : q['guideName'];
      if (other.isNotEmpty) {
        of(other, name as String? ?? 'Pessoa').endedByOther += 1;
      }
    }
  }
  final list = byUid.values.where((s) => s.score >= 3).toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  return list;
}

/// Fila de denúncias com as medidas em degraus (advertência, suspensão,
/// banimento) e as contas com mais sinais de alerta.
class ReportsSection extends StatelessWidget {
  const ReportsSection({super.key});

  static final _db = FirebaseFirestore.instance;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
    String done,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível salvar. Confira se as regras novas foram '
            'publicadas.',
          ),
        ),
      );
    }
  }

  Future<void> _showHistory(BuildContext context, ReportItem r) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Alterações de nome e contatos: ${r.targetName}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: ChangeHistoryList(uid: r.targetId, limit: 50),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );

  Future<void> _showChat(BuildContext context, ReportItem r) async {
    var docs = const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    try {
      final snap = await _db
          .collection('guideRequests')
          .doc(r.requestId)
          .collection('messages')
          .orderBy('at')
          .limit(300)
          .get();
      docs = snap.docs;
    } catch (_) {}
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Conversa do pedido (${docs.length} mensagens)'),
        content: SizedBox(
          width: 560,
          child: docs.isEmpty
              ? const Text('Sem mensagens ou sem acesso.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in docs)
                      ListTile(
                        dense: true,
                        title: Text(d.data()['text'] as String? ?? ''),
                        subtitle: Text(
                          [
                            d.data()['from'] == r.targetId
                                ? r.targetName
                                : 'Outra parte',
                            if ((d.data()['flags'] as List?)?.isNotEmpty ==
                                true)
                              SafetyFilter.describe([
                                for (final f in d.data()['flags'] as List)
                                  ?SafetyFlag.byName(f as String?),
                              ]),
                          ].join(' • '),
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _db.collection('reports').limit(500).snapshots(),
          builder: (context, snap) {
            final all = (snap.data?.docs ?? const [])
                .map(ReportItem.fromDoc)
                .toList();
            final open = all.where((r) => r.open).toList()
              ..sort(
                (a, b) => (b.createdAt ?? DateTime(2100)).compareTo(
                  a.createdAt ?? DateTime(2100),
                ),
              );
            final countByTarget = <String, int>{};
            for (final r in all) {
              countByTarget.update(r.targetId, (v) => v + 1, ifAbsent: () => 1);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Denúncias',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  open.isEmpty
                      ? 'Nenhuma denúncia aberta.'
                      : '${open.length} ${open.length == 1 ? 'denúncia aberta' : 'denúncias abertas'}. '
                            'Medidas em degraus: advertência, suspensão de 7 '
                            'dias, banimento.',
                ),
                const SizedBox(height: 8),
                if (snap.hasError)
                  const Text('Não foi possível carregar as denúncias.'),
                for (final r in open) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${r.targetName} • ${r.reason}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          [
                            'Em: ${r.where}',
                            if (r.createdAt != null)
                              '${r.createdAt!.day}/${r.createdAt!.month}',
                            '${countByTarget[r.targetId] ?? 1} denúncia(s) '
                                'contra esta conta',
                          ].join(' • '),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (r.details.isNotEmpty) Text('"${r.details}"'),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (r.requestId.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _showChat(context, r),
                                icon: const Icon(Icons.forum_rounded),
                                label: const Text('Ver conversa'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => _showHistory(context, r),
                              icon: const Icon(Icons.history_rounded),
                              label: const Text('Histórico do perfil'),
                            ),
                            if (r.reason == photoReportReason)
                              FilledButton.tonalIcon(
                                onPressed: () => _run(
                                  context,
                                  () => Moderation.removePhoto(
                                    uid: r.targetId,
                                    requestId: r.requestId,
                                    reportId: r.id,
                                  ),
                                  'Foto removida e denúncia arquivada.',
                                ),
                                icon: const Icon(Icons.hide_image_rounded),
                                label: const Text('Remover a foto'),
                              ),
                            OutlinedButton(
                              onPressed: () => _run(
                                context,
                                () => Moderation.archive(r.id),
                                'Denúncia arquivada.',
                              ),
                              child: const Text('Arquivar'),
                            ),
                            OutlinedButton(
                              onPressed: () => _run(
                                context,
                                () => Moderation.apply(
                                  uid: r.targetId,
                                  status: 'advertencia',
                                  reason: r.reason,
                                  reportId: r.id,
                                ),
                                'Advertência registrada.',
                              ),
                              child: const Text('Advertir'),
                            ),
                            FilledButton.tonal(
                              onPressed: () => _run(
                                context,
                                () => Moderation.apply(
                                  uid: r.targetId,
                                  status: 'suspenso',
                                  reason: r.reason,
                                  reportId: r.id,
                                ),
                                'Conta suspensa por 7 dias.',
                              ),
                              child: const Text('Suspender 7 dias'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: theme.colorScheme.error,
                                foregroundColor: theme.colorScheme.onError,
                              ),
                              onPressed: () => _run(
                                context,
                                () => Moderation.apply(
                                  uid: r.targetId,
                                  status: 'banido',
                                  reason: r.reason,
                                  reportId: r.id,
                                ),
                                'Conta banida.',
                              ),
                              child: const Text('Banir'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _Signals(reports: all),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Contas com mais denúncias, cancelamentos e encerramentos por segurança.
class _Signals extends StatelessWidget {
  const _Signals({required this.reports});

  final List<ReportItem> reports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance
          .collection('guideRequests')
          .where('status', whereIn: ['cancelado', 'encerrado'])
          .limit(500)
          .get(),
      builder: (context, snap) {
        final list = accountSignals(
          reports: reports,
          requests: (snap.data?.docs ?? const []).map((d) => d.data()),
        );
        return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            'Contas com sinais de alerta (${list.length})',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: const Text(
            'Denúncias, cancelamentos e acompanhamentos encerrados pela outra '
            'parte.',
          ),
          children: [
            if (list.isEmpty)
              const ListTile(
                title: Text('Nenhuma conta com sinais de alerta.'),
              ),
            for (final s in list.take(30))
              ListTile(
                title: Text(s.name),
                subtitle: Text(
                  '${s.reports} denúncia(s) (${s.openReports} aberta(s)) • '
                  '${s.cancels} cancelamento(s) • ${s.endedByOther} '
                  'encerrado(s) pela outra parte',
                  style: theme.textTheme.bodySmall,
                ),
                trailing: TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await Moderation.lift(s.uid);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Medida retirada de ${s.name}.'),
                        ),
                      );
                    } catch (_) {
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Não foi possível.')),
                      );
                    }
                  },
                  child: const Text('Retirar medida'),
                ),
              ),
          ],
        );
      },
    );
  }
}
