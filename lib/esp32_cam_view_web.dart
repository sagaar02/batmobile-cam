import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Web MJPEG stream viewer using a native HTML <img> element.
class Esp32CamView extends StatefulWidget {
  final String streamUrl;
  final bool isStreaming;
  final Color accentColor;

  const Esp32CamView({
    super.key,
    required this.streamUrl,
    required this.isStreaming,
    required this.accentColor,
  });

  @override
  State<Esp32CamView> createState() => _Esp32CamViewState();
}

class _Esp32CamViewState extends State<Esp32CamView> {
  static int _viewCounter = 0;
  late String _viewType;
  bool _loaded = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _registerView();
  }

  @override
  void didUpdateWidget(covariant Esp32CamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl ||
        oldWidget.isStreaming != widget.isStreaming) {
      _registerView();
    }
  }

  void _registerView() {
    _viewCounter++;
    _viewType = 'esp32-cam-view-$_viewCounter';
    _loaded = false;
    _hasError = false;
    final url = widget.streamUrl.trim();
    final streaming = widget.isStreaming;

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final img = web.HTMLImageElement()
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'cover'
        ..style.border = 'none'
        ..style.opacity = '0';
      img.onLoad.listen((_) {
        img.style.opacity = '1';
        if (mounted) setState(() { _loaded = true; _hasError = false; });
      });
      img.onError.listen((_) {
        img.style.opacity = '0';
        if (mounted) setState(() { _loaded = false; _hasError = true; });
      });
      if (streaming && url.isNotEmpty) {
        img.src = url;
      }
      return img;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isStreaming) {
      return _buildTopStatusPill(
        icon: Icons.videocam_off_outlined,
        text: 'CAM PAUSED',
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        HtmlElementView(
          key: ValueKey(_viewType),
          viewType: _viewType,
        ),
        if (!_loaded)
          IgnorePointer(
            child: _buildTopStatusPill(
              icon: _hasError ? Icons.wifi_off : Icons.videocam_outlined,
              text: _hasError
                  ? 'NO SIGNAL • ${widget.streamUrl}'
                  : 'WAITING FOR ${widget.streamUrl}',
            ),
          ),
      ],
    );
  }

  Widget _buildTopStatusPill({required IconData icon, required String text}) {
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.accentColor.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: widget.accentColor, size: 16),
              const SizedBox(width: 8),
              Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
