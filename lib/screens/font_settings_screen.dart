import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/font_variants.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// **Settings → Appearance → Font.**
///
/// The three sliders only exist for Allo: it is the one bundled face with
/// variation axes. The system font has nothing to adjust, so the customisers
/// disappear when it is selected.
class FontSettingsScreen extends StatefulWidget {
  const FontSettingsScreen({super.key});

  @override
  State<FontSettingsScreen> createState() => _FontSettingsScreenState();
}

class _FontSettingsScreenState extends State<FontSettingsScreen> {
  void _apply(AppState app, AlloFont font, {required bool save}) {
    // `save` is false mid-drag so the preview follows the finger without a
    // preference write per frame.
    unawaited(app.setAlloFont(font, save: save));
  }

  @override
  Widget build(BuildContext context) {
    final app = ScrobScope.of(context);
    final font = app.alloFont;
    final allo = app.fontId == 'allo';
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Font")),
        actions: [
          TextButton(
            onPressed: allo && !font.isDefault
                ? () async {
                    await app.resetAlloFont();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(tr("Allo reset to default"))),
                      );
                  }
                : null,
            child: Text(tr("Reset")),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SegmentedTabs<String>(
            segments: [
              ButtonSegment(value: 'system', label: Text(tr("System"))),
              ButtonSegment(value: 'allo', label: Text(tr("Allo"))),
            ],
            selected: {app.fontId},
            onSelectionChanged: (value) => app.setFont(value.first),
          ),
          const SizedBox(height: 14),
          if (!allo)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                tr(
                  "The system font has no adjustable axes. Choose Allo to set "
                  "its weight, roundness and optical size.",
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: kMuted,
                  height: 1.5,
                ),
              ),
            )
          else ...[
            _FontPreview(font: font),
            const SizedBox(height: 16),
            _AxisSlider(
              label: tr("Weight"),
              value: font.weight.toDouble(),
              min: 100,
              max: 900,
              divisions: 16,
              low: tr("Thin"),
              high: tr("Black"),
              valueLabel: '${font.weight}',
              hint: tr(
                "Moves every style together, so headings stay heavier than "
                "body text at any setting.",
              ),
              onChanged: (v) =>
                  _apply(app, font.copyWith(weight: v.round()), save: false),
              onChangeEnd: (v) =>
                  _apply(app, font.copyWith(weight: v.round()), save: true),
            ),
            _AxisSlider(
              label: tr("Roundness"),
              value: font.roundness.toDouble(),
              min: 0,
              max: 100,
              divisions: 10,
              low: tr("Sharp"),
              high: tr("Round"),
              valueLabel: '${font.roundness}',
              hint: tr(
                "Rounds the corners of capitals, a and digits. At body sizes "
                "that is about a pixel, so watch the sample above rather than "
                "the screen.",
              ),
              onChanged: (v) =>
                  _apply(app, font.copyWith(roundness: v.round()), save: false),
              onChangeEnd: (v) =>
                  _apply(app, font.copyWith(roundness: v.round()), save: true),
            ),
            _AxisSlider(
              label: tr("Optical size"),
              value: font.optical.toDouble(),
              min: 9,
              max: 32,
              divisions: 23,
              low: tr("Small"),
              high: tr("Display"),
              valueLabel: '${font.optical}',
              hint: tr(
                "Spacing only, never shapes: small sizes are drawn for body "
                "text, 32 for headlines.",
              ),
              onChanged: (v) =>
                  _apply(app, font.copyWith(optical: v.round()), save: false),
              onChangeEnd: (v) =>
                  _apply(app, font.copyWith(optical: v.round()), save: true),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Icon(
                    font.isDefault
                        ? Icons.check_circle_outline_rounded
                        : Icons.tune_rounded,
                    size: 16,
                    color: font.isDefault ? kGreen : kAccentSoft,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      font.isDefault
                          ? tr("Default Allo, as Scrobr shipped it")
                          : tr("Custom Allo · {0} / {1} / {2}", [
                              font.weight,
                              font.roundness,
                              font.optical,
                            ]),
                      style: const TextStyle(fontSize: 11.5, color: kMuted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A live sample: the same weights the app uses, so the sliders are judged on
/// real text rather than on a single word.
class _FontPreview extends StatelessWidget {
  const _FontPreview({required this.font});

  final AlloFont font;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: panelDecoration(radius: kRadiusLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Aa',
                style: const TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    tr("Preview"),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: kMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            tr("Your library, at a glance"),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            tr("Dune: Part Two · 2h 46m · 8.5 · Watched 12 Mar 2026"),
            style: const TextStyle(fontSize: 13, color: kBody, height: 1.4),
          ),
          const SizedBox(height: 2),
          Text(
            tr("0123456789 ½ ¼ 1/2 → — ? ¿ & @"),
            style: const TextStyle(fontSize: 13, color: kMuted, height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                tr("SemiBold"),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                tr("Bold"),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                tr("Black"),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AxisSlider extends StatelessWidget {
  const _AxisSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.low,
    required this.high,
    required this.valueLabel,
    required this.hint,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String low;
  final String high;
  final String valueLabel;
  final String hint;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                valueLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: kAccentSoft,
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Text(
                  low,
                  style: const TextStyle(fontSize: 10.5, color: kMuted),
                ),
                const Spacer(),
                Text(
                  high,
                  style: const TextStyle(fontSize: 10.5, color: kMuted),
                ),
              ],
            ),
          ),
          if (hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
              child: Text(
                hint,
                style: const TextStyle(
                  fontSize: 11,
                  color: kMuted,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
