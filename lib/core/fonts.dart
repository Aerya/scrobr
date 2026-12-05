import '../l10n/strings.dart';

const kAlloFontFamily = 'Allo';

class AppFont {
  const AppFont({required this.id, required String label, this.family})
    : _label = label;

  final String id;
  final String _label;
  String get label => tr(_label);
  final String? family;
}

const appFonts = [
  AppFont(id: 'system', label: 'System'),
  AppFont(id: 'allo', label: 'Allo', family: kAlloFontFamily),
];

AppFont appFontById(String? id) {
  for (final font in appFonts) {
    if (font.id == id) return font;
  }
  return appFonts.first;
}
