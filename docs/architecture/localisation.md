# Localisation

App strings live in ARB files and are compiled by Flutter's `gen-l10n`
(`flutter: generate: true` in `pubspec.yaml`, options in `l10n.yaml`).

| File | What |
|---|---|
| `lib/l10n/app_en.arb` | English, the template: every key with its text and placeholders |
| `lib/l10n/app_localizations*.dart` | Generated on `flutter pub get` / `flutter gen-l10n`; committed so analysis works without a build |
| `lib/l10n/l10n.dart` | `context.l10n` shortcut; import this file, not the generated one |

Material's own strings (dialog buttons, date pickers) come from
`material_ui`'s `GlobalMaterialLocalizations`, which the generated
`AppLocalizations.localizationsDelegates` already includes; no
`flutter_localizations` dependency is needed.

## Using a string

```dart
import 'package:airchat/l10n/l10n.dart';

Text(context.l10n.troubleTitle)
Text(context.l10n.troubleFoundCount(3))   // plurals and placeholders
```

Widget tests that build screens using `context.l10n` must give their
`MaterialApp` `AppLocalizations.localizationsDelegates` and
`supportedLocales` (see `home_shell_test.dart`).

## Adding a language

1. Copy `app_en.arb` to `app_<code>.arb` (for example `app_hi.arb`), set
   `"@@locale"` and translate the values; leave the `@key` metadata out.
2. Run `flutter gen-l10n`. The language is picked from the system locale.

## Status

Moved to ARB so far: the navigation tabs, the welcome flow and the
troubleshooter. The rest of the UI still has English literals and moves
over screen by screen; new screens must use ARB strings.
