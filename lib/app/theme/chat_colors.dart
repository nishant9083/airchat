import 'package:material_ui/material_ui.dart';

/// Colours specific to chat, derived from the colour scheme so they follow
/// the theme (brand or system colours, light or dark). Read them with
/// `ChatColors.of(context)`.
@immutable
class ChatColors extends ThemeExtension<ChatColors> {
  const ChatColors({
    required this.outgoingBubble,
    required this.onOutgoingBubble,
    required this.incomingBubble,
    required this.onIncomingBubble,
    required this.tickSent,
    required this.tickRead,
    required this.tickReadOnBubble,
    required this.online,
    required this.available,
    required this.failed,
  });

  /// Derives chat colours from [scheme].
  factory ChatColors.from(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return ChatColors(
      // A deep tone in both modes: the brand blue in light mode, a darker
      // container in dark mode (the light dark-mode primary glared), so
      // white text and a light read tick work on both.
      outgoingBubble: dark ? scheme.primaryContainer : scheme.primary,
      onOutgoingBubble: dark ? scheme.onPrimaryContainer : scheme.onPrimary,
      incomingBubble: scheme.surfaceContainerHigh,
      onIncomingBubble: scheme.onSurface,
      tickSent: scheme.onSurfaceVariant,
      tickRead: dark ? const Color(0xFF53BDEB) : const Color(0xFF0A7CC1),
      tickReadOnBubble: const Color(0xFF7FDBFF),
      online: dark ? const Color(0xFF6DD58C) : const Color(0xFF1E7D3A),
      available: scheme.tertiary,
      failed: scheme.error,
    );
  }

  /// Background and text of messages you sent.
  final Color outgoingBubble;
  final Color onOutgoingBubble;

  /// Background and text of messages you received.
  final Color incomingBubble;
  final Color onIncomingBubble;

  /// Status ticks under your messages: sent/delivered, and read.
  final Color tickSent;
  final Color tickRead;

  /// Read ✓✓ inside a sent bubble (and on photos), next to the time.
  final Color tickReadOnBubble;

  /// Presence dot: connected, or on the network but not connected.
  final Color online;
  final Color available;

  /// "Failed · Tap to retry".
  final Color failed;

  static ChatColors of(BuildContext context) =>
      Theme.of(context).extension<ChatColors>() ??
      ChatColors.from(Theme.of(context).colorScheme);

  @override
  ChatColors copyWith({
    Color? outgoingBubble,
    Color? onOutgoingBubble,
    Color? incomingBubble,
    Color? onIncomingBubble,
    Color? tickSent,
    Color? tickRead,
    Color? tickReadOnBubble,
    Color? online,
    Color? available,
    Color? failed,
  }) => ChatColors(
    outgoingBubble: outgoingBubble ?? this.outgoingBubble,
    onOutgoingBubble: onOutgoingBubble ?? this.onOutgoingBubble,
    incomingBubble: incomingBubble ?? this.incomingBubble,
    onIncomingBubble: onIncomingBubble ?? this.onIncomingBubble,
    tickSent: tickSent ?? this.tickSent,
    tickRead: tickRead ?? this.tickRead,
    tickReadOnBubble: tickReadOnBubble ?? this.tickReadOnBubble,
    online: online ?? this.online,
    available: available ?? this.available,
    failed: failed ?? this.failed,
  );

  @override
  ChatColors lerp(ChatColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return ChatColors(
      outgoingBubble: mix(outgoingBubble, other.outgoingBubble),
      onOutgoingBubble: mix(onOutgoingBubble, other.onOutgoingBubble),
      incomingBubble: mix(incomingBubble, other.incomingBubble),
      onIncomingBubble: mix(onIncomingBubble, other.onIncomingBubble),
      tickSent: mix(tickSent, other.tickSent),
      tickRead: mix(tickRead, other.tickRead),
      tickReadOnBubble: mix(tickReadOnBubble, other.tickReadOnBubble),
      online: mix(online, other.online),
      available: mix(available, other.available),
      failed: mix(failed, other.failed),
    );
  }
}
