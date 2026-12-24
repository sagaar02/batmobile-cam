import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';

import 'bluetooth_service.dart';

/// Mobile (Android/iOS) Bluetooth service using flutter_bluetooth_serial.
class BluetoothServiceImpl implements BluetoothService {
  BluetoothConnection? _connection;

  @override
  bool get isConnected => _connection != null && _connection!.isConnected;

  @override
  Future<List<Map<String, String>>> getBondedDevices() async {
    try {
      final devices = await FlutterBluetoothSerial.instance.getBondedDevices();
      return devices
          .map((d) => {
                'name': d.name ?? 'UNKNOWN',
                'address': d.address,
              })
          .toList();
    } catch (e) {
      debugPrint('getBondedDevices error: $e');
      return [];
    }
  }

  @override
  Future<void> connect(String address, {void Function()? onDisconnected}) async {
    _connection = await BluetoothConnection.toAddress(address);
    _connection!.input!.listen(null).onDone(() {
      _connection = null;
      onDisconnected?.call();
    });
  }

  @override
  Future<void> send(String command) async {
    if (isConnected) {
      _connection!.output.add(Uint8List.fromList(utf8.encode(command)));
      await _connection!.output.allSent;
    }
  }

  @override
  Future<void> disconnect() async {
    await _connection?.finish();
    _connection = null;
  }

  @override
  Future<void> openSettings() async {
    await FlutterBluetoothSerial.instance.openSettings();
  }

  @override
  void dispose() {
    _connection?.dispose();
    _connection = null;
  }
}
