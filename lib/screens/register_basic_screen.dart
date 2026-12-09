import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/cep_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'login_screen.dart';
import 'privacy_policy_screen.dart';
import 'register_profile_screen.dart';

/// Cadastro — etapa 1 de 2: dados básicos e endereço opcional.
class RegisterBasicScreen extends StatefulWidget {
  const RegisterBasicScreen({super.key});

  @override
  State<RegisterBasicScreen> createState() => _RegisterBasicScreenState();
}

class _RegisterBasicScreenState extends State<RegisterBasicScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _cep = TextEditingController();
  final _street = TextEditingController();
  final _number = TextEditingController();
  final _neighborhood = TextEditingController();
  var _lookingUp = false;
  String? _cepStatus;
  var _saving = false;
  var _obscure = true;
  var _acceptedPolicy = false;
  var _policyError = false;

  @override
  void dispose() {
    for (final c in [
      _name,
      _email,
      _phone,
      _password,
      _cep,
      _street,
      _number,
      _neighborhood,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _lookupCep() async {
    setState(() {
      _lookingUp = true;
      _cepStatus = null;
    });
    final result = await CepService.lookup(_cep.text);
    if (!mounted) return;
    setState(() {
      _lookingUp = false;
      if (result == null) {
        _cepStatus = 'CEP não encontrado. Preencha rua e bairro manualmente.';
      } else {
        _street.text = result.street;
        _neighborhood.text = result.neighborhood;
        _cepStatus = 'Rua e bairro preenchidos automaticamente pelo CEP.';
      }
    });
  }

  Future<void> _continue() async {
    final formOk = _formKey.currentState!.validate();
    setState(() => _policyError = !_acceptedPolicy);
    if (!formOk || !_acceptedPolicy) return;
    final state = AppState.instance;
    if (!state.firebaseReady) {
      showMessage(context, 'Serviço de contas indisponível no momento.');
      return;
    }
    setState(() => _saving = true);
    try {
      final email = _email.text.trim();
      final credential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: email,
            password: _password.text,
          );
      final user = credential.user!;
      final name = _name.text.trim();
      await user.updateDisplayName(name);
      // Nome e telefone entram já na criação; depois só mudam pela tela
      // "Nome e contatos", com histórico.
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'displayName': name,
        'nickname': '',
        'phone': _phone.text.trim(),
        'email': email,
        'role': 'user',
        'createdAt': FieldValue.serverTimestamp(),
        'privacyPolicyVersion': privacyPolicyVersion,
        'privacyAcceptedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await state.saveProfileNow(
        state.profile.copyWith(
          name: name,
          email: email,
          phone: _phone.text.trim(),
          cep: _cep.text.trim(),
          street: _street.text.trim(),
          number: _number.text.trim(),
          neighborhood: _neighborhood.text.trim(),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const RegisterProfileScreen(onboarding: true),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) showMessage(context, authMessage(e.code));
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Não foi possível criar a conta agora.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Etapa 1 de 2 • Dados básicos'),
        actions: const [ContrastButton()],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: Semantics(
            label: 'Progresso do cadastro: etapa 1 de 2',
            child: const LinearProgressIndicator(value: .5, minHeight: 6),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: PageBody(
          maxWidth: 620,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Criar sua conta',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Preencha seus dados para criar a conta. O endereço é opcional.',
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Nome completo',
                helperText: 'Como você prefere ser identificado no aplicativo.',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              validator: (v) =>
                  v == null || v.trim().length < 2 ? 'Informe seu nome.' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'E-mail',
                helperText: 'Para acessar sua conta e recuperar a senha.',
                prefixIcon: Icon(Icons.mail_outline_rounded),
              ),
              validator: (v) => v == null || !v.contains('@')
                  ? 'Informe um e-mail válido.'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumber],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Telefone (opcional)',
                helperText: 'Usado para contato com guias voluntários.',
                prefixIcon: Icon(Icons.call_outlined),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: 'Senha',
                helperText: 'Mínimo de 6 caracteres.',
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
                  ? 'A senha precisa ter pelo menos 6 caracteres.'
                  : null,
            ),
            const SizedBox(height: 28),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionTitle(
                      'Endereço (opcional)',
                      subtitle:
                          'Informe o CEP para preencher rua e bairro '
                          'automaticamente.',
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _cep,
                            keyboardType: TextInputType.number,
                            autofillHints: const [AutofillHints.postalCode],
                            decoration: const InputDecoration(
                              labelText: 'CEP',
                              hintText: '00000-000',
                              prefixIcon: Icon(Icons.pin_drop_outlined),
                            ),
                            onChanged: (v) {
                              if (v.replaceAll(RegExp(r'\D'), '').length == 8) {
                                _lookupCep();
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 56,
                          child: OutlinedButton(
                            onPressed: _lookingUp ? null : _lookupCep,
                            child: Text(_lookingUp ? 'Buscando...' : 'Buscar'),
                          ),
                        ),
                      ],
                    ),
                    if (_cepStatus != null) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _cepStatus!,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _street,
                      decoration: const InputDecoration(labelText: 'Rua'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: 110,
                          child: TextFormField(
                            controller: _number,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Número',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _neighborhood,
                            decoration: const InputDecoration(
                              labelText: 'Bairro',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            _PolicyCheckbox(
              value: _acceptedPolicy,
              error: _policyError,
              onChanged: (v) => setState(() {
                _acceptedPolicy = v;
                if (v) _policyError = false;
              }),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _continue,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(_saving ? 'Criando conta...' : 'Continuar'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
              ),
              child: const Text('Já tenho conta • Entrar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aceite da política de privacidade, obrigatório para criar a conta.
class _PolicyCheckbox extends StatelessWidget {
  const _PolicyCheckbox({
    required this.value,
    required this.error,
    required this.onChanged,
  });

  final bool value;
  final bool error;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: value,
          isError: error,
          onChanged: (v) => onChanged(v ?? false),
          title: const Text(
            'Li e aceito a política de privacidade',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: error
              ? Text(
                  'Para criar a conta, é preciso aceitar a política.',
                  style: TextStyle(color: scheme.error),
                )
              : null,
        ),
        TextButton.icon(
          onPressed: () => PrivacyPolicyScreen.open(context),
          icon: const Icon(Icons.privacy_tip_outlined),
          label: const Text('Ler a política de privacidade'),
        ),
      ],
    );
  }
}
