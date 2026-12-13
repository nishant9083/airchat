import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:material_ui/material_ui.dart';

// Global service to manage the overlay
class DraggableOverlayService {
  static final DraggableOverlayService _instance =
      DraggableOverlayService._internal();
  factory DraggableOverlayService() => _instance;
  DraggableOverlayService._internal();

  OverlayEntry? _overlayEntry;
  Offset _position = Offset(900, 400);
  bool _isVisible = false;

  /// Shows the floating call window for [user] in [overlay] (the root
  /// navigator's overlay, so it stays above every page).
  void showOverlay(CallPeer user, {required OverlayState? overlay}) {
    if (_isVisible || overlay == null) return;

    _overlayEntry = OverlayEntry(
      builder: (context) => DraggableOverlayPositioned(
        user: user,
        position: _position,
        onPositionChanged: (newPosition) {
          _position = newPosition;
          // Rebuild overlay to update position
          _overlayEntry?.markNeedsBuild();
        },
        onClose: hideOverlay,
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      overlay.insert(_overlayEntry!);
      _isVisible = true;
    });
  }

  void hideOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _isVisible = false;
  }
}
