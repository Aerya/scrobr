import 'dart:ui' show FontVariation;

import 'package:material_ui/material_ui.dart';


/// Allo's three axes, as set in **Settings → Appearance → Font settings**.
///
/// The bundled face is the variable font (`AlloVariable.ttf`), so a style has
/// to carry its weight as a `wght` variation: with a single face, `fontWeight`
/// alone only synthesises bold instead of selecting a drawn weight. Every style
/// therefore goes through [alloTs], and the three sliders move what
/// [alloVariations] returns.
///
/// The defaults are the values the five static faces used before (Regular,
/// half-round, text optical size), so an untouched install renders exactly as
/// it did with Allo 1.2.4's statics.
class AlloFont {
  const AlloFont({this.weight = 400, this.roundness = 50, this.optical = 14});

  /// Base weight, 100–900. A style asks for its own weight and gets
  /// [weight] plus how much heavier it asked to be, so the hierarchy survives:
  /// with a base of 300 a title is lighter than with 400, and body text stays
  /// lighter than the title.
  final int weight;

  /// `ROND`, 0–100: 0 is sharp, 50 is how Allo shipped before (its "friendly"
  /// drawing), 100 is round.
  final int roundness;

  /// `opsz`, 9–32. Spacing only, never shapes: small sizes are drawn for text,
  /// 32 for headlines.
  final int optical;

  AlloFont copyWith({int? weight, int? roundness, int? optical}) => AlloFont(
    weight: weight ?? this.weight,
    roundness: roundness ?? this.roundness,
    optical: optical ?? this.optical,
  );

  bool get isDefault => weight == 400 && roundness == 50 && optical == 14;

  /// "Did the theme change", so a slider rebuilds the theme without rebuilding
  /// it for every unrelated notification.
  String get signature => '$weight|$roundness|$optical';
}

const defaultAlloFont = AlloFont();

/// The settings the styles being built should use.
///
/// A global rather than an inherited widget because styles are built all over
/// the tree, including in `buildTheme`, which has no `BuildContext`, and the
/// values are per-device rather than per-subtree. `AppState` owns the truth and
/// writes it here on load and on every change.
AlloFont currentAlloFont = defaultAlloFont;

/// Allo is only active when it is the chosen family. With the system font the
/// axes are meaningless, so [alloTs] returns styles untouched.
bool alloFontActive = false;

/// The weight a style asking for [styleWeight] renders at.
int effectiveAlloWeight(int styleWeight) {
  final shifted = currentAlloFont.weight + styleWeight - 400;
  if (shifted < 100) return 100;
  if (shifted > 900) return 900;
  return shifted;
}

/// The variations for a style whose own weight is [styleWeight].
List<FontVariation> alloVariations([int styleWeight = 400]) {
  final settings = currentAlloFont;
  return <FontVariation>[
    FontVariation('wght', effectiveAlloWeight(styleWeight).toDouble()),
    FontVariation('ROND', settings.roundness.toDouble()),
    FontVariation('opsz', settings.optical.toDouble()),
  ];
}

/// [style] with this app's Allo axes, derived from the weight it already asks
/// for. A style without a weight is treated as body text.
///
/// When the system font is selected this returns [style] unchanged, so the
/// system text is never given variations an engine would ignore.
TextStyle alloTs(TextStyle style) {
  if (!alloFontActive) return style;
  return style.copyWith(
    fontVariations: alloVariations(style.fontWeight?.value ?? 400),
  );
}

/// Every style in a [TextTheme] with the Allo axes, which is what carries the
/// weight slider into text that never names a weight of its own.
TextTheme withAlloStyles(TextTheme theme) {
  if (!alloFontActive) return theme;
  return TextTheme(
    displayLarge: _opt(theme.displayLarge),
    displayMedium: _opt(theme.displayMedium),
    displaySmall: _opt(theme.displaySmall),
    headlineLarge: _opt(theme.headlineLarge),
    headlineMedium: _opt(theme.headlineMedium),
    headlineSmall: _opt(theme.headlineSmall),
    titleLarge: _opt(theme.titleLarge),
    titleMedium: _opt(theme.titleMedium),
    titleSmall: _opt(theme.titleSmall),
    bodyLarge: _opt(theme.bodyLarge),
    bodyMedium: _opt(theme.bodyMedium),
    bodySmall: _opt(theme.bodySmall),
    labelLarge: _opt(theme.labelLarge),
    labelMedium: _opt(theme.labelMedium),
    labelSmall: _opt(theme.labelSmall),
  );
}

TextStyle? _opt(TextStyle? style) => style == null ? null : alloTs(style);

