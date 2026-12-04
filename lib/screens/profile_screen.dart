import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../models/user_profile.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import 'emergency_contacts_screen.dart';
import 'login_screen.dart';
import 'register_profile_screen.dart';

/// Perfil, preferências de feedback assistivo, aparência e segurança.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil e configurações'),
        actions: const [ContrastButton()],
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
              // Identidade
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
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
                                  state.displayName,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(p.summary),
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
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const RegisterProfileScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.accessibility_new_rounded),
                        label: const Text('Editar perfil assistivo'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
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
                      secondary: const Icon(Icons.notifications_active_rounded),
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
                        '${state.contacts.length == 1 ? 'cadastrado' : 'cadastrados'}',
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
                    const ListTile(
                      minTileHeight: 64,
                      leading: Icon(Icons.language_rounded),
                      title: Text('Idioma'),
                      trailing: Text('Português (BR)'),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      minTileHeight: 64,
                      leading: const Icon(Icons.privacy_tip_rounded),
                      title: const Text('Privacidade dos dados'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showPrivacy(context),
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

  void _showPrivacy(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Privacidade dos dados'),
        content: const Text(
          'Seu perfil assistivo é opcional e fica na sua conta apenas para '
          'adaptar rotas e alertas. Contatos de emergência ficam somente neste '
          'aparelho. Registros de obstáculos são públicos, mas não mostram '
          'quem os enviou.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }
}
