import 'fr.dart';

/// The selected interface language. Server content is never translated here.
class AppStrings {
  static String languageCode = 'en';

  static String resolve(String preference, String deviceLanguage) =>
      (preference == 'system' ? deviceLanguage : preference) == 'fr'
      ? 'fr'
      : 'en';
}

/// Substitutes arguments in one pass so braces in user content stay untouched.
String tr(String message, [List<Object?> arguments = const []]) {
  final translated = AppStrings.languageCode == 'fr'
      ? frenchMessages[message] ?? message
      : message;
  return translated.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
    final index = int.parse(match.group(1)!);
    return index < arguments.length ? '${arguments[index]}' : match.group(0)!;
  });
}
