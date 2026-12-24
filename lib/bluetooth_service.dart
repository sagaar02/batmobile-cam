/// Abstract Bluetooth service interface.
/// Platform-specific implementations live in:
///   - bluetooth_service_mobile.dart  (Android/iOS)
///   - bluetooth_service_web.dart     (Chrome/Web)
abstract class BluetoothService {
  bool get isConnected;

  /// Returns a list of paired/bonded devices as maps with 'name' and 'address'.
  Future<List<Map<String, String>>> getBondedDevices();

  /// Connect to the device at [address].
  Future<void> connect(String address, {void Function()? onDisconnected});

  /// Send a single-character command string to the connected device.
  Future<void> send(String command);

  /// Disconnect from the current device.
  Future<void> disconnect();

  /// Open platform system Bluetooth settings (no-op on web).
  Future<void> openSettings();

  /// Dispose of resources.
  void dispose();
}
