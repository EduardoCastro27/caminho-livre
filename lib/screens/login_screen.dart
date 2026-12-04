import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../widgets/common.dart';
import 'register_basic_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _loading = false;
  var _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!AppState.instance.firebaseReady) {
      showMessage(context, 'Serviço de contas indisponível no momento.');
      return;
    }
    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      AppState.instance.announce(
        'Bem-vindo de volta. Suas preferências foram carregadas.',
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) showMessage(context, authMessage(e.code));
    } catch (_) {
      if (mounted) showMessage(context, 'Não foi possível entrar agora.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      showMessage(
        context,
        'Digite seu e-mail para receber o link de nova senha.',
      );
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        showMessage(context, 'Enviamos um link de redefinição para $email.');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) showMessage(context, authMessage(e.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        actions: const [ContrastButton()],
      ),
      body: Form(
        key: _formKey,
        child: PageBody(
          maxWidth: 520,
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
          children: [
            const Align(alignment: Alignment.centerLeft, child: BrandTitle()),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                'Entrar na sua conta',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Acesse suas rotas personalizadas e preferências de acessibilidade.',
            ),
            const SizedBox(height: 28),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'E-mail',
                prefixIcon: Icon(Icons.mail_outline_rounded),
              ),
              validator: (v) => v == null || !v.contains('@')
                  ? 'Informe um e-mail válido.'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Senha',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Mostrar senha' : 'Ocultar senha',
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => v == null || v.length < 6
                  ? 'A senha tem pelo menos 6 caracteres.'
                  : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _loading ? null : _forgot,
                child: const Text('Esqueci minha senha'),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _loading ? null : _submit,
              child: Text(_loading ? 'Entrando...' : 'Entrar no Caminho Livre'),
            ),
            const SizedBox(height: 32),
            const Divider(),
            const SizedBox(height: 16),
            const Text('Ainda não tem conta?', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => const RegisterBasicScreen(),
                ),
              ),
              child: const Text('Criar conta gratuita'),
            ),
          ],
        ),
      ),
    );
  }
}

String authMessage(String code) => switch (code) {
  'email-already-in-use' => 'Este e-mail já possui uma conta. Tente entrar.',
  'invalid-credential' ||
  'wrong-password' ||
  'user-not-found' => 'E-mail ou senha inválidos.',
  'invalid-email' => 'Informe um e-mail válido.',
  'weak-password' => 'Escolha uma senha mais forte (mínimo de 6 caracteres).',
  'too-many-requests' => 'Muitas tentativas. Aguarde alguns minutos.',
  'network-request-failed' => 'Sem conexão com a internet.',
  _ => 'Não foi possível autenticar agora.',
};
