import 'package:airchat/app/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// What the attach button can send.
enum AttachmentChoice {
  gallery('Gallery', Icons.photo_library_rounded, Color(0xFF8E44C9)),
  camera('Camera', Icons.photo_camera_rounded, Color(0xFFD2386C)),
  document('Document', Icons.insert_drive_file_rounded, Color(0xFF5157AE)),
  audio('Audio', Icons.headphones_rounded, Color(0xFFD9622B));

  const AttachmentChoice(this.label, this.icon, this.color);

  final String label;
  final IconData icon;

  /// Each option keeps its own colour, as in other messengers, so it's
  /// found by colour as well as by name. White icons on all of them.
  final Color color;
}

/// The attach sheet: Gallery (photos and videos), Camera (phones),
/// Document and Audio as round coloured buttons. Completes with the choice,
/// or null if dismissed.
Future<AttachmentChoice?> showAttachmentSheet(
  BuildContext context, {
  required bool camera,
}) => showModalBottomSheet<AttachmentChoice>(
  context: context,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        runSpacing: Spacing.l,
        children: [
          for (final c in AttachmentChoice.values)
            if (c != AttachmentChoice.camera || camera)
              _Option(choice: c, onTap: () => Navigator.pop(context, c)),
        ],
      ),
    ),
  ),
);

/// Photo or video, after Camera in the attach sheet. Completes with
/// whether to record a video, or null if dismissed.
Future<bool?> showCameraChoice(BuildContext context) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, false),
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Record a video'),
              onTap: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: Spacing.s),
          ],
        ),
      ),
    );

class _Option extends StatelessWidget {
  const _Option({required this.choice, required this.onTap});

  final AttachmentChoice choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: Radii.largeAll,
    child: SizedBox(
      width: 80,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s),
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: choice.color,
                shape: BoxShape.circle,
              ),
              child: SizedBox.square(
                dimension: 56,
                child: Icon(choice.icon, color: Colors.white, size: 26),
              ),
            ),
            const SizedBox(height: Spacing.s),
            Text(choice.label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    ),
  );
}
