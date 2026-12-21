import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @tabChats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get tabChats;

  /// No description provided for @tabNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get tabNearby;

  /// No description provided for @tabCalls.
  ///
  /// In en, this message translates to:
  /// **'Calls'**
  String get tabCalls;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat with devices around you'**
  String get welcomeTitle;

  /// No description provided for @welcomeBody.
  ///
  /// In en, this message translates to:
  /// **'AirChat sends messages, files and calls straight to other devices on the same network.'**
  String get welcomeBody;

  /// No description provided for @welcomePointNoInternet.
  ///
  /// In en, this message translates to:
  /// **'No internet or account needed'**
  String get welcomePointNoInternet;

  /// No description provided for @welcomePointEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Messages and files are end-to-end encrypted'**
  String get welcomePointEncrypted;

  /// No description provided for @welcomePointSameNetwork.
  ///
  /// In en, this message translates to:
  /// **'Both devices need to be on the same Wi-Fi or network'**
  String get welcomePointSameNetwork;

  /// No description provided for @welcomeStart.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get welcomeStart;

  /// No description provided for @nameTitle.
  ///
  /// In en, this message translates to:
  /// **'What should others see?'**
  String get nameTitle;

  /// No description provided for @nameBody.
  ///
  /// In en, this message translates to:
  /// **'Your name is shown to devices on your network. You can change it later in Settings.'**
  String get nameBody;

  /// No description provided for @nameLabel.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get nameLabel;

  /// No description provided for @nameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Enter a name'**
  String get nameEmpty;

  /// No description provided for @nameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most {max} characters'**
  String nameTooLong(int max);

  /// No description provided for @continueButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueButton;

  /// No description provided for @backButton.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get backButton;

  /// No description provided for @notifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Know when a message arrives'**
  String get notifyTitle;

  /// No description provided for @notifyBody.
  ///
  /// In en, this message translates to:
  /// **'AirChat can tell you about new messages and incoming calls while it\'s in the background. Your system will ask you to allow this.'**
  String get notifyBody;

  /// No description provided for @notifyAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get notifyAllow;

  /// No description provided for @notifyLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get notifyLater;

  /// No description provided for @stepOf.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String stepOf(int step, int total);

  /// No description provided for @troubleTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t see a device?'**
  String get troubleTitle;

  /// No description provided for @troubleOpen.
  ///
  /// In en, this message translates to:
  /// **'Can\'t see a device?'**
  String get troubleOpen;

  /// No description provided for @troubleChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking this device…'**
  String get troubleChecking;

  /// No description provided for @troubleCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get troubleCheckAgain;

  /// No description provided for @troubleNoNetwork.
  ///
  /// In en, this message translates to:
  /// **'Not connected to a network'**
  String get troubleNoNetwork;

  /// No description provided for @troubleNoNetworkFix.
  ///
  /// In en, this message translates to:
  /// **'Connect to Wi-Fi or Ethernet. AirChat only works on a local network.'**
  String get troubleNoNetworkFix;

  /// No description provided for @troubleOnNetwork.
  ///
  /// In en, this message translates to:
  /// **'Connected to a network'**
  String get troubleOnNetwork;

  /// No description provided for @troubleAddresses.
  ///
  /// In en, this message translates to:
  /// **'This device: {addresses}'**
  String troubleAddresses(String addresses);

  /// No description provided for @troubleDiscoveryOff.
  ///
  /// In en, this message translates to:
  /// **'Not looking for devices'**
  String get troubleDiscoveryOff;

  /// No description provided for @troubleDiscoveryOffFix.
  ///
  /// In en, this message translates to:
  /// **'Open Nearby to start looking. AirChat looks while it\'s open.'**
  String get troubleDiscoveryOffFix;

  /// No description provided for @troubleDiscoveryOn.
  ///
  /// In en, this message translates to:
  /// **'Looking for devices'**
  String get troubleDiscoveryOn;

  /// No description provided for @troubleFoundCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No devices found yet} =1{1 device found} other{{count} devices found}}'**
  String troubleFoundCount(int count);

  /// No description provided for @troubleServerOk.
  ///
  /// In en, this message translates to:
  /// **'Other devices can connect to this one'**
  String get troubleServerOk;

  /// No description provided for @troubleServerOkDetail.
  ///
  /// In en, this message translates to:
  /// **'AirChat answers on port {port}.'**
  String troubleServerOkDetail(int port);

  /// No description provided for @troubleServerProblem.
  ///
  /// In en, this message translates to:
  /// **'Other devices can\'t connect to this one'**
  String get troubleServerProblem;

  /// No description provided for @troubleServerPortFix.
  ///
  /// In en, this message translates to:
  /// **'Port {port} couldn\'t be opened. Close other apps that may use it, or restart the device.'**
  String troubleServerPortFix(int port);

  /// No description provided for @troubleServerStuckFix.
  ///
  /// In en, this message translates to:
  /// **'AirChat stopped answering connections. Close it completely and open it again.'**
  String get troubleServerStuckFix;

  /// No description provided for @troubleTipsTitle.
  ///
  /// In en, this message translates to:
  /// **'Things to check on both devices'**
  String get troubleTipsTitle;

  /// No description provided for @troubleTipSameNetwork.
  ///
  /// In en, this message translates to:
  /// **'Both are on the same Wi-Fi: not a guest network, and not one on mobile data.'**
  String get troubleTipSameNetwork;

  /// No description provided for @troubleTipSubnets.
  ///
  /// In en, this message translates to:
  /// **'On a large network (office, campus) devices on different routers don\'t see each other. Connect once by address, or scan the range the other device is in; after that AirChat reconnects by itself.'**
  String get troubleTipSubnets;

  /// No description provided for @troubleScanRange.
  ///
  /// In en, this message translates to:
  /// **'Scan network range'**
  String get troubleScanRange;

  /// No description provided for @troubleTipIsolation.
  ///
  /// In en, this message translates to:
  /// **'The router doesn\'t isolate devices (\"AP isolation\" or \"client isolation\" is off). Public and office Wi-Fi often isolate.'**
  String get troubleTipIsolation;

  /// No description provided for @troubleTipVpn.
  ///
  /// In en, this message translates to:
  /// **'No VPN is running; it can hide the local network.'**
  String get troubleTipVpn;

  /// No description provided for @troubleTipOpen.
  ///
  /// In en, this message translates to:
  /// **'AirChat is open on the other device.'**
  String get troubleTipOpen;

  /// No description provided for @troubleTipWindows.
  ///
  /// In en, this message translates to:
  /// **'Windows: the network is set to Private, and AirChat is allowed through the firewall. On office PCs the network may be a Domain network, where the company\'s firewall rules apply.'**
  String get troubleTipWindows;

  /// No description provided for @troubleTipApple.
  ///
  /// In en, this message translates to:
  /// **'iPhone, iPad and Mac: Local Network access is on for AirChat in Settings → Privacy.'**
  String get troubleTipApple;

  /// No description provided for @troubleTipAndroid.
  ///
  /// In en, this message translates to:
  /// **'Android: turn on Settings → Connection → Stay reachable, and exempt AirChat from battery optimisation (on Xiaomi, Huawei and Samsung also allow autostart / no sleeping).'**
  String get troubleTipAndroid;

  /// No description provided for @troubleTipLinux.
  ///
  /// In en, this message translates to:
  /// **'Linux: the firewall allows the AirChat ports (UDP 40401, TCP 40402).'**
  String get troubleTipLinux;

  /// No description provided for @troubleDirectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect without discovery'**
  String get troubleDirectTitle;

  /// No description provided for @troubleDirectBody.
  ///
  /// In en, this message translates to:
  /// **'If the devices can reach each other but don\'t find each other, connect directly.'**
  String get troubleDirectBody;

  /// No description provided for @troubleConnectAddress.
  ///
  /// In en, this message translates to:
  /// **'Connect by address'**
  String get troubleConnectAddress;

  /// No description provided for @troubleScanCode.
  ///
  /// In en, this message translates to:
  /// **'Scan a QR code'**
  String get troubleScanCode;

  /// No description provided for @troubleShowCode.
  ///
  /// In en, this message translates to:
  /// **'Show my QR code'**
  String get troubleShowCode;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
