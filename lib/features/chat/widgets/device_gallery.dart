import 'dart:async';

import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

/// The phone's photos and videos, newest first, three to a row, after
/// [leading] tiles (the camera, "All photos"). Asks for access the first
/// time; with access refused it shows why and [fallback] (what was shared in
/// AirChat); with some photos allowed (Android 14+, iPhone) it offers to
/// change which.
class DeviceGallery extends StatefulWidget {
  const DeviceGallery({
    super.key,
    required this.controller,
    required this.leading,
    required this.orderOf,
    required this.onToggle,
    required this.fallback,
  });

  final ScrollController? controller;
  final List<Widget> leading;

  /// 1-based place in the send order, or 0.
  final int Function(AssetEntity) orderOf;
  final void Function(AssetEntity) onToggle;

  /// Tiles shown when there's no access.
  final List<Widget> fallback;

  @override
  State<DeviceGallery> createState() => _DeviceGalleryState();
}

const _pageSize = 60;

const _permission = PermissionRequestOption(
  androidPermission: AndroidPermission(
    type: RequestType.common,
    mediaLocation: false,
  ),
);

class _DeviceGalleryState extends State<DeviceGallery> {
  PermissionState? _access;
  AssetPathEntity? _all;
  final _assets = <AssetEntity>[];
  var _loading = false;
  var _end = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from Settings or the "select photos" screen: look again.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_reload()));
    PhotoManager.addChangeCallback(_changed);
    unawaited(PhotoManager.startChangeNotify());
    unawaited(_request());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    PhotoManager.removeChangeCallback(_changed);
    unawaited(PhotoManager.stopChangeNotify());
    super.dispose();
  }

  void _changed(MethodCall _) => unawaited(_reload());

  Future<void> _request() async {
    try {
      final access = await PhotoManager.requestPermissionExtend(
        requestOption: _permission,
      );
      if (!mounted) return;
      setState(() => _access = access);
      if (access.hasAccess) await _reload();
    } catch (e) {
      log('Gallery access: $e');
      if (mounted) setState(() => _access = PermissionState.denied);
    }
  }

  Future<void> _reload() async {
    try {
      final access = await PhotoManager.getPermissionState(
        requestOption: _permission,
      );
      if (!mounted) return;
      if (!access.hasAccess) {
        setState(() {
          _access = access;
          _assets.clear();
        });
        return;
      }
      final paths = await PhotoManager.getAssetPathList(
        onlyAll: true,
        filterOption: FilterOptionGroup(
          orders: [const OrderOption(type: OrderOptionType.createDate)],
        ),
      );
      final first = paths.isEmpty
          ? const <AssetEntity>[]
          : await paths.first.getAssetListPaged(page: 0, size: _pageSize);
      if (!mounted) return;
      setState(() {
        _access = access;
        _all = paths.firstOrNull;
        _assets
          ..clear()
          ..addAll(first);
        _end = first.length < _pageSize;
      });
    } catch (e) {
      log('Gallery: $e');
    }
  }

  Future<void> _more() async {
    final all = _all;
    if (all == null || _loading || _end) return;
    _loading = true;
    try {
      final next = await all.getAssetListPaged(
        page: _assets.length ~/ _pageSize,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _assets.addAll(next);
        _end = next.length < _pageSize;
      });
    } catch (e) {
      log('Gallery page: $e');
    } finally {
      _loading = false;
    }
  }

  Future<void> _allowMore() async {
    if (_access == PermissionState.limited) {
      await PhotoManager.presentLimited(type: RequestType.common);
      await _reload();
    } else if (_access == PermissionState.denied ||
        _access == PermissionState.restricted) {
      // A refused prompt isn't shown again: Settings is the way.
      final again = await PhotoManager.requestPermissionExtend(
        requestOption: _permission,
      );
      if (again.hasAccess) {
        await _reload();
      } else {
        await PhotoManager.openSetting();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    final has = access?.hasAccess ?? false;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) unawaited(_more());
        return false;
      },
      child: CustomScrollView(
        controller: widget.controller,
        slivers: [
          if (access == PermissionState.limited)
            SliverToBoxAdapter(
              child: _Banner(
                text: 'AirChat can see only the photos you chose.',
                action: 'Manage',
                onAction: _allowMore,
              ),
            ),
          if (access != null && !has)
            SliverToBoxAdapter(
              child: _Banner(
                text: 'Allow access to show your photos and videos here.',
                action: 'Allow',
                onAction: _allowMore,
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 3,
                crossAxisSpacing: 3,
              ),
              delegate: SliverChildListDelegate([
                ...widget.leading,
                if (has)
                  for (final a in _assets)
                    _AssetTile(
                      key: ValueKey(a.id),
                      asset: a,
                      order: widget.orderOf(a),
                      onTap: () => widget.onToggle(a),
                    )
                else if (access != null)
                  ...widget.fallback,
              ]),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Spacing.s)),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.action,
    required this.onAction,
  });

  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.s, 0, Spacing.s, Spacing.s),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: Radii.largeAll,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Spacing.l,
            Spacing.xs,
            Spacing.xs,
            Spacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              TextButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A photo or video from the phone, with its place in the send order.
class _AssetTile extends StatefulWidget {
  const _AssetTile({
    super.key,
    required this.asset,
    required this.order,
    required this.onTap,
  });

  final AssetEntity asset;
  final int order;
  final VoidCallback onTap;

  @override
  State<_AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<_AssetTile> {
  late final Future<Uint8List?> _thumb = widget.asset.thumbnailDataWithSize(
    const ThumbnailSize.square(240),
    quality: 80,
  );

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    final video = asset.type == AssetType.video;
    final picked = widget.order > 0;
    return SelectableMediaTile(
      label: video ? 'Video' : 'Photo',
      order: widget.order,
      onTap: widget.onTap,
      picture: FutureBuilder(
        future: _thumb,
        builder: (context, snap) {
          final bytes = snap.data;
          return bytes == null
              ? const SizedBox.expand()
              : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
        },
      ),
      corner: video ? _DurationChip(asset.videoDuration, dim: picked) : null,
    );
  }
}

class _DurationChip extends StatelessWidget {
  const _DurationChip(this.duration, {this.dim = false});

  final Duration duration;
  final bool dim;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.videocam_rounded, size: 12, color: Colors.white),
          const SizedBox(width: 3),
          Text(
            formatDuration(duration),
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

/// A square picture that can be picked: it shrinks a little when picked
/// and shows its place in the send order in the corner.
class SelectableMediaTile extends StatelessWidget {
  const SelectableMediaTile({
    super.key,
    required this.label,
    required this.order,
    required this.onTap,
    required this.picture,
    this.corner,
  });

  final String label;
  final int order;
  final VoidCallback onTap;
  final Widget picture;

  /// Shown at the bottom start, such as a video's length.
  final Widget? corner;

  @override
  Widget build(BuildContext context) {
    final picked = order > 0;
    return Semantics(
      button: true,
      selected: picked,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPadding(
                duration: Durations.short3,
                curve: Easing.standard,
                padding: EdgeInsets.all(picked ? Spacing.s : 0),
                child: ClipRRect(
                  borderRadius: picked ? Radii.smallAll : BorderRadius.zero,
                  child: ExcludeSemantics(child: picture),
                ),
              ),
              if (corner != null)
                PositionedDirectional(
                  start: picked ? 12 : 6,
                  bottom: picked ? 12 : 6,
                  child: corner!,
                ),
              PositionedDirectional(
                top: 6,
                end: 6,
                child: OrderBadge(order: order, onImage: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A picked item's place in the send order, or an empty ring.
class OrderBadge extends StatelessWidget {
  const OrderBadge({super.key, required this.order, this.onImage = false});

  final int order;

  /// Over a picture: a white ring on a dark tint, so it shows on any photo.
  final bool onImage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final picked = order > 0;
    return AnimatedContainer(
      duration: Durations.short3,
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: picked
            ? scheme.primary
            : (onImage ? Colors.black26 : Colors.transparent),
        border: Border.all(
          width: 2,
          color: onImage
              ? Colors.white
              : (picked ? scheme.primary : scheme.outline),
        ),
      ),
      child: picked
          ? Text(
              '$order',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w600,
              ),
            )
          : null,
    );
  }
}
