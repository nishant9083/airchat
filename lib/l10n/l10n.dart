import 'package:airchat/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';

export 'package:airchat/l10n/app_localizations.dart';

/// `context.l10n.tabChats`: the app's strings in the current language.
/// See docs/architecture/localisation.md.
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
