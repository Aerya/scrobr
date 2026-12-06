# Localization and Crowdin pipeline — implementation blueprint

Status: **design only, not implemented**  
Current shipped state: French localization in v1.13.0, using the custom in-app `tr()` catalog  
Last updated: 2026-12-06

## Goal

Make Scrobr localizable without repeating the v1.13.0 70-file retrofit for every language.

The target is:

- one source catalog of English strings;
- Crowdin-managed translations;
- generated Flutter localization classes;
- Android string resources for notifications, actions and the widget;
- a language selector that can grow without hand-editing every screen;
- plural/ICU support and RTL readiness;
- CI coverage for missing keys, placeholder mismatches and untranslated strings.

Adding a new Latin-script language should become:

1. add the locale in Crowdin;
2. download the catalog;
3. add the locale to the supported list;
4. run tests;
5. review the generated PR.

It should not require touching every screen again.

## Current implementation (v1.13.0)

- `lib/l10n/strings.dart` — global `AppStrings.languageCode` and `tr(String, [args])`.
- `lib/l10n/fr.dart` — flat English-key → French-value map (986 entries).
- `lib/core/app_state.dart` — persists `languageCode` (`system`, `en`, `fr`) and calls `CalendarNotifications.setLanguage`.
- `lib/main.dart` — sets `MaterialApp.locale`, `supportedLocales: [en, fr]`, `GlobalMaterialLocalizations.delegates`, and `Intl.defaultLocale`.
- `lib/screens/settings_screen.dart` — language selector with system / English / French.
- `android/.../AppLanguage.kt` — reads `flutter.scrobr_language` and returns English or French for native strings.
- `CalendarNotifier.kt` / `CalendarWidgetProvider.kt` — hardcoded English/French pairs passed through `AppLanguage.text`.
- `test/localization_test.dart` — language resolution, catalog placeholder parity, stable API filter values, live language switching, persistence.

### Limitations of the current design

- Flat string map, no ICU plural/gender/select support.
- English source strings are the lookup keys; changing English text means changing the key and every call site.
- Hardcoded `Text('…')` calls are not detected; only explicit `tr()` calls are covered.
- No automated catalog coverage test in `main` (one existed on a temporary review branch).
- Non-widget code (`ApiClient`, actions, background-adjacent helpers) uses a global `tr()` rather than a context/localization object.
- Android native strings are hardcoded in Kotlin, not Android resources, so Crowdin cannot manage them.
- Locale resolution only knows `system`, `en`, `fr`.
- No RTL or long-string layout validation.
- No Crowdin configuration or CI download/generation job.

## Target architecture

### Flutter: ARB + `gen_l10n`

Use Flutter's official localization generation.

Source layout:

```text
lib/l10n/
  app_en.arb          # source of truth
  app_fr.arb          # Crowdin-managed
  app_es.arb          # future
  app_de.arb          # future
  l10n.yaml
  generated/          # generated, never hand-edited
```

`l10n.yaml`:

```yaml
arb-dir: lib/l10n
template-arb-file: app_en.arb
output-localization-file: app_localizations.dart
output-class: AppLocalizations
nullable-getter: false
```

Widget usage:

```dart
Text(AppLocalizations.of(context).settings)
```

For non-widget code, do not reach for `BuildContext`. Inject a small interface:

```dart
abstract interface class AppMessages {
  String get requestTimedOut;
  String networkError(Object error);
}
```

The generated `AppLocalizations` implements or adapts to this interface at the app root. Services such as `ApiClient` receive `AppMessages` instead of calling a global `tr()`.

This preserves testability and avoids a global static language.

### Locale registry and selector

- `supportedLocales` should be derived from the ARB files or from a generated constant list.
- The selector should show:
  - System language
  - Every generated locale, using its endonym (`English`, `Français`, `Español`, `Deutsch`, …)
- Persist `system` or a concrete locale code.
- Resolve regional variants explicitly (`pt-BR` vs `pt-PT`, `zh-Hans` vs `zh-Hant`) instead of a two-letter-only match.
- Keep a stable fallback to English.

### Android native: string resources

Replace hardcoded English/French pairs with Android resources:

```text
android/app/src/main/res/values/strings.xml
android/app/src/main/res/values-fr/strings.xml
android/app/src/main/res/values-es/strings.xml
```

Use `context.getString(R.string.calendar_releases)` etc.

For the app-selected locale, use one of:

1. `LocaleManager` (Android 13+) for per-app language; or
2. a locale-wrapped `Context` for notifications/widget rendering on older versions.

Crowdin can translate Android `strings.xml` directly, so native translations join the same pipeline.

Remove `AppLanguage.text()` and its hardcoded English/French map. `AppLanguage.locale()` may remain only to read the selected locale preference.

## Crowdin pipeline

### Crowdin project files

Source:

```text
lib/l10n/app_en.arb
android/app/src/main/res/values/strings.xml
```

Translated outputs:

```text
lib/l10n/app_<locale>.arb
android/app/src/main/res/values-<locale>/strings.xml
```

Do **not** point Crowdin at the current `fr.dart`; it is a hand-written Dart map, not a supported translation format.

### `crowdin.yml`

Illustrative configuration:

```yaml
project_id_env: CROWDIN_PROJECT_ID
api_token_env: CROWDIN_PERSONAL_TOKEN
preserve_hierarchy: true

files:
  - source: /lib/l10n/app_en.arb
    translation: /lib/l10n/app_%two_letters_code%.arb
    type: flutter

  - source: /android/app/src/main/res/values/strings.xml
    translation: /android/app/src/main/res/values-%android_code%/strings.xml
    type: android
```

Confirm Crowdin's current Flutter ARB and Android XML placeholders before implementation.

### GitHub Action

Add `.github/workflows/localization.yml`:

- trigger: `workflow_dispatch` and/or a schedule;
- checkout;
- set up Flutter;
- `crowdin download`;
- `flutter gen-l10n`;
- `dart format --output=none --set-exit-if-changed lib`;
- `flutter analyze`;
- `flutter test`;
- open a PR with the downloaded/generated files;
- never push translations directly to `main`.

Required repository secrets:

- `CROWDIN_PROJECT_ID`
- `CROWDIN_PERSONAL_TOKEN`

The action must not run on forked PRs with secrets.

### Translation flow

```text
English ARB / Android strings.xml
        ↓
Crowdin (translators, review, MT where allowed)
        ↓
download translations
        ↓
flutter gen-l10n
        ↓
PR: catalogs + generated Dart + Android XML
        ↓
CI tests + human review
        ↓
merge
```

## Adding a new language

1. Add the locale to the Crowdin project.
2. Translate `app_en.arb` and Android `strings.xml`.
3. Add `lib/l10n/app_<locale>.arb`.
4. Add `android/app/src/main/res/values-<locale>/strings.xml`.
5. Add the locale to the generated/static supported list.
6. Add it to the selector (if not derived automatically).
7. Run:
   - `flutter gen-l10n`
   - `flutter analyze`
   - `flutter test`
   - localization coverage/placeholder tests
   - RTL checks if applicable
8. Produce screenshots for the main screens at normal and 200% text.

For Spanish/German/Italian/Portuguese/Dutch this should be mostly configuration.

For Russian/Polish/Arabic/Hebrew, add plural/RTL work before considering it complete.

## Phases

### Phase 0 — Guardrails (small)

- Add a test that fails on untranslated literal `tr()` keys.
- Add a test that fails on ARB placeholder mismatches.
- Add a test that scans for obvious new hardcoded `Text('…')` strings in changed files.
- Document the localization rules in `AGENTS.md` or a contributor doc.

### Phase 1 — Migrate French to ARB/gen_l10n

- Create `app_en.arb` from the current English keys.
- Create `app_fr.arb` from `fr.dart`.
- Add `l10n.yaml`.
- Generate `AppLocalizations`.
- Replace `tr()` in widgets with `AppLocalizations.of(context)`.
- Keep a thin `AppMessages` adapter for non-widget services.
- Preserve `system` / `en` / `fr`, live switching and draft preservation.
- Move the existing localization tests to the generated API.
- Remove `fr.dart` and `strings.dart` only after parity tests pass.

Acceptance:

- No visible English/French behavior change.
- Existing localization tests pass.
- No `tr()` calls remain in widgets.
- `flutter gen-l10n` produces no untranslated-key warnings.

### Phase 2 — Android native resources

- Move notification, action and widget strings to `values/strings.xml`.
- Add `values-fr/strings.xml`.
- Replace `AppLanguage.text` calls with `getString`.
- Implement selected-locale context for notifications/widget.
- Test notifications and widget in English and French on a device.

Acceptance:

- Notification channel, actions and widget are localized from resources.
- No hardcoded English/French pairs remain in Kotlin.
- Changing language updates native labels without reinstall.

### Phase 3 — Crowdin integration

- Create the Crowdin project.
- Add `crowdin.yml`.
- Add the download/generate workflow.
- Verify a source-string change flows through Crowdin to a PR.
- Verify generated files are deterministic and formatted.

Acceptance:

- A test translation in Crowdin produces a PR.
- CI passes on that PR.
- No manual Dart catalog editing is required for translated strings.

### Phase 4 — Pilot language

Pick Spanish as the first new language.

- Add `app_es.arb` and `values-es/strings.xml`.
- Add the selector entry.
- Run tests and screenshots.
- Fix long-string/RTL issues found.

Acceptance:

- Spanish is selectable and persists.
- Main screens have no overflow at normal and 200% text.
- Notifications/widget use Spanish.
- No changes to unrelated screens are required.

### Phase 5 — Plurals, ICU and RTL

- Convert count messages to ICU plural in ARB:
  ```json
  "episodeCount": "{count, plural, =0{No episodes} one{1 episode} other{{count} episodes}}"
  ```
- Add gender/select where needed.
- Add RTL smoke tests for Arabic/Hebrew if those locales are planned.
- Check `Directionality`-sensitive layouts and icons.

### Phase 6 — Cleanup

- Delete the old custom catalog.
- Remove duplicate language lists.
- Document the translation review process.
- Add a release checklist item for new locales.

## Tests

### Required CI tests

- `flutter gen-l10n` succeeds.
- `flutter analyze`.
- `flutter test`.
- Every ARB key exists in every shipped locale.
- Every placeholder set matches the source.
- No empty translated values.
- No untranslated strings in changed UI files (heuristic).
- Stable API values are not localized (genres, categories, media types, query parameters).

### Widget/golden tests

At minimum, for each locale:

- Login
- Settings
- Discover
- Show details
- Library
- Notification test screen

Run at normal and 200% text scale. Capture screenshots/goldens.

### Android

- Notification channel name, title, body, actions.
- Next Up widget heading/empty state/date.
- Language change while notifications are scheduled.
- Restart persistence.

## Risks

| Risk | Mitigation |
|---|---|
| Crowdin translations are low quality or lack context | Translator review, screenshots, glossary, context notes |
| Flat string map cannot express plurals | ICU ARB before adding plural-heavy languages |
| Long translations overflow | Golden/screenshot tests at 200% |
| RTL layouts break | Directionality tests; mirror icons where needed |
| Android per-app locale differs by API level | Test API 33+ and older; use one documented strategy |
| Generated files create noisy PRs | Deterministic generation, format gate, separate translation PRs |
| Secrets exposed to forks | Never run Crowdin download on fork PRs; restrict workflow |
| English key changes break lookups | Stable message keys (e.g. `settingsTitle`) instead of English text as key |
| Server content gets translated accidentally | Never pass server strings through the catalog; only client-owned strings |
| Translation PR merges without review | Required checks + CODEOWNERS/reviewer |

## Decisions still open

1. Keep English text as ARB keys, or move to stable semantic keys?
   - Recommendation: stable semantic keys for long-term Crowdin use.
2. `gen_l10n` only, or keep a small adapter for services?
   - Recommendation: generated UI strings plus an injected `AppMessages` interface.
3. Android per-app locale: `LocaleManager`, custom context, or both?
   - Recommendation: `LocaleManager` on 33+, wrapped context fallback.
4. Which locales are actually planned?
   - This determines whether plural/RTL phases are required.
5. Crowdin review workflow: who approves translations?
6. Do we ship every Crowdin language automatically, or only reviewed locales?
   - Recommendation: only reviewed locales in `supportedLocales`.

## Acceptance criteria for the blueprint

This design is complete when:

- French still behaves exactly as in v1.13.0.
- A new Latin-script language can be added without touching screen files.
- Crowdin can update both Dart and Android strings through CI.
- Missing keys/placeholders fail CI.
- At least one non-French pilot locale ships.
- Notifications and widget follow the selected language.
- Plural/RTL support has a documented path.

## Explicit non-goals

- Translating server-provided titles, descriptions, genres or user content.
- Server-side changes.
- Machine-translating without review.
- Adding every Crowdin language automatically.
- A runtime string-swapping hack.
