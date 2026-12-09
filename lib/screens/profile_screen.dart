import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/queries.dart';
import '../models/user_profile.dart';
import '../services/account_service.dart';
import '../services/feedback_service.dart';
import '../services/file_export.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import '../widgets/email_check.dart';
import '../widgets/guide_widgets.dart';
import '../widgets/moderation_widgets.dart';
import '../widgets/profile_completeness_card.dart';
import '../widgets/profile_photo.dart';
import '../widgets/safety_widgets.dart';
import 'account_details_screen.dart';
import 'emergency_contacts_screen.dart';
import 'login_screen.dart';
import 'my_data_screen.dart';
import 'privacy_policy_screen.dart';
import 'public_profile_screen.dart';
import 'register_profile_screen.dart';
import 'terms_screen.dart';

/// Perfil, preferências de feedback assistivo, aparência e segurança.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil e configurações'),
        actions: const [RoleSwitchButton(), ContrastButton()],
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final p = state.profile;
          final f = p.feedback;
          return PageBody(
            children: [
              if (state.isRegistered) RecentChangesNotice(uid: state.user!.uid),
              // Identidade
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (state.isRegistered)
                            Semantics(
                              button: true,
                              label: 'Foto de perfil. Toque para trocar.',
                              child: ExcludeSemantics(
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => ProfilePhotoScreen.open(context),
                                  child: const MyPhotoAvatar(radius: 32),
                                ),
                              ),
                            )
                          else
                            GradientAvatar(
                              radius: 32,
                              child: const Icon(Icons.person_rounded, size: 36),
                            ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  state.publicName,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (p.nickname.trim().isNotEmpty)
                                  Text(
                                    'Nome completo: ${state.displayName} '
                                    '(só a equipe vê)',
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                Text(
                                  state.isGuideMode
                                      ? 'Guia voluntário'
                                      : p.summary,
                                ),
                                if (state.isRegistered &&
                                    state.user?.email != null)
                                  Text(
                                    state.user!.email!,
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (state.isRegistered) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () => ProfilePhotoScreen.open(context),
                              icon: const Icon(Icons.add_a_photo_rounded),
                              label: const Text('Foto de perfil'),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () =>
                                  AccountDetailsScreen.open(context),
                              icon: const Icon(Icons.badge_rounded),
                              label: const Text('Nome e contatos'),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () =>
                                  PublicProfileScreen.open(context),
                              icon: const Icon(Icons.visibility_rounded),
                              label: const Text('O que os outros veem'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const RegisterProfileScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.accessibility_new_rounded),
                        label: Text(
                          p.usageMode.canBeGuided
                              ? 'Editar perfil assistivo'
                              : 'Editar perfil',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (state.isRegistered) ...[
                const ProfileCompletenessCard(),
                const SizedBox(height: 12),
                const _UsageModeCard(),
                const SizedBox(height: 12),
              ],
              if (state.isRegistered)
                FutureBuilder<int>(
                  future: AppQueries.instance.contributionsOf(state.user!.uid),
                  builder: (context, snap) => Card(
                    color: scheme.secondaryContainer,
                    child: ListTile(
                      minTileHeight: 64,
                      leading: Icon(
                        Icons.add_location_alt_rounded,
                        color: scheme.onSecondaryContainer,
                      ),
                      title: Text(
                        'Minhas contribuições',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      trailing: Text(
                        snap.hasData ? '${snap.data}' : '–',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Card(
                  color: scheme.secondaryContainer,
                  child: ListTile(
                    minTileHeight: 64,
                    title: const Text(
                      'Você está como visitante',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: const Text(
                      'Crie uma conta para registrar trechos e usar a rede de guias.',
                    ),
                    trailing: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const LoginScreen(),
                        ),
                      ),
                      child: const Text('Entrar'),
                    ),
                  ),
                ),
              const SizedBox(height: 24),

              if (!state.isGuideMode) ...[
                const SectionTitle('Feedback assistivo'),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.volume_up_rounded),
                        title: const Text('Alertas por voz'),
                        subtitle: const Text('Instruções e avisos falados.'),
                        value: f.voice,
                        onChanged: (_) => state.toggleFeedback(voice: true),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.vibration_rounded),
                        title: const Text('Alertas por vibração'),
                        subtitle: const Text(
                          'Padrões diferentes para atenção e bloqueio.',
                        ),
                        value: f.vibration,
                        onChanged: (_) => state.toggleFeedback(vibration: true),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(
                          Icons.notifications_active_rounded,
                        ),
                        title: const Text('Sinais sonoros'),
                        value: f.sounds,
                        onChanged: (_) => state.toggleFeedback(sounds: true),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.block_rounded),
                        title: const Text('Evitar trechos bloqueados'),
                        value: p.avoidBlocked,
                        onChanged: (v) =>
                            state.updateProfile(p.copyWith(avoidBlocked: v)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],

              const SectionTitle('Aparência e leitura'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.contrast_rounded),
                        title: const Text('Tema escuro de alto contraste'),
                        value: state.darkMode,
                        onChanged: (_) => state.toggleDarkMode(),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Tamanho do texto',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<TextScale>(
                        segments: [
                          for (final s in TextScale.values)
                            ButtonSegment(value: s, label: Text(s.label)),
                        ],
                        selected: {state.textScale},
                        onSelectionChanged: (s) => state.setTextScale(s.first),
                        style: SegmentedButton.styleFrom(
                          minimumSize: const Size(0, kTouchTarget),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              const SectionTitle(
                'Raio de cobertura do mapa',
                subtitle:
                    'Trechos sinalizados, alertas e perguntas de confirmação '
                    'aparecem só dentro desta distância de você. Ao planejar '
                    'uma rota, o mapa mostra qualquer área.',
              ),
              const RadiusPicker(),
              const SizedBox(height: 24),

              const SectionTitle('Segurança e conta'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.contact_emergency_rounded),
                      title: const Text('Contatos de emergência'),
                      subtitle: Text(
                        '${state.contacts.length} '
                        '${state.contacts.length == 1 ? 'cadastrado' : 'cadastrados'}'
                        '${state.contacts.isNotEmpty ? '. Toque para testar.' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const EmergencyContactsScreen(),
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.emergency_rounded),
                      title: const Text('Botão flutuante de SOS'),
                      subtitle: const Text('Ligação rápida em qualquer tela.'),
                      value: state.sosBubbleEnabled,
                      onChanged: state.setSosBubbleEnabled,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.shield_rounded),
                      title: const Text('Dicas de segurança'),
                      subtitle: const Text(
                        'Encontro, golpes e o que fazer em perigo.',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => Dialog(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(8),
                            child: SafetyTipsCard(
                              forGuide: state.isGuideMode,
                              expanded: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (state.isRegistered) ...[
                      const Divider(height: 1),
                      const EmailCheckTile(),
                      const Divider(height: 1),
                      ListTile(
                        minTileHeight: 64,
                        leading: const Icon(Icons.block_rounded),
                        title: const Text('Pessoas bloqueadas'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => BlockedScreen.open(context),
                      ),
                    ],
                    const Divider(height: 1),
                    const ListTile(
                      minTileHeight: 64,
                      leading: Icon(Icons.language_rounded),
                      title: Text('Idioma'),
                      trailing: Text('Português (BR)'),
                    ),
                    if (state.recents.isNotEmpty) ...[
                      const Divider(height: 1),
                      ListTile(
                        minTileHeight: 64,
                        leading: const Icon(Icons.history_toggle_off_rounded),
                        title: const Text('Apagar destinos recentes'),
                        subtitle: Text(
                          '${state.recents.length} guardado(s) só neste aparelho',
                        ),
                        onTap: state.clearRecents,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),

              const SectionTitle(
                'Seus dados',
                subtitle:
                    'Veja o que guardamos, baixe uma cópia ou exclua a conta.',
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.fact_check_rounded),
                      title: const Text('Seus dados, explicados'),
                      subtitle: const Text('O que usamos, para quê e quem vê.'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => MyDataScreen.open(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.privacy_tip_rounded),
                      title: const Text('Política de privacidade'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => PrivacyPolicyScreen.open(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.gavel_rounded),
                      title: const Text('Termos de uso'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => TermsScreen.open(context),
                    ),
                    if (state.isRegistered) ...[
                      const Divider(height: 1),
                      ListTile(
                        minTileHeight: 64,
                        leading: const Icon(Icons.download_rounded),
                        title: const Text('Baixar meus dados'),
                        subtitle: const Text(
                          'Um arquivo com tudo o que está na sua conta.',
                        ),
                        onTap: () => _exportData(context),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        minTileHeight: 64,
                        leading: Icon(
                          Icons.no_accounts_rounded,
                          color: scheme.error,
                        ),
                        title: Text(
                          'Excluir minha conta',
                          style: TextStyle(
                            color: scheme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onTap: () => _deleteAccount(context),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => _confirmSignOut(context),
                icon: const Icon(Icons.logout_rounded),
                label: Text(
                  state.isRegistered
                      ? 'Sair da conta'
                      : 'Voltar à página inicial',
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Pede confirmação antes de sair, para evitar toques acidentais.
  Future<void> _confirmSignOut(BuildContext context) async {
    final state = AppState.instance;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: Text(
          state.isRegistered ? 'Sair da conta?' : 'Voltar à página inicial?',
        ),
        content: Text(
          state.isRegistered
              ? 'Seu perfil fica salvo na conta. Para voltar, basta entrar '
                    'de novo com seu e-mail e senha.'
              : 'Você sairá do modo visitante. Suas preferências e contatos '
                    'continuam salvos neste aparelho.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(state.isRegistered ? 'Sair' : 'Voltar'),
          ),
        ],
      ),
    );
    if (ok == true) await state.signOut();
  }

  Future<void> _exportData(BuildContext context) async {
    final state = AppState.instance;
    state.announce('Juntando seus dados...');
    final String text;
    try {
      final data = await AccountService.export(state.user!);
      text = const JsonEncoder.withIndent('  ').convert({
        ...data,
        'noAparelho': {
          'perfil': state.profile.toJson(),
          'contatosDeEmergencia': state.contacts
              .map((c) => c.toJson())
              .toList(),
        },
      });
    } catch (_) {
      state.announce(
        'Não foi possível buscar seus dados agora. Verifique a conexão.',
        tone: AlertTone.warning,
      );
      return;
    }
    final now = DateTime.now();
    final name =
        'via-livre-meus-dados-${now.year}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}.json';
    if (await saveTextFile(name, text)) {
      state.announce('Arquivo $name pronto.', speakIt: false);
      return;
    }
    if (!context.mounted) return;
    // Sem como salvar o arquivo: mostra o texto para copiar.
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Seus dados'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              state.announce(
                'Dados copiados. Cole em um e-mail ou documento para guardar.',
              );
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copiar'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (ok == true) {
      await AppState.instance.forgetAccount();
      AppState.instance.announce('Sua conta foi excluída.');
    }
  }
}

/// Confirmação da exclusão: senha (exigida pelo Firebase) e a escolha sobre
/// os registros públicos.
/// Forma de uso do app. Quem usa das duas formas troca de modo aqui com um
/// toque; quem usa de uma forma só pode acrescentar a outra.
class _UsageModeCard extends StatelessWidget {
  const _UsageModeCard();

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final mode = state.profile.usageMode;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Como você usa o app',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              state.role.description,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (state.canSwitchRole)
              SegmentedButton<AppRole>(
                segments: const [
                  ButtonSegment(
                    value: AppRole.assisted,
                    icon: Icon(Icons.directions_walk_rounded),
                    label: Text('Ser guiado'),
                  ),
                  ButtonSegment(
                    value: AppRole.guide,
                    icon: Icon(Icons.volunteer_activism_rounded),
                    label: Text('Ser guia'),
                  ),
                ],
                selected: {state.role},
                onSelectionChanged: (s) => state.setRole(s.first),
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, kTouchTarget),
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: () => state.setUsageMode(
                  UsageMode.both,
                  open: mode == UsageMode.guided
                      ? AppRole.guide
                      : AppRole.assisted,
                ),
                icon: Icon(
                  mode == UsageMode.guided
                      ? Icons.volunteer_activism_rounded
                      : Icons.directions_walk_rounded,
                ),
                label: Text(
                  mode == UsageMode.guided
                      ? 'Também quero ser guia'
                      : 'Também quero ser guiado',
                ),
              ),
            if (mode == UsageMode.both)
              TextButton(
                onPressed: () => state.setUsageMode(
                  state.isGuideMode ? UsageMode.volunteer : UsageMode.guided,
                ),
                child: Text(
                  state.isGuideMode
                      ? 'Usar só como guia'
                      : 'Usar só para ser guiado',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  var _deleteRecords = false;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Digite sua senha para confirmar.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AccountService.deleteAccount(
        password: _password.text,
        deleteRecords: _deleteRecords,
        answered: AppState.instance.answeredValidations,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      setState(() {
        _busy = false;
        _error = switch (e.code) {
          'wrong-password' || 'invalid-credential' => 'Senha incorreta.',
          'too-many-requests' => 'Muitas tentativas. Tente mais tarde.',
          _ => 'Não foi possível excluir agora. Tente de novo.',
        };
      });
    } catch (_) {
      setState(() {
        _busy = false;
        _error =
            'Não foi possível excluir agora. Verifique a conexão e tente '
            'de novo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.no_accounts_rounded, color: scheme.error),
      title: const Text('Excluir sua conta?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Isso apaga para sempre seu login, seu perfil, seu perfil de '
              'guia e seus pedidos de acompanhamento. Não dá para desfazer.',
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteRecords,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _deleteRecords = v ?? false),
              title: const Text('Apagar também meus registros no mapa'),
              subtitle: const Text(
                'Se ficarem, continuam ajudando outras pessoas e não terão '
                'ligação com nenhuma conta.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: true,
              enabled: !_busy,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Sua senha',
                errorText: _error,
              ),
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _busy ? null : _confirm,
          child: Text(_busy ? 'Excluindo...' : 'Excluir conta'),
        ),
      ],
    );
  }
}
