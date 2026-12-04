import 'package:flutter/material.dart';

import '../models/indicator.dart';
import '../state/app_state.dart';

import '../theme/app_theme.dart';

export '../theme/app_theme.dart' show kTouchTarget, BrandGradientTheme;

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: context.gradients.strong,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: Icon(
          Icons.explore_rounded,
          color: context.gradients.onStrong,
          size: size * 0.58,
        ),
      ),
    );
  }
}

class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(size: 40),
          const SizedBox(width: 10),
          Text(
            'Caminho Livre',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// Selo de nível: sempre ícone + rótulo, nunca só cor.
class IndicatorBadge extends StatelessWidget {
  const IndicatorBadge({
    super.key,
    required this.level,
    this.label,
    this.solid = false,
  });

  final IndicatorLevel level;
  final String? label;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final bg = solid ? level.color(context) : level.container(context);
    final fg = solid ? level.onColor(context) : level.onContainer(context);
    final text = label ?? level.label;
    return Semantics(
      label: 'Nível ${level.label}${label == null ? '' : ': $label'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: level.color(context), width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(level.icon, size: 18, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cartão com a borda e o fundo do nível — usado para trechos e alertas.
class LevelCard extends StatelessWidget {
  const LevelCard({
    super.key,
    required this.level,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final IndicatorLevel level;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: level.container(context),
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: level.color(context), width: 6)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: level.onContainer(context)),
        child: IconTheme.merge(
          data: IconThemeData(color: level.onContainer(context)),
          child: child,
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.subtitle});

  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              text,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grupo de chips de seleção múltipla ou única com área de toque ampla.
class ChoiceWrap extends StatelessWidget {
  const ChoiceWrap({
    super.key,
    required this.options,
    required this.isSelected,
    required this.onTap,
    this.icons,
  });

  final List<String> options;
  final bool Function(String) isSelected;
  final ValueChanged<String> onTap;
  final Map<String, IconData>? icons;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          FilterChip(
            label: Text(option),
            avatar: icons?[option] == null || isSelected(option)
                ? null
                : Icon(icons![option], size: 20),
            selected: isSelected(option),
            showCheckmark: true,
            selectedColor: scheme.primary,
            checkmarkColor: scheme.onPrimary,
            labelStyle: TextStyle(
              color: isSelected(option) ? scheme.onPrimary : scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
            onSelected: (_) => onTap(option),
          ),
      ],
    );
  }
}

/// Grade de botões de alternância (voz, vibração, sons...).
class ToggleTile extends StatelessWidget {
  const ToggleTile({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: active,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: active ? scheme.primaryContainer : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active ? scheme.primaryContainer : scheme.outline,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    color: active
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: active
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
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

/// Corpo centralizado com largura máxima, para tablets e web.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 120),
    this.maxWidth = 720,
  });

  final List<Widget> children;
  final EdgeInsets padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(padding: padding, children: children),
      ),
    );
  }
}

/// Botão de alternar tema escuro / alto contraste.
class ContrastButton extends StatelessWidget {
  const ContrastButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Alternar tema escuro e alto contraste',
      icon: const Icon(Icons.contrast_rounded),
      onPressed: AppState.instance.toggleDarkMode,
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Painel com o degradê violeta da marca e texto/ícones brancos.
class GradientPanel extends StatelessWidget {
  const GradientPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 24,
    this.soft = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  /// Degradê suave (fundo claro) em vez do degradê forte.
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final g = context.gradients;
    final fg = soft ? Theme.of(context).colorScheme.onSurface : g.onStrong;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        gradient: soft ? g.soft : g.strong,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: fg),
        child: IconTheme.merge(
          data: IconThemeData(color: fg),
          child: child,
        ),
      ),
    );
  }
}

/// Faixa fina em degradê usada abaixo das barras superiores.
class GradientBar extends StatelessWidget implements PreferredSizeWidget {
  const GradientBar({super.key, this.height = 4});

  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: height,
      decoration: BoxDecoration(gradient: context.gradients.strong),
    ),
  );
}

/// Avatar circular com o degradê da marca.
class GradientAvatar extends StatelessWidget {
  const GradientAvatar({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = context.gradients;
    return Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(gradient: g.strong, shape: BoxShape.circle),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: g.onStrong),
        child: IconTheme.merge(
          data: IconThemeData(color: g.onStrong),
          child: child,
        ),
      ),
    );
  }
}
