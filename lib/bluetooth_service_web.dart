import 'bluetooth_service.dart';

/// Web stub for BluetoothService.
///
/// HC-05 / BT-05 are classic Bluetooth (BR/EDR) modules. Chrome's
/// Web Bluetooth API only supports BLE, so actual car communication
/// is not possible from the browser. This stub keeps the app
/// compilable and runnable on Chrome with graceful degradation.
class BluetoothServiceImpl implements BluetoothService {
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<List<Map<String, String>>> getBondedDevices() async {
    // Web Bluetooth cannot enumerate classic BT devices.
    return [];
  }

  @override
  Future<void> connect(String address, {void Function()? onDisconnected}) async {
    // No-op: classic Bluetooth is not available via Web Bluetooth API.
    throw UnsupportedError(
      'Classic Bluetooth (HC-05/BT-05) is not supported in the browser.\n'
      'Web Bluetooth only supports BLE devices.',
    );
  }

  @override
  Future<void> send(String command) async {
    // Silently ignore sends when not connected on web.
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> openSettings() async {
    // No system Bluetooth settings dialog on web.
  }

  @override
  void dispose() {}
}
