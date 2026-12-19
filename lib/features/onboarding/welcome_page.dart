import 'dart:async';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/l10n/l10n.dart';
import 'package:airchat/shared/widgets/airchat_logo.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Longest display name accepted; it travels in every discovery packet.
const maxDisplayNameLength = 40;

/// Checks a display name; returns an error message or null if it's fine.
String? validateDisplayName(BuildContext context, String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return context.l10n.nameEmpty;
  if (name.characters.length > maxDisplayNameLength) {
    return context.l10n.nameTooLong(maxDisplayNameLength);
  }
  return null;
}

/// The first-run flow: what AirChat is, your name, and (where the system
/// asks) notifications. Shown by the router until a name is saved.
///
/// See docs/features/onboarding.md.
class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    this.askNotifications,
    this.requestNotifications = NotificationUtil.requestPermission,
    this.saveName = _saveToSettings,
    this.onDone,
  });

  static Future<void> _saveToSettings(String name) =>
      HiveBoxes.settingsBox.put(SettingsKeys.displayName, name);

  /// Stores the chosen name; settings by default.
  final Future<void> Function(String name) saveName;

  /// Whether to show the notifications step; defaults to the platform.
  final bool? askNotifications;

  final Future<bool> Function() requestNotifications;

  /// Called after the name is saved; defaults to going home.
  final VoidCallback? onDone;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  int _step = 0;

  bool get _askNotifications =>
      widget.askNotifications ?? NotificationUtil.needsPermission;
  int get _steps => _askNotifications ? 3 : 2;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    await widget.saveName(_name.text.trim());
    if (_askNotifications) {
      setState(() => _step = 2);
    } else {
      _finish();
    }
  }

  Future<void> _allowNotifications() async {
    try {
      await widget.requestNotifications();
    } catch (_) {
      // Refused or unavailable: the app works without notifications.
    }
    _finish();
  }

  void _finish() {
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final Widget content = switch (_step) {
      0 => _Step(
        icon: Icons.wifi_tethering,
        hero: const AirChatLogo(size: 88),
        title: l10n.welcomeTitle,
        body: l10n.welcomeBody,
        extra: Column(
          children: [
            _Point(
              icon: Icons.cloud_off_outlined,
              text: l10n.welcomePointNoInternet,
            ),
            _Point(icon: Icons.lock_outline, text: l10n.welcomePointEncrypted),
            _Point(
              icon: Icons.router_outlined,
              text: l10n.welcomePointSameNetwork,
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => setState(() => _step = 1),
            child: Text(l10n.welcomeStart),
          ),
        ],
      ),
      1 => _Step(
        icon: Icons.badge_outlined,
        title: l10n.nameTitle,
        body: l10n.nameBody,
        extra: Form(
          key: _form,
          child: TextFormField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            maxLength: maxDisplayNameLength,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            decoration: InputDecoration(
              labelText: l10n.nameLabel,
              border: const OutlineInputBorder(),
            ),
            validator: (v) => validateDisplayName(context, v),
            onFieldSubmitted: (_) => unawaited(_saveName()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() => _step = 0),
            child: Text(l10n.backButton),
          ),
          FilledButton(
            onPressed: () => unawaited(_saveName()),
            child: Text(l10n.continueButton),
          ),
        ],
      ),
      _ => _Step(
        icon: Icons.notifications_active_outlined,
        title: l10n.notifyTitle,
        body: l10n.notifyBody,
        actions: [
          TextButton(onPressed: _finish, child: Text(l10n.notifyLater)),
          FilledButton(
            onPressed: () => unawaited(_allowNotifications()),
            child: Text(l10n.notifyAllow),
          ),
        ],
      ),
    };

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) setState(() => _step--);
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.xl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.stepOf(_step + 1, _steps),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: Spacing.s),
                    LinearProgressIndicator(
                      value: (_step + 1) / _steps,
                      borderRadius: Radii.smallAll,
                    ),
                    const SizedBox(height: Spacing.xl),
                    AnimatedSwitcher(
                      duration: Durations.medium2,
                      child: KeyedSubtree(key: ValueKey(_step), child: content),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
    this.extra,
    this.hero,
  });

  final IconData icon;

  /// Shown instead of [icon] (the logo on the first step).
  final Widget? hero;
  final String title;
  final String body;
  final Widget? extra;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child:
              hero ??
              CircleAvatar(
                radius: 40,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  icon,
                  size: 40,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
        ),
        const SizedBox(height: Spacing.xl),
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: Spacing.m),
        Text(
          body,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        if (extra != null) ...[const SizedBox(height: Spacing.xl), extra!],
        const SizedBox(height: Spacing.xl),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: Spacing.s,
          runSpacing: Spacing.s,
          children: actions,
        ),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Spacing.s),
    child: Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: Spacing.m),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}
