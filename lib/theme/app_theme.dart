import 'package:flutter/material.dart';

/// Cores semânticas reservadas aos três níveis de acessibilidade dos trechos.
///
/// Regra do design system: Verde, Laranja e Vermelho nunca aparecem sem
/// ícone e rótulo textual (ver `IndicatorBadge`).
@immutable
class IndicatorColors extends ThemeExtension<IndicatorColors> {
  const IndicatorColors({
    required this.safe,
    required this.onSafe,
    required this.safeContainer,
    required this.onSafeContainer,
    required this.caution,
    required this.onCaution,
    required this.cautionContainer,
    required this.onCautionContainer,
    required this.blocked,
    required this.onBlocked,
    required this.blockedContainer,
    required this.onBlockedContainer,
  });

  final Color safe;
  final Color onSafe;
  final Color safeContainer;
  final Color onSafeContainer;
  final Color caution;
  final Color onCaution;
  final Color cautionContainer;
  final Color onCautionContainer;
  final Color blocked;
  final Color onBlocked;
  final Color blockedContainer;
  final Color onBlockedContainer;

  static const light = IndicatorColors(
    safe: Color(0xFF146C43),
    onSafe: Color(0xFFFFFFFF),
    safeContainer: Color(0xFFD1F2E1),
    onSafeContainer: Color(0xFF0B3D26),
    caution: Color(0xFF9A4300),
    onCaution: Color(0xFFFFFFFF),
    cautionContainer: Color(0xFFFFE4CC),
    onCautionContainer: Color(0xFF4D2000),
    blocked: Color(0xFFBA1A1A),
    onBlocked: Color(0xFFFFFFFF),
    blockedContainer: Color(0xFFFFDAD6),
    onBlockedContainer: Color(0xFF690005),
  );

  static const dark = IndicatorColors(
    safe: Color(0xFF6DD58C),
    onSafe: Color(0xFF00391B),
    safeContainer: Color(0xFF0E512E),
    onSafeContainer: Color(0xFFD1F2E1),
    caution: Color(0xFFFFB77C),
    onCaution: Color(0xFF4D2000),
    cautionContainer: Color(0xFF7A3400),
    onCautionContainer: Color(0xFFFFE4CC),
    blocked: Color(0xFFFFB4AB),
    onBlocked: Color(0xFF690005),
    blockedContainer: Color(0xFF93000A),
    onBlockedContainer: Color(0xFFFFDAD6),
  );

  @override
  IndicatorColors copyWith() => this;

  @override
  IndicatorColors lerp(ThemeExtension<IndicatorColors>? other, double t) {
    if (other is! IndicatorColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return IndicatorColors(
      safe: l(safe, other.safe),
      onSafe: l(onSafe, other.onSafe),
      safeContainer: l(safeContainer, other.safeContainer),
      onSafeContainer: l(onSafeContainer, other.onSafeContainer),
      caution: l(caution, other.caution),
      onCaution: l(onCaution, other.onCaution),
      cautionContainer: l(cautionContainer, other.cautionContainer),
      onCautionContainer: l(onCautionContainer, other.onCautionContainer),
      blocked: l(blocked, other.blocked),
      onBlocked: l(onBlocked, other.onBlocked),
      blockedContainer: l(blockedContainer, other.blockedContainer),
      onBlockedContainer: l(onBlockedContainer, other.onBlockedContainer),
    );
  }
}

extension IndicatorTheme on BuildContext {
  IndicatorColors get indicators =>
      Theme.of(this).extension<IndicatorColors>() ?? IndicatorColors.light;
}

/// Área de toque mínima recomendada (48 px).
const double kTouchTarget = 52;

class AppTheme {
  AppTheme._();

  // Identidade violeta. Verde, laranja e vermelho continuam reservados aos
  // indicadores de trecho e ao SOS (ver IndicatorColors e `error`).
  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF5B21B6),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFF7C3AED),
    onPrimaryContainer: Color(0xFFFFFFFF),
    secondary: Color(0xFF65558F),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFEBDDFF),
    onSecondaryContainer: Color(0xFF25124A),
    tertiary: Color(0xFF86267A),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFFFD7F1),
    onTertiaryContainer: Color(0xFF3A0033),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    surface: Color(0xFFFCF8FF),
    onSurface: Color(0xFF1C1A22),
    surfaceDim: Color(0xFFDDD7E4),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF7F1FD),
    surfaceContainer: Color(0xFFF1EAF9),
    surfaceContainerHigh: Color(0xFFEBE4F3),
    surfaceContainerHighest: Color(0xFFE5DEEE),
    onSurfaceVariant: Color(0xFF49454F),
    outline: Color(0xFF6E667D),
    outlineVariant: Color(0xFFCBC3DA),
    inverseSurface: Color(0xFF312F37),
    onInverseSurface: Color(0xFFF4EFF7),
    inversePrimary: Color(0xFFD2BBFF),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFD2BBFF),
    onPrimary: Color(0xFF3B0B83),
    primaryContainer: Color(0xFF5B21B6),
    onPrimaryContainer: Color(0xFFEBDDFF),
    secondary: Color(0xFFCEBDF0),
    onSecondary: Color(0xFF352653),
    secondaryContainer: Color(0xFF4C3C6B),
    onSecondaryContainer: Color(0xFFEBDDFF),
    tertiary: Color(0xFFFFAEE8),
    onTertiary: Color(0xFF5A0050),
    tertiaryContainer: Color(0xFF6E0F63),
    onTertiaryContainer: Color(0xFFFFD7F1),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF141218),
    onSurface: Color(0xFFE6E0EB),
    surfaceDim: Color(0xFF141218),
    surfaceBright: Color(0xFF3B383F),
    surfaceContainerLowest: Color(0xFF0F0D13),
    surfaceContainerLow: Color(0xFF1D1B22),
    surfaceContainer: Color(0xFF211F26),
    surfaceContainerHigh: Color(0xFF2B2930),
    surfaceContainerHighest: Color(0xFF36343B),
    onSurfaceVariant: Color(0xFFCBC3DA),
    outline: Color(0xFF958DA5),
    outlineVariant: Color(0xFF49454F),
    inverseSurface: Color(0xFFE6E0EB),
    onInverseSurface: Color(0xFF312F37),
    inversePrimary: Color(0xFF5B21B6),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
  );

  static ThemeData light() =>
      _build(_lightScheme, IndicatorColors.light, BrandGradients.light);

  static ThemeData dark() =>
      _build(_darkScheme, IndicatorColors.dark, BrandGradients.dark);

  static ThemeData _build(
    ColorScheme scheme,
    IndicatorColors indicators,
    BrandGradients gradients,
  ) {
    const radius = BorderRadius.all(Radius.circular(14));
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [indicators, gradients],
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLowest,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(18)),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 2.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, kTouchTarget),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, kTouchTarget),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          side: BorderSide(color: scheme.outline, width: 1.5),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outline),
        labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 76,
        indicatorColor: scheme.secondaryContainer,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Degradês da identidade violeta.
///
/// `strong` recebe texto branco (contraste mínimo de 4,5:1 em todo o
/// degradê); `soft` é um fundo suave para seções e cabeçalhos.
@immutable
class BrandGradients extends ThemeExtension<BrandGradients> {
  const BrandGradients({
    required this.strong,
    required this.soft,
    required this.onStrong,
  });

  final LinearGradient strong;
  final LinearGradient soft;
  final Color onStrong;

  static const light = BrandGradients(
    strong: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF3B0B83), Color(0xFF5B21B6), Color(0xFF7C3AED)],
    ),
    soft: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFF3E8FF), Color(0xFFEBDDFF), Color(0xFFFCF8FF)],
    ),
    onStrong: Colors.white,
  );

  static const dark = BrandGradients(
    strong: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF2A0866), Color(0xFF4C1D95), Color(0xFF6D28D9)],
    ),
    soft: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF241A36), Color(0xFF1D1B22), Color(0xFF141218)],
    ),
    onStrong: Colors.white,
  );

  @override
  BrandGradients copyWith() => this;

  @override
  BrandGradients lerp(ThemeExtension<BrandGradients>? other, double t) {
    if (other is! BrandGradients) return this;
    return BrandGradients(
      strong: LinearGradient.lerp(strong, other.strong, t)!,
      soft: LinearGradient.lerp(soft, other.soft, t)!,
      onStrong: Color.lerp(onStrong, other.onStrong, t)!,
    );
  }
}

extension BrandGradientTheme on BuildContext {
  BrandGradients get gradients =>
      Theme.of(this).extension<BrandGradients>() ?? BrandGradients.light;
}
