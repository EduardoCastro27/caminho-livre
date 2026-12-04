import 'package:flutter/material.dart';

import '../models/indicator.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'login_screen.dart';
import 'register_basic_screen.dart';

/// Página de abertura: explica a ideia do app antes do login.
class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  void _register(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const RegisterBasicScreen()));

  void _login(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const LoginScreen()));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    Widget ctaButtons({bool center = false}) => Wrap(
      spacing: 12,
      runSpacing: 12,
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      children: [
        FilledButton.icon(
          onPressed: () => _register(context),
          icon: const Icon(Icons.person_add_rounded),
          label: const Text('Criar conta gratuita'),
        ),
        OutlinedButton.icon(
          onPressed: () => _login(context),
          icon: const Icon(Icons.login_rounded),
          label: const Text('Já tenho conta'),
        ),
        TextButton(
          onPressed: AppState.instance.enterAsVisitor,
          child: const Text('Explorar como visitante'),
        ),
      ],
    );

    final heroText = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) =>
                context.gradients.strong.createShader(bounds),
            child: Text(
              'Saiba como está o caminho antes de sair de casa',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
                color: Colors.white,
                height: 1.15,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'O GPS assistivo que avisa com antecedência sobre calçadas, rampas, '
          'obras e obstáculos, adaptado ao seu perfil de locomoção ou percepção.',
          style: theme.textTheme.titleMedium?.copyWith(height: 1.4),
        ),
        const SizedBox(height: 20),
        ctaButtons(),
      ],
    );

    final heroImage = _ImageCard(
      asset: 'assets/images/hero_autonomia.jpg',
      semanticLabel:
          'Pessoas diversas se deslocando com autonomia em calçada acessível: '
          'pessoa em cadeira de rodas, pessoa com bengala branca, pessoa idosa '
          'e pessoa com carrinho de bebê.',
      caption: 'Autonomia e segurança para todos os trajetos urbanos.',
      fallbackIcon: Icons.accessible_rounded,
    );

    return Scaffold(
      appBar: AppBar(
        title: const BrandTitle(),
        actions: [
          const ContrastButton(),
          TextButton(
            onPressed: () => _login(context),
            child: const Text('Entrar'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageBody(
        maxWidth: 1100,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          // 1. Hero
          GradientPanel(
            soft: true,
            padding: EdgeInsets.all(wide ? 32 : 20),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: heroText),
                      const SizedBox(width: 32),
                      Expanded(child: heroImage),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [heroText, const SizedBox(height: 20), heroImage],
                  ),
          ),
          const _Gap(),

          // 2. Como funciona
          const SectionTitle('Como funciona'),
          _Grid(
            wide: wide,
            children: const [
              _StepCard(
                1,
                Icons.search_rounded,
                'Escolha o destino',
                'Digite o endereço ou dite pelo microfone do teclado. '
                    'Tudo com letras e botões ampliados.',
              ),
              _StepCard(
                2,
                Icons.route_rounded,
                'Veja as condições do caminho',
                'Cada trecho mostra ícone, cor e uma legenda explicando o '
                    'porquê, antes de você sair.',
              ),
              _StepCard(
                3,
                Icons.notifications_active_rounded,
                'Receba alertas antecipados',
                'Avisos por voz, vibração e som antes de chegar ao obstáculo.',
              ),
              _StepCard(
                4,
                Icons.alt_route_rounded,
                'Siga a rota mais adequada a você',
                'Decida continuar ou trocar por uma rota calculada para o seu '
                    'perfil de mobilidade.',
              ),
            ],
          ),
          const _Gap(),

          // 3. Indicadores
          const SectionTitle(
            'Três indicadores claros, nunca só por cor',
            subtitle:
                'Cada trecho combina cor de alto contraste, ícone próprio, '
                'rótulo e um motivo curto — acessível a pessoas daltônicas e a '
                'leitores de tela.',
          ),
          _Grid(
            wide: wide,
            columns: 3,
            children: const [
              _IndicatorExample(
                IndicatorLevel.safe,
                'Calçada larga com rampa e piso tátil.',
              ),
              _IndicatorExample(
                IndicatorLevel.caution,
                'Calçada estreita, menos de 90 cm, ou rampa muito inclinada.',
              ),
              _IndicatorExample(
                IndicatorLevel.blocked,
                'Degrau sem rampa ou obra bloqueando a calçada.',
              ),
            ],
          ),
          const _Gap(),

          // 4. Problema e solução
          const SectionTitle('Problemas que resolvemos e nossas soluções'),
          _Grid(
            wide: wide,
            columns: 2,
            children: const [
              _StoryCard(
                asset: 'assets/images/problema_obstaculo.jpg',
                semanticLabel:
                    'Calçada estreita com obra bloqueando a passagem',
                tag: 'O problema',
                title: 'Obstáculos descobertos só na hora',
                text:
                    'Mapas comuns não mostram degraus sem rampa, buracos ou '
                    'obras na calçada, obrigando desvios longos e inseguros.',
                level: IndicatorLevel.blocked,
                fallbackIcon: Icons.construction_rounded,
              ),
              _StoryCard(
                asset: 'assets/images/solucao_calcada.jpg',
                semanticLabel: 'Calçada ampla com rampa suave e piso tátil',
                tag: 'Nossa solução',
                title: 'Previsibilidade com mapa colaborativo',
                text:
                    'Informação atualizada por quem vive a cidade, sem depender '
                    'apenas de obras públicas ou cadastros oficiais.',
                level: IndicatorLevel.safe,
                fallbackIcon: Icons.verified_rounded,
              ),
            ],
          ),
          const _Gap(),

          // 5. Recursos
          const SectionTitle('Recursos pensados para sua autonomia'),
          _Grid(
            wide: wide,
            children: const [
              _FeatureCard(
                Icons.notifications_active_rounded,
                'Alertas com antecedência',
                '"Em 150 metros: calçada com obstrução. Deseja continuar ou '
                    'buscar rota alternativa?" — você decide antes de chegar.',
              ),
              _FeatureCard(
                Icons.alt_route_rounded,
                'Rotas feitas para você',
                'Cadeira de rodas, bengala, cão-guia ou carrinho de bebê: o '
                    'cálculo prioriza o que faz diferença no seu deslocamento.',
              ),
              _FeatureCard(
                Icons.diversity_3_rounded,
                'Guias e rede de apoio',
                'Peça a um voluntário próximo para acompanhar um trajeto ou '
                    'ajudar em um trecho difícil.',
              ),
              _FeatureCard(
                Icons.add_location_alt_rounded,
                'Mapa colaborativo',
                'Qualquer pessoa registra um obstáculo em segundos e confirma '
                    'relatos da comunidade — sem depender de políticas locais.',
              ),
            ],
          ),
          const _Gap(),

          // 6. Para quem é
          const SectionTitle('Para quem é o Caminho Livre'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: const [
              _AudienceChip(Icons.accessible_rounded, 'Deficiência física'),
              _AudienceChip(Icons.visibility_off_rounded, 'Deficiência visual'),
              _AudienceChip(
                Icons.hearing_disabled_rounded,
                'Deficiência auditiva',
              ),
              _AudienceChip(Icons.psychology_rounded, 'Apoio cognitivo'),
              _AudienceChip(Icons.elderly_rounded, 'Pessoas idosas'),
              _AudienceChip(Icons.stroller_rounded, 'Carrinho de bebê'),
              _AudienceChip(
                Icons.volunteer_activism_rounded,
                'Acompanhantes, familiares e guias voluntários',
              ),
            ],
          ),
          const _Gap(),

          // 7. Privacidade e FAQ
          const SectionTitle('Perguntas frequentes'),
          const _Faq(
            'Preciso informar minha condição no cadastro?',
            'Não. Essa etapa é totalmente opcional e você pode pular ou editar '
                'quando quiser. Usamos essas informações apenas para adaptar '
                'rotas e alertas ao seu perfil.',
          ),
          const _Faq(
            'O aplicativo funciona com leitor de tela?',
            'Sim. Os botões têm rótulos descritivos e área de toque ampla, e os '
                'indicadores sempre combinam ícone, cor e texto. Você também '
                'pode aumentar o texto e usar o tema escuro de alto contraste.',
          ),
          const _Faq(
            'De onde vêm as informações dos trechos?',
            'Da própria comunidade: pessoas registram obstáculos e trechos '
                'percorridos, e outras confirmam ou contestam. Os registros '
                'passam por moderação antes de aparecer no mapa.',
          ),
          const _Faq(
            'Como funcionam os guias voluntários?',
            'Pessoas cadastradas como guias informam região e horários. Você '
                'envia um pedido de acompanhamento e acompanha a resposta pelo '
                'app.',
          ),
          const _Gap(),

          // CTA final
          GradientPanel(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  'Pronto para caminhar com mais segurança?',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Theme(
                  data: theme.copyWith(
                    colorScheme: scheme.copyWith(
                      primary: Colors.white,
                      onPrimary: const Color(0xFF4C1D95),
                      outline: Colors.white,
                    ),
                    outlinedButtonTheme: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white, width: 1.5),
                        minimumSize: const Size(64, kTouchTarget),
                      ),
                    ),
                    textButtonTheme: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  child: ctaButtons(center: true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 36);
}

class _Grid extends StatelessWidget {
  const _Grid({required this.wide, required this.children, this.columns = 4});

  final bool wide;
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = wide
            ? columns
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        final width = (constraints.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({
    required this.asset,
    required this.semanticLabel,
    required this.caption,
    required this.fallbackIcon,
  });

  final String asset;
  final String semanticLabel;
  final String caption;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: _AssetImage(asset, semanticLabel, fallbackIcon),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          caption,
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
  }
}

class _AssetImage extends StatelessWidget {
  const _AssetImage(this.asset, this.label, this.fallbackIcon);

  final String asset;
  final String label;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Image.asset(
      asset,
      fit: BoxFit.cover,
      semanticLabel: label,
      cacheWidth: 1000,
      errorBuilder: (_, _, _) => ColoredBox(
        color: scheme.secondaryContainer,
        child: Center(
          child: Icon(
            fallbackIcon,
            size: 64,
            color: scheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard(this.step, this.icon, this.title, this.text);

  final int step;
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  child: Text(
                    '$step',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(icon, color: scheme.primary),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(text),
          ],
        ),
      ),
    );
  }
}

class _IndicatorExample extends StatelessWidget {
  const _IndicatorExample(this.level, this.example);

  final IndicatorLevel level;
  final String example;

  @override
  Widget build(BuildContext context) {
    return LevelCard(
      level: level,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IndicatorBadge(
            level: level,
            label: '${level.colorName} • ${level.label}',
            solid: true,
          ),
          const SizedBox(height: 10),
          Text(
            level.meaning,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text('Ex.: $example'),
        ],
      ),
    );
  }
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.asset,
    required this.semanticLabel,
    required this.tag,
    required this.title,
    required this.text,
    required this.level,
    required this.fallbackIcon,
  });

  final String asset;
  final String semanticLabel;
  final String tag;
  final String title;
  final String text;
  final IndicatorLevel level;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _AssetImage(asset, semanticLabel, fallbackIcon),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IndicatorBadge(level: level, label: tag),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard(this.icon, this.title, this.text);

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 32, color: scheme.onSecondaryContainer),
            const SizedBox(height: 10),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(color: scheme.onSecondaryContainer)),
          ],
        ),
      ),
    );
  }
}

class _AudienceChip extends StatelessWidget {
  const _AudienceChip(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: scheme.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Faq extends StatelessWidget {
  const _Faq(this.question, this.answer);

  final String question;
  final String answer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          title: Text(
            question,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(answer)],
        ),
      ),
    );
  }
}
