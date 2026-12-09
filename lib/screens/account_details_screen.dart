import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/profile_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Nome, nome social, telefone e e-mail. Cada troca pede a senha, respeita
/// um intervalo mínimo e fica no histórico da conta.
class AccountDetailsScreen extends StatefulWidget {
  const AccountDetailsScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const AccountDetailsScreen()));

  @override
  State<AccountDetailsScreen> createState() => _AccountDetailsScreenState();
}

class _AccountDetailsScreenState extends State<AccountDetailsScreen> {
  final _name = TextEditingController();
  final _nickname = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  AccountInfo? _info;
  var _verifiedGuide = false;
  String? _busy;

  String get _uid => AppState.instance.user!.uid;

  @override
  void initState() {
    super.initState();
    final state = AppState.instance;
    _name.text = state.profile.name.isEmpty
        ? state.displayName
        : state.profile.name;
    _nickname.text = state.profile.nickname;
    _phone.text = state.profile.phone;
    _email.text = state.user?.email ?? '';
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await ProfileService.account(_uid);
      final guide = await FirebaseFirestore.instance
          .collection('guides')
          .doc(_uid)
          .get();
      if (!mounted) return;
      setState(() {
        _info = info;
        _verifiedGuide = guide.data()?['verified'] == true;
        if (info.name.isNotEmpty) _name.text = info.name;
        _nickname.text = info.nickname;
        if (info.phone.isNotEmpty) _phone.text = info.phone;
      });
    } catch (_) {
      if (mounted) setState(() => _info = const AccountInfo());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _nickname.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  DateTime? get _nextName => ProfileLimits.nextChange(
    _info?.nameChangedAt,
    ProfileLimits.nameDays,
    DateTime.now(),
  );

  DateTime? get _nextPhone => ProfileLimits.nextChange(
    _info?.phoneChangedAt,
    ProfileLimits.phoneDays,
    DateTime.now(),
  );

  Future<String?> _askPassword(String what) => showDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(what: what),
  );

  /// Pede a senha, confere e roda [action]. Mostra o erro em palavras.
  Future<void> _run(
    String key,
    String what,
    Future<void> Function() action,
    String done,
  ) async {
    final state = AppState.instance;
    final password = await _askPassword(what);
    if (password == null || !mounted) return;
    setState(() => _busy = key);
    try {
      await ProfileService.reauthenticate(password);
      await action();
      state.announce(done, assistive: !state.isGuideMode);
      await _load();
    } on FirebaseAuthException catch (e) {
      state.announce(switch (e.code) {
        'wrong-password' || 'invalid-credential' => 'Senha incorreta.',
        'too-many-requests' => 'Muitas tentativas. Tente mais tarde.',
        'email-already-in-use' => 'Esse e-mail já é usado em outra conta.',
        'invalid-email' => 'Esse e-mail não parece válido.',
        _ => 'Não foi possível salvar agora. Tente de novo.',
      }, assistive: !state.isGuideMode);
    } on FirebaseException catch (e) {
      state.announce(
        e.code == 'permission-denied'
            ? 'A conta não aceitou a troca agora. Confira o prazo entre '
                  'trocas e tente de novo depois.'
            : 'Não foi possível salvar agora. Verifique a conexão.',
        assistive: !state.isGuideMode,
      );
    } catch (_) {
      state.announce(
        'Não foi possível salvar agora. Verifique a conexão.',
        assistive: !state.isGuideMode,
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _saveName({required bool real}) async {
    final state = AppState.instance;
    final controller = real ? _name : _nickname;
    final next = controller.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final old = real
        ? (_info?.name ?? state.profile.name)
        : (_info?.nickname ?? '');
    if (real && next.length < 3) {
      state.announce('Digite o nome completo.', assistive: !state.isGuideMode);
      return;
    }
    if (next == old) return;
    if (real && _verifiedGuide) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trocar o nome do documento?'),
          content: const Text(
            'Seu perfil de guia perde o selo de verificado e fica '
            'indisponível até a equipe conferir um documento com o nome novo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Trocar e verificar de novo'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    final nickname = real ? state.profile.nickname : next;
    final name = real ? next : state.profile.name;
    final public = nickname.trim().isNotEmpty ? nickname.trim() : name;
    await _run(
      real ? 'name' : 'nickname',
      real ? 'o nome' : 'o nome social',
      () async {
        await ProfileService.changeName(
          uid: _uid,
          real: real,
          oldValue: old,
          newValue: next,
          publicName: public,
        );
        state.applyIdentity(
          name: real ? next : null,
          nickname: real ? null : next,
        );
      },
      real ? 'Nome atualizado.' : 'Nome social atualizado.',
    );
  }

  Future<void> _savePhone() async {
    final state = AppState.instance;
    final next = _phone.text.trim();
    final old = _info?.phone ?? state.profile.phone;
    if (next == old) return;
    if (next.replaceAll(RegExp(r'\D'), '').length < 10) {
      state.announce(
        'Digite o telefone com DDD.',
        assistive: !state.isGuideMode,
      );
      return;
    }
    await _run('phone', 'o telefone', () async {
      await ProfileService.changePhone(
        uid: _uid,
        oldValue: old,
        newValue: next,
      );
      state.applyIdentity(phone: next);
    }, 'Telefone atualizado.');
  }

  Future<void> _saveEmail() async {
    final state = AppState.instance;
    final next = _email.text.trim();
    final old = state.user?.email ?? '';
    if (next.toLowerCase() == old.toLowerCase()) return;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(next)) {
      state.announce(
        'Esse e-mail não parece válido.',
        assistive: !state.isGuideMode,
      );
      return;
    }
    await _run(
      'email',
      'o e-mail',
      () =>
          ProfileService.changeEmail(uid: _uid, oldValue: old, newValue: next),
      'Enviamos um link para $next. A troca só vale depois que você abrir o '
          'link. O e-mail antigo recebe um aviso para desfazer, se não foi '
          'você.',
    );
  }

  Widget _section({
    required String id,
    required String title,
    required String help,
    required TextEditingController controller,
    required VoidCallback onSave,
    TextInputType? keyboard,
    List<String>? autofill,
    DateTime? waitUntil,
    int? maxLength,
  }) {
    final blocked = waitUntil != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: controller,
              enabled: !blocked && _busy == null,
              keyboardType: keyboard,
              autofillHints: autofill,
              maxLength: maxLength,
              decoration: InputDecoration(
                labelText: title,
                helperText: help,
                helperMaxLines: 4,
              ),
            ),
            const SizedBox(height: 8),
            if (blocked)
              Text(
                'Próxima troca a partir de ${_date(waitUntil)}.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              )
            else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: _busy == null ? onSave : null,
                  icon: _busy == id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_rounded),
                  label: const Text('Salvar'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_info == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nome e contatos')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Nome e contatos')),
      body: PageBody(
        children: [
          const Text(
            'Para proteger sua conta, cada troca pede sua senha e fica '
            'registrada. Nome e nome social mudam no máximo uma vez a cada '
            '${ProfileLimits.nameDays} dias; o telefone, a cada '
            '${ProfileLimits.phoneDays} dias.',
          ),
          const SizedBox(height: 16),
          _section(
            id: 'name',
            title: 'Nome completo',
            help: _verifiedGuide
                ? 'Igual ao do documento. Trocar pede nova verificação.'
                : 'A equipe vê este nome. Se você usar nome social, os outros '
                      'veem só o nome social.',
            controller: _name,
            onSave: () => _saveName(real: true),
            autofill: const [AutofillHints.name],
            waitUntil: _nextName,
            maxLength: 80,
          ),
          _section(
            id: 'nickname',
            title: 'Nome social ou apelido (opcional)',
            help:
                'É o nome que guias e pessoas acompanhadas veem. Deixe vazio '
                'para mostrar o nome completo.',
            controller: _nickname,
            onSave: () => _saveName(real: false),
            waitUntil: _nextName,
            maxLength: 40,
          ),
          _section(
            id: 'phone',
            title: 'Telefone com DDD',
            help:
                'Vai para a outra pessoa só depois do encontro confirmado '
                'pelo código.',
            controller: _phone,
            onSave: _savePhone,
            keyboard: TextInputType.phone,
            autofill: const [AutofillHints.telephoneNumber],
            waitUntil: _nextPhone,
            maxLength: 20,
          ),
          _section(
            id: 'email',
            title: 'E-mail',
            help:
                'Enviamos um link para o e-mail novo; a troca só vale '
                'depois do clique.',
            controller: _email,
            onSave: _saveEmail,
            keyboard: TextInputType.emailAddress,
            autofill: const [AutofillHints.email],
          ),
          const SizedBox(height: 16),
          const SectionTitle(
            'Alterações recentes',
            subtitle:
                'Se aparecer algo que você não fez, troque a senha em '
                '"Esqueci a senha" e avise a equipe.',
          ),
          ChangeHistoryList(uid: _uid),
        ],
      ),
    );
  }
}

/// Histórico de alterações da conta (só a pessoa e a equipe veem).
class ChangeHistoryList extends StatelessWidget {
  const ChangeHistoryList({super.key, required this.uid, this.limit = 20});

  final String uid;
  final int limit;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ChangeEntry>>(
      stream: ProfileService.history(uid, limit: limit),
      builder: (context, snap) {
        if (snap.hasError) {
          return const Card(
            child: ListTile(title: Text('Não foi possível carregar.')),
          );
        }
        final list = snap.data;
        if (list == null) return const LinearProgressIndicator();
        if (list.isEmpty) {
          return const Card(
            child: ListTile(title: Text('Nenhuma alteração registrada.')),
          );
        }
        return Card(
          child: Column(
            children: [
              for (final e in list)
                ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: Text(e.description),
                  subtitle: e.at == null
                      ? null
                      : Text('${_date(e.at!)}/${e.at!.year}'),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Aviso no perfil quando o nome ou um contato mudou nos últimos 7 dias,
/// para a pessoa perceber trocas que não fez.
class RecentChangesNotice extends StatelessWidget {
  const RecentChangesNotice({super.key, required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<List<ChangeEntry>>(
      stream: ProfileService.history(uid, limit: 5),
      builder: (context, snap) {
        final since = DateTime.now().subtract(const Duration(days: 7));
        final recent = (snap.data ?? const <ChangeEntry>[])
            .where((e) => e.at == null || e.at!.isAfter(since))
            .toList();
        if (recent.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            color: scheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.manage_history_rounded),
              title: Text(
                recent.length == 1
                    ? 'Seu ${recent.first.field} mudou nos últimos dias'
                    : 'Seu nome ou contatos mudaram nos últimos dias',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Se não foi você, troque a senha e avise a equipe.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => AccountDetailsScreen.open(context),
            ),
          ),
        );
      },
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.what});

  final String what;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _ok() {
    if (_password.text.isEmpty) return;
    Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Confirme para trocar ${widget.what}'),
    content: TextField(
      controller: _password,
      obscureText: true,
      autofocus: true,
      autofillHints: const [AutofillHints.password],
      decoration: const InputDecoration(labelText: 'Sua senha'),
      onSubmitted: (_) => _ok(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _ok, child: const Text('Confirmar')),
    ],
  );
}
