import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/community.dart';
import '../models/indicator.dart';
import '../services/geo.dart';
import '../services/nearby_service.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Escolha grande entre laranja (atenção) e vermelho (inacessível).
class LevelPicker extends StatelessWidget {
  const LevelPicker({super.key, required this.value, required this.onChanged});

  final IndicatorLevel value;
  final ValueChanged<IndicatorLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    // IntrinsicHeight deixa os dois botões com a mesma altura dentro de listas.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final level in const [
            IndicatorLevel.caution,
            IndicatorLevel.blocked,
          ]) ...[
            Expanded(child: _LevelOption(level, value == level, onChanged)),
            if (level == IndicatorLevel.caution) const SizedBox(width: 10),
          ],
        ],
      ),
    );
  }
}

class _LevelOption extends StatelessWidget {
  const _LevelOption(this.level, this.selected, this.onChanged);

  final IndicatorLevel level;
  final bool selected;
  final ValueChanged<IndicatorLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? level.onColor(context) : level.onContainer(context);
    final description = level == IndicatorLevel.caution
        ? 'Dá para passar com cuidado'
        : 'Não dá para passar';
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      label: '${level.colorName}, ${level.label}. $description',
      excludeSemantics: true,
      child: Material(
        color: selected ? level.color(context) : level.container(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: level.color(context),
            width: selected ? 4 : 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => onChanged(level),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? Icons.check_circle_rounded : level.icon,
                    size: 32,
                    color: fg,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${level.colorName} • ${level.label}',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w900, color: fg),
                  ),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mostra o aviso de privacidade antes da primeira gravação ou marcação.
/// Devolve `true` se a pessoa aceitou seguir.
Future<bool> ensureRecordingPrivacy(
  BuildContext context, {
  bool force = false,
}) async {
  final state = AppState.instance;
  if (state.recordingPrivacySeen && !force) return true;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.privacy_tip_rounded, size: 36),
      title: const Text('Sua localização e sua privacidade'),
      content: const SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _PrivacyItem(
              Icons.fiber_manual_record_rounded,
              'Usamos sua localização somente enquanto a gravação está ativa. '
              'Ao pausar, cancelar ou finalizar, ela deixa de ser registrada.',
            ),
            _PrivacyItem(
              Icons.share_location_rounded,
              'Só o trecho ou ponto que você enviar entra no mapa '
              'colaborativo, sem o seu nome.',
            ),
            _PrivacyItem(
              Icons.history_toggle_off_rounded,
              'O caminho que você fez antes e depois não é guardado nem '
              'compartilhado.',
            ),
            _PrivacyItem(
              Icons.delete_outline_rounded,
              'Você revisa tudo antes de enviar e pode cancelar a qualquer '
              'momento.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Agora não'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Entendi, continuar'),
        ),
      ],
    ),
  );
  if (ok == true) state.markRecordingPrivacySeen();
  return ok == true;
}

class _PrivacyItem extends StatelessWidget {
  const _PrivacyItem(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Data da última atualização/confirmação e aviso de "possivelmente
/// desatualizado".
class FreshnessInfo extends StatelessWidget {
  const FreshnessInfo({super.key, required this.record});

  final CommunityRecord record;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final f = record.freshness;
    final last = f.lastActivity;
    final confirmed =
        f.lastConfirmedAt != null && f.lastConfirmedAt == f.lastActivity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (last != null)
          Row(
            children: [
              Icon(
                confirmed ? Icons.verified_rounded : Icons.event_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${confirmed ? 'Confirmado' : 'Atualizado'} em '
                  '${formatDate(last)}'
                  '${switch (f.confirmCount) {
                    0 => '',
                    1 => ' • 1 pessoa confirmou',
                    final n => ' • $n pessoas confirmaram',
                  }}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        if (record.possiblyOutdated)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outline),
              ),
              child: Row(
                children: [
                  Icon(Icons.update_rounded, size: 20, color: scheme.onSurface),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f.contested
                          ? 'Possivelmente desatualizado: alguém contestou '
                                'este registro.'
                          : 'Possivelmente desatualizado: sem confirmação '
                                'recente.',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (record.awaitingReview)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Novo registro da comunidade, aguardando validação.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          )
        else if (record.validated)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(
                  Icons.verified_user_rounded,
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Validado pela equipe do Caminho Livre.',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Botões "Ainda está assim" / "Não está mais assim" para validar um registro.
class ValidationButtons extends StatelessWidget {
  const ValidationButtons({super.key, required this.record});

  final CommunityRecord record;

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection(record.collection).doc(record.id);

  Future<void> _vote(String type) => submitValidation(record, type);

  @override
  Widget build(BuildContext context) {
    final uid = AppState.instance.user?.uid;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: uid == null
          ? null
          : _doc.collection('feedback').doc(uid).snapshots(),
      builder: (context, snap) {
        final myVote = snap.data?.data()?['type'] as String?;
        return _VoteRow(myVote: myVote, onVote: _vote);
      },
    );
  }
}

/// Envia "Ainda existe" (`confirmar`) ou "Foi resolvido" (`contestar`).
/// Devolve `true` quando a resposta foi registrada.
Future<bool> submitValidation(CommunityRecord record, String type) async {
  final state = AppState.instance;
  if (!state.isRegistered) {
    state.announce('Entre na sua conta para confirmar ou contestar.');
    return false;
  }
  final doc = FirebaseFirestore.instance
      .collection(record.collection)
      .doc(record.id);
  try {
    final mine = doc.collection('feedback').doc(state.user!.uid);
    // Voto anterior: trocar de opinião move a contagem, repetir não soma.
    final previous = (await mine.get()).data()?['type'] as String?;
    final batch = FirebaseFirestore.instance.batch()
      ..set(mine, {'type': type, 'createdAt': FieldValue.serverTimestamp()})
      ..update(doc, {
        type == 'confirmar' ? 'lastConfirmedAt' : 'lastContestedAt':
            FieldValue.serverTimestamp(),
        ...voteCounterChanges(previous: previous, next: type),
      });
    await batch.commit();
    state.markAnswered('${record.collection}/${record.id}');
    state.announce(
      type == 'confirmar'
          ? 'Obrigado! Confirmamos que o problema ainda existe.'
          : 'Obrigado! O registro foi marcado como possivelmente '
                'resolvido para a comunidade conferir.',
    );
    return true;
  } catch (_) {
    state.announce('Não foi possível registrar sua resposta.');
    return false;
  }
}

class _VoteRow extends StatelessWidget {
  const _VoteRow({required this.myVote, required this.onVote});

  final String? myVote;
  final ValueChanged<String> onVote;

  @override
  Widget build(BuildContext context) {
    Widget button(String type, String label, IconData on, IconData off) {
      final active = myVote == type;
      final child = Text(label, textAlign: TextAlign.center);
      return Expanded(
        child: active
            ? FilledButton.icon(
                onPressed: () => onVote(type),
                icon: Icon(on),
                label: child,
              )
            : OutlinedButton.icon(
                onPressed: () => onVote(type),
                icon: Icon(off),
                label: child,
              ),
      );
    }

    return Row(
      children: [
        button(
          'confirmar',
          'Ainda existe',
          Icons.report_rounded,
          Icons.report_outlined,
        ),
        const SizedBox(width: 8),
        button(
          'contestar',
          'Foi resolvido',
          Icons.check_circle_rounded,
          Icons.check_circle_outline_rounded,
        ),
      ],
    );
  }
}

/// Pergunta rápida e única ("Esse problema ainda existe?") sobre um registro
/// próximo. Some depois da resposta ou de "Agora não".
class ValidationPrompt extends StatelessWidget {
  const ValidationPrompt({
    super.key,
    required this.record,
    required this.title,
    required this.level,
    required this.distanceLabel,
  });

  final CommunityRecord record;
  final String title;
  final IndicatorLevel level;
  final String distanceLabel;

  String get _key => '${record.collection}/${record.id}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        elevation: 6,
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(level.icon, color: level.color(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Esse problema ainda existe?',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Agora não',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => AppState.instance.snoozeValidation(_key),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '$title • $distanceLabel',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _VoteRow(
                  myVote: null,
                  onVote: (type) => submitValidation(record, type),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Abre a foto anexada a um registro (guardada em `.../photo/main`).
class RecordPhotoButton extends StatelessWidget {
  const RecordPhotoButton({super.key, required this.record});

  final CommunityRecord record;

  Future<void> _open(BuildContext context) async {
    final ref = FirebaseFirestore.instance
        .collection(record.collection)
        .doc(record.id)
        .collection('photo')
        .doc('main');
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: ref.get(),
          builder: (context, snap) {
            final blob = snap.data?.data()?['image'];
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (snap.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (blob is Blob)
                  Semantics(
                    image: true,
                    label:
                        'Foto enviada pela comunidade: '
                        '${record.conditionsLabel}',
                    child: Image.memory(blob.bytes, fit: BoxFit.contain),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('A foto não está disponível.'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Fechar'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!record.hasPhoto) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => _open(context),
      icon: const Icon(Icons.photo_rounded),
      label: const Text('Ver foto'),
      style: TextButton.styleFrom(minimumSize: const Size(48, kTouchTarget)),
    );
  }
}

/// Opções de raio de cobertura (500 m a 5 km).
class RadiusPicker extends StatelessWidget {
  const RadiusPicker({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => ChoiceWrap(
        options: [
          for (final r in NearbyService.radiusOptions)
            r == NearbyService.defaultRadius
                ? '${NearbyService.radiusLabel(r)} (padrão)'
                : NearbyService.radiusLabel(r),
        ],
        isSelected: (o) =>
            o.startsWith(NearbyService.radiusLabel(state.alertRadius)),
        onTap: (o) {
          for (final r in NearbyService.radiusOptions) {
            if (o.startsWith(NearbyService.radiusLabel(r))) {
              state.setAlertRadius(r);
            }
          }
        },
      ),
    );
  }
}

/// O que a pessoa decidiu ao ver registros parecidos no mesmo lugar.
enum DuplicateChoice { confirmedExisting, isNew, cancel }

/// Pergunta se o problema já está registrado. Quando é o mesmo, confirma o
/// existente (conta como "Ainda existe") em vez de criar um duplicado.
Future<DuplicateChoice> askAboutDuplicates(
  BuildContext context,
  List<NearbyItem> items,
) async {
  if (items.isEmpty) return DuplicateChoice.isNew;
  AppState.instance.announce(
    items.length == 1
        ? 'Já existe um registro aqui. Veja se é o mesmo problema.'
        : 'Já existem registros aqui. Veja se algum é o mesmo problema.',
  );
  final choice = await showModalBottomSheet<DuplicateChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _DuplicatesSheet(items: items),
  );
  return choice ?? DuplicateChoice.cancel;
}

class _DuplicatesSheet extends StatefulWidget {
  const _DuplicatesSheet({required this.items});

  final List<NearbyItem> items;

  @override
  State<_DuplicatesSheet> createState() => _DuplicatesSheetState();
}

class _DuplicatesSheetState extends State<_DuplicatesSheet> {
  var _busy = false;

  Future<void> _confirm(NearbyItem item) async {
    setState(() => _busy = true);
    final ok = await submitValidation(item.record, 'confirmar');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(DuplicateChoice.confirmedExisting);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Já existe um registro aqui',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Se for o mesmo problema, confirme o registro existente. Assim '
              'o mapa fica mais confiável e sem repetições.',
            ),
            const SizedBox(height: 14),
            for (final item in widget.items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IndicatorBadge(level: item.level, label: item.kind),
                          Text(
                            'a ${Geo.formatDistance(item.distance)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (item.address.isNotEmpty) Text(item.address),
                      FreshnessInfo(record: item.record),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _confirm(item),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('É este: confirmar que ainda existe'),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pop(DuplicateChoice.isNew),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Não, é outro problema'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pop(DuplicateChoice.cancel),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mudanças em `confirmCount`/`contestCount` ao votar. As regras do Firestore
/// conferem exatamente a mesma conta.
Map<String, FieldValue> voteCounterChanges({
  required String? previous,
  required String next,
}) {
  if (previous == next) return const {};
  String field(String type) =>
      type == 'confirmar' ? 'confirmCount' : 'contestCount';
  return {
    field(next): FieldValue.increment(1),
    if (previous != null) field(previous): FieldValue.increment(-1),
  };
}
