// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get tabChats => 'Chats';

  @override
  String get tabNearby => 'Nearby';

  @override
  String get tabCalls => 'Calls';

  @override
  String get welcomeTitle => 'Chat with devices around you';

  @override
  String get welcomeBody =>
      'AirChat sends messages, files and calls straight to other devices on the same network.';

  @override
  String get welcomePointNoInternet => 'No internet or account needed';

  @override
  String get welcomePointEncrypted =>
      'Messages and files are end-to-end encrypted';

  @override
  String get welcomePointSameNetwork =>
      'Both devices need to be on the same Wi-Fi or network';

  @override
  String get welcomeStart => 'Get started';

  @override
  String get nameTitle => 'What should others see?';

  @override
  String get nameBody =>
      'Your name is shown to devices on your network. You can change it later in Settings.';

  @override
  String get nameLabel => 'Your name';

  @override
  String get nameEmpty => 'Enter a name';

  @override
  String nameTooLong(int max) {
    return 'Use at most $max characters';
  }

  @override
  String get continueButton => 'Continue';

  @override
  String get backButton => 'Back';

  @override
  String get notifyTitle => 'Know when a message arrives';

  @override
  String get notifyBody =>
      'AirChat can tell you about new messages and incoming calls while it\'s in the background. Your system will ask you to allow this.';

  @override
  String get notifyAllow => 'Allow notifications';

  @override
  String get notifyLater => 'Not now';

  @override
  String stepOf(int step, int total) {
    return 'Step $step of $total';
  }

  @override
  String get troubleTitle => 'Can\'t see a device?';

  @override
  String get troubleOpen => 'Can\'t see a device?';

  @override
  String get troubleChecking => 'Checking this device…';

  @override
  String get troubleCheckAgain => 'Check again';

  @override
  String get troubleNoNetwork => 'Not connected to a network';

  @override
  String get troubleNoNetworkFix =>
      'Connect to Wi-Fi or Ethernet. AirChat only works on a local network.';

  @override
  String get troubleOnNetwork => 'Connected to a network';

  @override
  String troubleAddresses(String addresses) {
    return 'This device: $addresses';
  }

  @override
  String get troubleDiscoveryOff => 'Not looking for devices';

  @override
  String get troubleDiscoveryOffFix =>
      'Open Nearby to start looking. AirChat looks while it\'s open.';

  @override
  String get troubleDiscoveryOn => 'Looking for devices';

  @override
  String troubleFoundCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices found',
      one: '1 device found',
      zero: 'No devices found yet',
    );
    return '$_temp0';
  }

  @override
  String get troubleServerOk => 'Other devices can connect to this one';

  @override
  String troubleServerOkDetail(int port) {
    return 'AirChat answers on port $port.';
  }

  @override
  String get troubleServerProblem => 'Other devices can\'t connect to this one';

  @override
  String troubleServerPortFix(int port) {
    return 'Port $port couldn\'t be opened. Close other apps that may use it, or restart the device.';
  }

  @override
  String get troubleServerStuckFix =>
      'AirChat stopped answering connections. Close it completely and open it again.';

  @override
  String get troubleTipsTitle => 'Things to check on both devices';

  @override
  String get troubleTipSameNetwork =>
      'Both are on the same Wi-Fi: not a guest network, and not one on mobile data.';

  @override
  String get troubleTipSubnets =>
      'On a large network (office, campus) devices on different routers don\'t see each other. Connect once by address, or scan the range the other device is in; after that AirChat reconnects by itself.';

  @override
  String get troubleScanRange => 'Scan network range';

  @override
  String get troubleTipIsolation =>
      'The router doesn\'t isolate devices (\"AP isolation\" or \"client isolation\" is off). Public and office Wi-Fi often isolate.';

  @override
  String get troubleTipVpn =>
      'No VPN is running; it can hide the local network.';

  @override
  String get troubleTipOpen => 'AirChat is open on the other device.';

  @override
  String get troubleTipWindows =>
      'Windows: the network is set to Private, and AirChat is allowed through the firewall. On office PCs the network may be a Domain network, where the company\'s firewall rules apply.';

  @override
  String get troubleTipApple =>
      'iPhone, iPad and Mac: Local Network access is on for AirChat in Settings → Privacy.';

  @override
  String get troubleTipAndroid =>
      'Android: turn on Settings → Connection → Stay reachable, and exempt AirChat from battery optimisation (on Xiaomi, Huawei and Samsung also allow autostart / no sleeping).';

  @override
  String get troubleTipLinux =>
      'Linux: the firewall allows the AirChat ports (UDP 40401, TCP 40402).';

  @override
  String get troubleDirectTitle => 'Connect without discovery';

  @override
  String get troubleDirectBody =>
      'If the devices can reach each other but don\'t find each other, connect directly.';

  @override
  String get troubleConnectAddress => 'Connect by address';

  @override
  String get troubleScanCode => 'Scan a QR code';

  @override
  String get troubleShowCode => 'Show my QR code';
}
