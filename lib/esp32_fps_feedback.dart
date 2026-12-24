import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Sends measured stream FPS back to the ESP32-CAM so it can adapt quality.
Future<void> sendFPSFeedback(String streamUrl, double fps) async {
  final parsed = Uri.tryParse(streamUrl.trim());
  final host = (parsed != null && parsed.host.isNotEmpty)
      ? parsed.host
      : '192.168.1.50';

  final uri = Uri.parse(
    'http://$host/feedback?fps=${fps.toStringAsFixed(1)}',
  );

  try {
    final response = await http.get(uri).timeout(
      const Duration(seconds: 2),
    );

    if (response.statusCode != 200) {
      debugPrint('FPS feedback rejected: ${response.statusCode}');
    }
  } catch (e) {
    debugPrint('FPS feedback error: $e');
  }
}
