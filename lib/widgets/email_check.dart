import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/guide_service.dart';
import '../state/app_state.dart';

/// Confirmação do e-mail da conta (gratuita, pelo próprio Firebase). Os
/// guias veem quem pede ajuda com o e-mail confirmado.
class EmailCheckTile extends StatefulWidget {
  const EmailCheckTile({super.key});

  @override
  State<EmailCheckTile> createState() => _EmailCheckTileState();
}

class _EmailCheckTileState extends State<EmailCheckTile> {
  var _sent = false;
  var _busy = false;

  User? get _user => FirebaseAuth.instance.currentUser;

  Future<void> _send() async {
    final state = AppState.instance;
    setState(() => _busy = true);
    try {
      await _user?.sendEmailVerification();
      _sent = true;
      state.announce(
        'Enviamos um link para o seu e-mail. Abra o link e depois toque em '
        '"Já confirmei".',
        assistive: !state.isGuideMode,
      );
    } catch (_) {
      state.announce(
        'Não foi possível enviar agora. Tente em alguns minutos.',
        assistive: !state.isGuideMode,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final state = AppState.instance;
    setState(() => _busy = true);
    try {
      await _user?.reload();
      // Renova o token para as regras verem `email_verified`.
      await _user?.getIdToken(true);
      final ok = FirebaseAuth.instance.currentUser?.emailVerified ?? false;
      if (ok) await People.syncEmail(_user!.uid, true);
      state.announce(
        ok
            ? 'E-mail confirmado. Obrigado!'
            : 'Ainda não aparece como confirmado. Abra o link do e-mail.',
        assistive: !state.isGuideMode,
      );
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null || user.isAnonymous || user.email == null) {
      return const SizedBox.shrink();
    }
    if (user.emailVerified) {
      return const ListTile(
        minTileHeight: 64,
        leading: Icon(Icons.mark_email_read_rounded),
        title: Text('E-mail confirmado'),
      );
    }
    return ListTile(
      minTileHeight: 64,
      leading: const Icon(Icons.mark_email_unread_rounded),
      title: const Text('Confirmar e-mail'),
      subtitle: Text(
        _sent
            ? 'Abra o link que enviamos e toque em "Já confirmei".'
            : 'Ajuda os guias a confiar no seu pedido.',
      ),
      trailing: _busy
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          : TextButton(
              onPressed: _sent ? _check : _send,
              child: Text(_sent ? 'Já confirmei' : 'Enviar link'),
            ),
    );
  }
}
