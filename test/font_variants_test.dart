import 'dart:ui' show FontVariation;

import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/font_variants.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:scrobr/core/allo_typography.dart';

List<double> values(List<FontVariation> variations) =>
    variations.map((v) => v.value).toList();

void main() {
  tearDown(() {
    currentAlloFont = defaultAlloFont;
    alloFontActive = false;
  });

  test('defaults match the pre-slider static faces', () {
    const font = defaultAlloFont;
    expect(font.weight, 400);
    expect(font.roundness, 50);
    expect(font.optical, 14);
    expect(font.isDefault, isTrue);
    expect(font.signature, '400|50|14');
  });

  test('a style weight is offset by the base and clamped', () {
    currentAlloFont = const AlloFont(weight: 300);
    expect(effectiveAlloWeight(400), 300);
    expect(effectiveAlloWeight(800), 700);
    expect(effectiveAlloWeight(1200), 900);

    currentAlloFont = const AlloFont(weight: 900);
    expect(effectiveAlloWeight(400), 900);
    expect(effectiveAlloWeight(100), 600);
  });

  test('variations carry all three axes', () {
    currentAlloFont = const AlloFont(weight: 500, roundness: 80, optical: 24);
    expect(values(alloVariations(700)), [800, 80, 24]);
  });

  test('styles are untouched while the system font is active', () {
    const base = TextStyle(fontWeight: FontWeight.w800, fontSize: 20);
    expect(identical(alloTs(base), base), isTrue);
  });

  test('styles get their own weight once Allo is active', () {
    alloFontActive = true;
    currentAlloFont = const AlloFont(weight: 400, roundness: 50, optical: 14);
    final style = alloTs(const TextStyle(fontWeight: FontWeight.w800));
    expect(values(style.fontVariations!), [800, 50, 14]);
    // The declared weight stays, so the hierarchy is unchanged for the engine.
    expect(style.fontWeight, FontWeight.w800);
  });

  test('a theme-wide map covers every style', () {
    alloFontActive = true;
    final theme = withAlloStyles(
      const TextTheme(
        bodyLarge: TextStyle(fontWeight: FontWeight.w400),
        titleLarge: TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    expect(values(theme.bodyLarge!.fontVariations!), [400, 50, 14]);
    expect(values(theme.titleLarge!.fontVariations!), [700, 50, 14]);
    expect(theme.bodySmall, isNull);
  });

  testWidgets('the drop-in Text widget still renders its data', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Text('Allo', textDirection: TextDirection.ltr)),
    );
    expect(find.text('Allo'), findsOneWidget);
  });
}
