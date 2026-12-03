
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/image_cache_service.dart';
import '../data/media_item.dart';
import '../providers/media_provider.dart';

class MediaGridItem extends ConsumerStatefulWidget {
  final MediaItem item;
  final VoidCallback? onTap;

  /// Selection mode is active, so a tap toggles selection instead of opening.
  final bool selectionMode;
  final bool selected;
  final ValueChanged<bool>? onSelectedChanged;

  /// Quick-download action shown as a hover button (normal mode only).
  final VoidCallback? onDownload;

  /// True while this item's quick download is running.
  final bool isDownloading;

  const MediaGridItem({
    super.key,
    required this.item,
    this.onTap,
    this.selectionMode = false,
    this.selected = false,
    this.onSelectedChanged,
    this.onDownload,
    this.isDownloading = false,
  });

  @override
  ConsumerState<MediaGridItem> createState() => _MediaGridItemState();
}

class _MediaGridItemState extends ConsumerState<MediaGridItem> {
  Uint8List? _imageBytes;
  bool _isLoading = true;
  bool _hasError = false;

  /// The server listed this capture but gave nothing we can fetch.
  bool _unavailable = false;

  /// Mouse is over the tile (desktop hover).
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(MediaGridItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _imageBytes = null;
      _isLoading = true;
      _hasError = false;
      _unavailable = false;
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    // An entry with no asset at all can never be shown or downloaded. The
    // gallery occasionally lists these; label them instead of spinning.
    if (widget.item.smallPreviewImage.trim().isEmpty) {
      setState(() {
        _hasError = true;
        _isLoading = false;
        _unavailable = true;
      });
      return;
    }

    final cookies = ref.read(cloudFrontCookiesProvider);
    if (cookies == null) {
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
      return;
    }

    final signedUrl = cookies.signUrl(widget.item.smallPreviewImage);

    try {
      final bytes = await ImageCacheService.instance.getImage(signedUrl);

      if (mounted) {
        setState(() {
          _imageBytes = bytes;
          _hasError = bytes == null;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Image load error: $e');
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    }
  }

  void _handleTap() {
    if (widget.selectionMode) {
      widget.onSelectedChanged?.call(!widget.selected);
      return;
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _handleTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _buildImage(),
            ),

            // Selection highlight / border
            if (widget.selected)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.colorScheme.primary, width: 3),
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                  ),
                ),
              ),

            // Video indicator
            if (widget.item.ugcType == MediaType.video)
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_circle_outline,
                        size: 16,
                        color: Colors.white,
                      ),
                      if (widget.item.videoDuration != null) ...[
                        const SizedBox(width: 4),
                        Text(
                          _formatDuration(widget.item.videoDuration!),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

            // Selection checkbox (top-right) in selection mode
            if (widget.selectionMode)
              Positioned(
                top: 6,
                right: 6,
                child: _SelectionBadge(selected: widget.selected),
              ),

            // Quick download on hover (normal mode only)
            if (!widget.selectionMode &&
                widget.onDownload != null &&
                (_hovering || widget.isDownloading))
              Positioned(
                top: 6,
                right: 6,
                child: _QuickDownloadButton(
                  busy: widget.isDownloading,
                  enabled: !_unavailable,
                  onPressed: widget.onDownload!,
                ),
              ),

            // Game name overlay
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.7),
                    ],
                  ),
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(8),
                  ),
                ),
                child: Text(
                  widget.item.sceTitleName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImage() {
    if (_isLoading) {
      return Container(
        color: Colors.grey[800],
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_unavailable) {
      return Container(
        color: Colors.grey[850],
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.hide_image_outlined, size: 20, color: Colors.white54),
                SizedBox(height: 4),
                Text(
                  'Unavailable',
                  style: TextStyle(color: Colors.white54, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_hasError || _imageBytes == null) {
      return Container(color: Colors.grey[800], child: const Icon(Icons.error));
    }

    return Image.memory(_imageBytes!, fit: BoxFit.cover);
  }

  String _formatDuration(double seconds) {
    final duration = Duration(seconds: seconds.round());
    final minutes = duration.inMinutes;
    final secs = duration.inSeconds % 60;
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }
}

class _SelectionBadge extends StatelessWidget {
  final bool selected;

  const _SelectionBadge({required this.selected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: selected ? theme.colorScheme.primary : Colors.black54,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white70, width: 1.5),
      ),
      padding: const EdgeInsets.all(2),
      child: Icon(
        selected ? Icons.check : Icons.circle_outlined,
        size: 16,
        color: Colors.white,
      ),
    );
  }
}

class _QuickDownloadButton extends StatelessWidget {
  final bool busy;
  final bool enabled;
  final VoidCallback onPressed;

  const _QuickDownloadButton({
    required this.busy,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: enabled ? 'Download' : 'Not available',
      child: Material(
        color: Colors.black.withValues(alpha: 0.65),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled && !busy ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    enabled ? Icons.download : Icons.block,
                    size: 16,
                    color: enabled ? Colors.white : Colors.white38,
                  ),
          ),
        ),
      ),
    );
  }
}
