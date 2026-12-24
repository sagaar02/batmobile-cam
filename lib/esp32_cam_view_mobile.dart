import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'esp32_fps_feedback.dart';

/// Fast, low-allocation MJPEG stream viewer for Android/iOS ESP32-CAM streams.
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
  HttpClient? _client;
  StreamSubscription<List<int>>? _subscription;
  Timer? _fpsTimer;
  int _frameCount = 0;
  Uint8List? _currentFrame;
  String? _error;
  bool _connecting = false;
  DateTime _lastFrameTime = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    if (widget.isStreaming) {
      _startStream();
    }
  }

  @override
  void didUpdateWidget(covariant Esp32CamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl ||
        oldWidget.isStreaming != widget.isStreaming) {
      _stopStream();
      if (widget.isStreaming) {
        _startStream();
      }
    }
  }

  @override
  void dispose() {
    _stopStream();
    super.dispose();
  }

  void _stopStream() {
    _fpsTimer?.cancel();
    _fpsTimer = null;
    _frameCount = 0;
    _subscription?.cancel();
    _subscription = null;
    _client?.close(force: true);
    _client = null;
  }

  Future<void> _startStream() async {
    if (widget.streamUrl.trim().isEmpty) return;
    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      final uri = Uri.parse(widget.streamUrl.trim());
      _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final request = await _client!.getUrl(uri);
      final response = await request.close();

      if (response.statusCode != 200) {
        if (mounted) {
          setState(() {
            _connecting = false;
            _error = 'HTTP ${response.statusCode}';
          });
        }
        return;
      }

      final builder = BytesBuilder(copy: false);
      Uint8List data = Uint8List(0);
      int jpegStart = -1;
      int scanPos = 0;

      _frameCount = 0;
      _fpsTimer?.cancel();
      _fpsTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!mounted || !widget.isStreaming) return;
        final fps = _frameCount / 2.0;
        _frameCount = 0;
        if (fps > 0) {
          sendFPSFeedback(widget.streamUrl, fps);
        }
      });

      _subscription = response.listen(
        (chunk) {
          builder.add(chunk);
          data = builder.takeBytes();
          if (data.length > 512 * 1024 && jpegStart == -1) {
            // Safety cap if stream sends non-JPEG garbage
            data = Uint8List(0);
            scanPos = 0;
            return;
          }

          int offset = 0;
          Uint8List? latestFrame;

          while (true) {
            if (jpegStart == -1) {
              final searchFrom = scanPos > offset ? scanPos : offset;
              jpegStart = _findMarker(data, 0xFF, 0xD8, searchFrom);
              if (jpegStart == -1) {
                scanPos = data.length > 1 ? data.length - 1 : 0;
                break;
              }
              scanPos = jpegStart + 2;
            }

            final jpegEnd = _findMarker(data, 0xFF, 0xD9, scanPos);
            if (jpegEnd == -1) {
              scanPos = data.length > 1 ? data.length - 1 : offset;
              break;
            }

            latestFrame = Uint8List.sublistView(data, jpegStart, jpegEnd + 2);
            offset = jpegEnd + 2;
            jpegStart = -1;
            scanPos = offset;
          }

          if (offset > 0) {
            if (offset < data.length) {
              builder.add(Uint8List.sublistView(data, offset));
              if (jpegStart != -1) jpegStart -= offset;
              scanPos = (scanPos - offset).clamp(0, data.length - offset);
            } else {
              jpegStart = -1;
              scanPos = 0;
            }
          } else {
            builder.add(data);
          }

          if (latestFrame != null && mounted) {
            _frameCount++;
            final now = DateTime.now();
            if (now.difference(_lastFrameTime).inMilliseconds >= 16) {
              _lastFrameTime = now;
              setState(() {
                _currentFrame = Uint8List.fromList(latestFrame!);
                _connecting = false;
                _error = null;
              });
            }
          }
        },
        onError: (_) {
          if (mounted) {
            setState(() {
              _connecting = false;
              _error = 'Stream lost';
            });
          }
        },
        onDone: () {
          if (mounted && widget.isStreaming) {
            setState(() {
              _connecting = false;
              _error = 'Disconnected';
            });
          }
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Cannot reach camera';
        });
      }
    }
  }

  int _findMarker(Uint8List data, int b1, int b2, int start) {
    final len = data.length - 1;
    for (int i = start; i < len; i++) {
      if (data[i] == b1 && data[i + 1] == b2) return i;
    }
    return -1;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isStreaming) {
      return _buildPlaceholder(Icons.videocam_off_outlined, 'CAM PAUSED');
    }
    if (_error != null) {
      return _buildPlaceholder(Icons.wifi_off, _error!);
    }
    if (_currentFrame == null || _connecting) {
      return _buildTopStatusPill(
        leading: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: widget.accentColor,
          ),
        ),
        text: 'CONNECTING...',
      );
    }

    return Image.memory(
      _currentFrame!,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
  }

  Widget _buildPlaceholder(IconData icon, String text) {
    return _buildTopStatusPill(
      leading: Icon(icon, color: widget.accentColor, size: 16),
      text: text,
    );
  }

  Widget _buildTopStatusPill({required Widget leading, required String text}) {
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
              leading,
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
