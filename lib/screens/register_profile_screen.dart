import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'home_shell.dart';

/// Cadastro — etapa 2 de 2 (opcional): perfil assistivo.
///
/// Também é usada pelo Perfil para editar as mesmas informações.
class RegisterProfileScreen extends StatefulWidget {
  const RegisterProfileScreen({super.key, this.onboarding = false});

  final bool onboarding;

  @override
  State<RegisterProfileScreen> createState() => _RegisterProfileScreenState();
}

class _RegisterProfileScreenState extends State<RegisterProfileScreen> {
  late UserProfile _draft = AppState.instance.profile;

  void _toggle(
    List<String> list,
    String item,
    UserProfile Function(List<String>) apply,
  ) {
    final next = list.contains(item)
        ? list.where((e) => e != item).toList()
        : [...list, item];
    setState(() => _draft = apply(next));
  }

  void _finish({bool skip = false}) {
    final state = AppState.instance;
    if (!skip) state.updateProfile(_draft);
    final mode = state.profile.usageMode;
    if (widget.onboarding) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      // Quem só vai ser guia começa definindo região e horários.
      homeTab.value = mode == UsageMode.volunteer ? 1 : 0;
      state.announce(switch (mode) {
        _ when skip => 'Conta criada. Você pode completar seu perfil depois.',
        UsageMode.volunteer =>
          'Conta criada. Defina sua região e horários para receber pedidos.',
        UsageMode.both =>
          'Perfil salvo. Troque entre ser guiado e ser guia no Perfil.',
        UsageMode.guided =>
          'Perfil assistivo salvo. Alertas e rotas adaptados a você.',
      }, assistive: mode.canBeGuided);
    } else {
      Navigator.of(context).pop();
      state.announce('Perfil atualizado.', assistive: !state.isGuideMode);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final f = _draft.feedback;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.onboarding,
        title: Text(
          widget.onboarding ? 'Etapa 2 de 2 • Opcional' : 'Seu perfil',
        ),
        actions: [
          if (widget.onboarding)
            TextButton(
              onPressed: () => _finish(skip: true),
              child: const Text('Pular'),
            ),
          const ContrastButton(),
        ],
        bottom: widget.onboarding
            ? const PreferredSize(
                preferredSize: Size.fromHeight(6),
                child: LinearProgressIndicator(value: 1, minHeight: 6),
              )
            : null,
      ),
      body: PageBody(
        maxWidth: 680,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        children: [
          Semantics(
            header: true,
            child: Text(
              'Conte-nos sobre você',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tudo aqui é opcional e serve para adaptar alertas e rotas ao seu '
            'perfil.',
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.verified_user_rounded,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Estes dados são usados apenas para personalizar o '
                    'aplicativo. Você pode alterar ou apagar quando quiser.',
                    style: TextStyle(color: scheme.onSecondaryContainer),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),

          const SectionTitle('Como deseja usar o Caminho Livre?'),
          RadioGroup<UsageMode>(
            groupValue: _draft.usageMode,
            onChanged: (v) {
              if (v != null) {
                setState(() => _draft = _draft.copyWith(usageMode: v));
              }
            },
            child: Column(
              children: [
                for (final mode in UsageMode.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      color: _draft.usageMode == mode
                          ? scheme.secondaryContainer
                          : null,
                      child: RadioListTile<UsageMode>(
                        value: mode,
                        secondary: Icon(switch (mode) {
                          UsageMode.guided => Icons.directions_walk_rounded,
                          UsageMode.volunteer =>
                            Icons.volunteer_activism_rounded,
                          UsageMode.both => Icons.sync_alt_rounded,
                        }),
                        title: Text(
                          mode.label,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(mode.description),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (!_draft.usageMode.canBeGuided) ...[
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Como guia, você define sua região, horários e '
                  'disponibilidade na aba Atendimentos. Condições de saúde e '
                  'alertas assistivos são só para quem quer ser guiado.',
                ),
              ),
            ),
            const SizedBox(height: 24),
          ] else ...[
            if (AppState.instance.isRegistered) ...[
              _HealthConsentCard(
                value: _draft.healthConsent,
                onChanged: (v) =>
                    setState(() => _draft = _draft.copyWith(healthConsent: v)),
              ),
              const SizedBox(height: 20),
            ],
            const SectionTitle('Condição ou dificuldade'),
            ChoiceWrap(
              options: conditionOptions,
              isSelected: _draft.conditions.contains,
              onTap: (item) => _toggle(
                _draft.conditions,
                item,
                (next) => _draft.copyWith(conditions: next),
              ),
            ),
            const SizedBox(height: 24),

            const SectionTitle(
              'Grau de dificuldade no trajeto',
              subtitle:
                  'Com "Intenso", trechos de atenção passam a ser tratados como '
                  'bloqueios na escolha da rota.',
            ),
            SegmentedButton<Difficulty>(
              segments: [
                for (final d in Difficulty.values)
                  ButtonSegment(value: d, label: Text(d.label)),
              ],
              selected: {_draft.difficulty},
              onSelectionChanged: (s) =>
                  setState(() => _draft = _draft.copyWith(difficulty: s.first)),
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(0, kTouchTarget),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 24),

            const SectionTitle('Auxílios que você utiliza'),
            ChoiceWrap(
              options: mobilityAidOptions,
              isSelected: _draft.mobilityAids.contains,
              onTap: (item) => _toggle(
                _draft.mobilityAids,
                item,
                (next) => _draft.copyWith(mobilityAids: next),
              ),
            ),
            const SizedBox(height: 24),

            const SectionTitle('Preferências de alerta e feedback'),
            Row(
              children: [
                Expanded(
                  child: ToggleTile(
                    icon: Icons.volume_up_rounded,
                    label: 'Voz',
                    active: f.voice,
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(
                        feedback: f.copyWith(voice: !f.voice),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ToggleTile(
                    icon: Icons.vibration_rounded,
                    label: 'Vibração',
                    active: f.vibration,
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(
                        feedback: f.copyWith(vibration: !f.vibration),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ToggleTile(
                    icon: Icons.notifications_active_rounded,
                    label: 'Sons',
                    active: f.sounds,
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(
                        feedback: f.copyWith(sounds: !f.sounds),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              value: _draft.avoidBlocked,
              onChanged: (v) =>
                  setState(() => _draft = _draft.copyWith(avoidBlocked: v)),
              title: const Text(
                'Evitar trechos bloqueados',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Esconde do mapa os trechos vermelhos e prioriza rotas sem eles.',
              ),
            ),
            const SizedBox(height: 24),
          ],
          FilledButton.icon(
            onPressed: _finish,
            icon: const Icon(Icons.check_rounded),
            label: Text(
              widget.onboarding ? 'Concluir e ir para o mapa' : 'Salvar perfil',
            ),
          ),
        ],
      ),
    );
  }
}

/// Consentimento específico e destacado para dados de saúde (LGPD, art. 11).
class _HealthConsentCard extends StatelessWidget {
  const _HealthConsentCard({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.health_and_safety_rounded,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Onde guardar estas informações',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Condição, grau de dificuldade e auxílios são dados de saúde. '
              'Por padrão eles ficam só neste aparelho e servem apenas para '
              'adaptar rotas e alertas. Se quiser recuperá-los ao entrar em '
              'outro aparelho, autorize guardar na sua conta. Você pode '
              'desligar quando quiser, e eles são apagados da conta.',
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.only(right: 8),
              value: value,
              onChanged: onChanged,
              title: Text(
                'Autorizo guardar na minha conta',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
