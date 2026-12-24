import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:google_fonts/google_fonts.dart';

// Conditional import: mobile implementation on Android/iOS, web stub in Chrome.
import 'bluetooth_service_mobile.dart'
    if (dart.library.html) 'bluetooth_service_web.dart';
import 'esp32_cam_view.dart';

class LightColor {
  final String name;
  final Color color;
  final String frontCommand;
  final String backCommand;
  const LightColor(this.name, this.color, this.frontCommand, this.backCommand);
}

const List<LightColor> systemLightColors = [
  LightColor('Red', Color(0xFFFF2A6D), '1', '8'),
  LightColor('Green', Color(0xFF00FF00), '2', '9'),
  LightColor('Blue', Color(0xFF0055FF), '3', 'a'),
  LightColor('Yellow', Color(0xFFFFCC00), '4', 'd'),
  LightColor('Cyan', Color(0xFF00F0FF), '5', 'e'),
  LightColor('Magenta', Color(0xFFFF00FF), '6', 'f'),
  LightColor('White', Colors.white, '7', 'g'),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final BluetoothServiceImpl _bt = BluetoothServiceImpl();
  bool get isConnected => _bt.isConnected;

  // SYSTEM THEME COLORS (MODERN DARK CARD DESIGN)
  final Color _bgDark = const Color(0xFF0D0D0D);
  final Color _tacticalAmber = const Color(0xFFD4A843); // Warm golden amber
  final Color _tacticalGrey = const Color(0xFF1E1E1E); // Card background
  final Color _tacticalDarkGrey = const Color(0xFF151515);
  final Color _cardBg = const Color(0xFF1A1A1A); // Elevated card bg
  final Color _cardBorder = const Color(0xFF2A2A2A); // Subtle card borders
  final Color _redAccent = const Color(0xFFFF2A6D);
  final Color _amberAccent = const Color(0xFFD4A843);

  bool _lightsOn = false;
  bool _backLightsOn = false;
  int _frontColorIndex = 6; // Default White
  int _backColorIndex = 0;  // Default Red
  double _speed = 0.0;
  double _targetSpeed = 0.0;
  Timer? _speedTimer;
  String _lastCommand = "STOP"; // Track last command for hologram

  // ESP32-CAM State
  bool _camModeOn = false;
  String _camUrl = 'http://192.168.4.1:81/stream';
  bool _camStreaming = true;
  int _camRefreshKey = 0;

  // Cached GoogleFonts styles to avoid per-build allocations
  static final TextStyle _bebasTheStyle = GoogleFonts.bebasNeue(
    color: const Color(0xFFFF2D00),
    fontSize: 14,
    letterSpacing: 2,
  );
  static final TextStyle _bebasTitleStyle = GoogleFonts.bebasNeue(
    color: const Color(0xFFFF2D00),
    fontSize: 36,
    letterSpacing: -1,
    height: 0.9,
  );

  @override
  void initState() {
    super.initState();

    // Auto-connect attempt on startup
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attemptAutoConnect();
    });

    // Speed simulation timer — only triggers rebuild when speed actually changes
    _speedTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _speed == _targetSpeed) return;
      setState(() {
        if (_speed < _targetSpeed) {
          _speed = math.min(_speed + 5.0, _targetSpeed);
        } else {
          _speed = math.max(_speed - 10.0, _targetSpeed);
        }
      });
    });
  }

  @override
  void dispose() {
    isClosedByUser = true;
    _bt.dispose();
    _speedTimer?.cancel();
    _repeaterTimer?.cancel();
    super.dispose();
  }

  // --------------------------------------------------------------------------
  // BLUETOOTH LOGIC
  // --------------------------------------------------------------------------

  Future<void> _attemptAutoConnect() async {
    if (kIsWeb) return; // Classic BT auto-connect not available on web.

    // 1. Request Permissions (mobile only)
    await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();

    // 2. Get bonded devices
    List<Map<String, String>> devices = [];
    try {
      devices = await _bt.getBondedDevices();
    } catch (e) {
      debugPrint('Auto-connect Error: $e');
      return;
    }

    if (devices.isEmpty) return;

    // 3. Look for target module by name
    Map<String, String>? target;
    for (var d in devices) {
      final name = d['name'] ?? '';
      if (name.contains('HC-05') || name.contains('BT-05') || name.contains('BAT-BOT')) {
        target = d;
        break;
      }
    }

    if (target != null) {
      await _connectToAddress(target['address']!, target['name']!);
    }
  }

  Future<void> _connectToAddress(String address, String name) async {
    try {
      await _bt.connect(address, onDisconnected: () {
        if (!isClosedByUser) {
          debugPrint('RECONNECTING...');
          Future.delayed(
            const Duration(seconds: 2),
            () => _connectToAddress(address, name),
          );
        }
        if (mounted) setState(() {});
      });
      setState(() {
        isClosedByUser = false;
      });
    } catch (e) {
      debugPrint('Connect error: $e');
    }
  }

  Future<void> _handleBluetoothConnection() async {
    if (isConnected) {
      isClosedByUser = true;
      await _bt.disconnect();
      setState(() {});
      return;
    }

    // Web: show informative snackbar since classic BT is not supported.
    if (kIsWeb) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: _bgDark,
          content: Row(
            children: [
              Icon(Icons.bluetooth_disabled, color: _redAccent),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Classic Bluetooth (HC-05/BT-05) is not supported in browsers.\nRun the app on Android/iOS to connect to the car.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

    isClosedByUser = false;

    await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();

    List<Map<String, String>> devices = [];
    try {
      devices = await _bt.getBondedDevices();
    } catch (e) {
      debugPrint('Error getting devices: $e');
    }

    if (!mounted) return;
    Map<String, String>? selected = await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: _cardBg,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: _cardBorder, width: 1)),
          title: Text('ESTABLISH UPLINK',
              style: TextStyle(color: _tacticalAmber, fontFamily: 'Courier', fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: double.maxFinite,
            child: devices.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Text(
                      'NO TARGETS FOUND.\n\nPAIR DEVICE IN SYSTEM SETTINGS.',
                      style: TextStyle(color: Colors.white70),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: devices.length,
                    itemBuilder: (context, index) {
                      final device = devices[index];
                      return ListTile(
                        leading: Icon(Icons.radar, color: _tacticalAmber),
                        title: Text(device['name'] ?? 'UNKNOWN_UNIT',
                            style: const TextStyle(color: Colors.white)),
                        subtitle: Text(device['address'] ?? '',
                            style: TextStyle(color: Colors.white.withOpacity(0.5))),
                        onTap: () => Navigator.of(context).pop(device),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => _bt.openSettings(),
              child: Text('SYSTEM SETTINGS', style: TextStyle(color: _tacticalAmber)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('ABORT', style: TextStyle(color: _redAccent)),
            ),
          ],
        );
      },
    );

    if (selected != null) {
      await _connectToAddress(selected['address']!, selected['name']!);
    }
  }

  bool isClosedByUser = false;

  void _sendMessage(String message) async {
    if (isConnected) {
      await _bt.send(message);
      if (!kIsWeb) HapticFeedback.lightImpact();
    }
  }

  Timer? _repeaterTimer;

  void _startSending(String command) {
    setState(() => _lastCommand = command);
    _repeaterTimer?.cancel();
    _sendMessage(command);
    
    // Update target speed based on activity
    if ("FBLR".contains(command)) {
      _targetSpeed = 100.0;
    }

    _repeaterTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      _sendMessage(command);
    });
  }

  void _stopSending() {
    setState(() => _lastCommand = "STOP");
    _repeaterTimer?.cancel();
    _sendMessage('S');
    _targetSpeed = 0.0;
  }

  void _toggleLights() {
    setState(() {
      _lightsOn = !_lightsOn;
    });
    if (_lightsOn) {
      _sendMessage(systemLightColors[_frontColorIndex].frontCommand);
    } else {
      _sendMessage('w');
    }
  }

  void _toggleBackLights() {
    setState(() {
      _backLightsOn = !_backLightsOn;
    });
    if (_backLightsOn) {
      _sendMessage(systemLightColors[_backColorIndex].backCommand);
    } else {
      _sendMessage('x');
    }
  }

  void _setFrontColor(int index) {
      setState(() {
          _frontColorIndex = index;
      });
      if (_lightsOn) {
          _sendMessage(systemLightColors[index].frontCommand);
      }
  }

  void _setBackColor(int index) {
      setState(() {
          _backColorIndex = index;
      });
      if (_backLightsOn) {
          _sendMessage(systemLightColors[index].backCommand);
      }
  }

  void _showColorPickerHelper(BuildContext context, bool isFrontLight) {
    int currentIndex = isFrontLight ? _frontColorIndex : _backColorIndex;

    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: _cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: _cardBorder, width: 1),
          ),
          title: Text(
            isFrontLight ? 'FRONT COLOR' : 'BACK COLOR',
            textAlign: TextAlign.center,
            style: TextStyle(color: _tacticalAmber, fontFamily: 'Courier', fontWeight: FontWeight.bold, fontSize: 14),
          ),
          content: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: List.generate(systemLightColors.length, (index) {
              final lc = systemLightColors[index];
              final isSelected = index == currentIndex;
              return GestureDetector(
                onTap: () {
                  if (isFrontLight) {
                    _setFrontColor(index);
                  } else {
                    _setBackColor(index);
                  }
                  Navigator.of(ctx).pop();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 56, // Increased from 44
                  height: 56, // Increased from 44
                  decoration: BoxDecoration(
                    color: lc.color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? Colors.white : Colors.white24,
                      width: isSelected ? 4.0 : 2.0, // Increased border width
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: lc.color.withOpacity(isSelected ? 0.7 : 0.3),
                        blurRadius: isSelected ? 16 : 6,
                        spreadRadius: isSelected ? 3 : 1, // Increased glow spread
                      ),
                    ],
                  ),
                  child: isSelected
                      ? const Icon(Icons.check, color: Colors.black54, size: 28) // Increased icon size
                      : null,
                ),
              );
            }),
          ),
        );
      },
    );
  }

  // --------------------------------------------------------------------------
  // NEW UI BUILD
  // --------------------------------------------------------------------------

  int _currentMode = 0; // 0: Driving, 1: Neck, 2: Hand
  String? _activeNeckAxis; // 'pan' or 'tilt', null if free

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      body: Container(
        decoration: BoxDecoration(
          color: _bgDark,
        ),
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              // SIDEBAR NAVIGATION
              RepaintBoundary(child: _buildSidebar()),
              
              // MAIN CONTENT AREA: SAME TOP BAR + NORMAL OR CAM SPLIT BODY
              Expanded(
                child: Column(
                  children: [
                    _buildHeader(),
                    Expanded(
                      child: _camModeOn
                          ? _buildCamModeLayout()
                          : Container(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _buildCurrentLayout(),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: 80,
      margin: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _cardBorder, width: 0.5),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildSidebarButton(0, Icons.settings_input_antenna, "WHEELS"),
          _buildSidebarButton(2, Icons.front_hand, "HANDS"),
          _buildSidebarButton(1, Icons.videocam, "NECK"),
        ],
      ),
    );
  }

  Widget _buildSidebarButton(int index, IconData icon, String label) {
    bool isSelected = _currentMode == index;
    return GestureDetector(
      onTap: () => setState(() => _currentMode = index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon, 
            color: isSelected ? _tacticalAmber : Colors.white24,
            size: 28,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.lora(
              color: isSelected ? _tacticalAmber : Colors.white24,
              fontSize: 8,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          if (isSelected)
            Container(
              margin: const EdgeInsets.only(top: 6),
              width: 24,
              height: 3,
              decoration: BoxDecoration(
                color: _tacticalAmber,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: _camModeOn ? 14 : 16,
        vertical: _camModeOn ? 10 : 8,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: _camModeOn ? 16 : 20,
        vertical: _camModeOn ? 8 : 12,
      ),
      decoration: BoxDecoration(
        color: _camModeOn ? _cardBg.withOpacity(0.55) : _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _camModeOn ? Colors.white.withOpacity(0.12) : _cardBorder,
          width: _camModeOn ? 0.8 : 0.5,
        ),
        boxShadow: _camModeOn
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            flex: 2,
            child: Row(
              children: [
                 Container(
                   padding: const EdgeInsets.all(8),
                   decoration: BoxDecoration(
                     color: _tacticalAmber.withOpacity(0.12),
                     borderRadius: BorderRadius.circular(12),
                   ),
                   child: Icon(Icons.shield_outlined, color: _tacticalAmber, size: 22),
                 ),
                 const SizedBox(width: 16),
                 Flexible(
                   child: Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     mainAxisSize: MainAxisSize.min,
                     children: [
                       FittedBox(
                         fit: BoxFit.scaleDown,
                         child: Text(
                          "THE",
                          style: _bebasTheStyle,
                        ),
                       ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            "BATMOBILE",
                            style: _bebasTitleStyle,
                          ),
                        ),
                     ],
                   ),
                 ),
              ],
            ),
          ),
          Flexible(
            flex: 4,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                // Separate CAM toggle pill
                _buildCamTogglePill(),
                if (_camModeOn) ...[
                  const SizedBox(width: 10),
                  _buildCamControlsPill(),
                ],
                const SizedBox(width: 12),
                RobotHologram(
                  activeCommand: _lastCommand,
                  accentColor: _tacticalAmber,
                ),
                const SizedBox(width: 12),
                _buildStatusPill(Icons.battery_charging_full, "98%", color: _tacticalAmber),
                const SizedBox(width: 12),
                InteractivePowerButton(
                   isConnected: isConnected,
                   onTap: _handleBluetoothConnection,
                   activeColor: _tacticalAmber,
                   inactiveColor: _redAccent,
                ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildCamModeLayout() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // CAMERA BOX (aligned with header left edge & sidebar bottom)
          Expanded(
            flex: 4,
            child: RepaintBoundary(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: _tacticalAmber.withOpacity(0.75),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.45),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22.5),
                  child: Esp32CamView(
                    key: ValueKey('$_camUrl-$_camRefreshKey'),
                    streamUrl: _camUrl,
                    isStreaming: _camStreaming,
                    accentColor: _tacticalAmber,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // ALL TAB CONTROLS ON THE RIGHT (aligned with header right edge)
          Expanded(
            flex: 7,
            child: _buildCurrentLayout(),
          ),
        ],
      ),
    );
  }

  Widget _buildCamTogglePill() {
    return GestureDetector(
      onTap: () => setState(() {
        _camModeOn = !_camModeOn;
        if (_camModeOn) _camStreaming = true;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _camModeOn
              ? _tacticalAmber.withOpacity(0.18)
              : Colors.black.withOpacity(0.35),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _camModeOn
                ? _tacticalAmber.withOpacity(0.6)
                : Colors.white.withOpacity(0.1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: _camModeOn && _camStreaming ? _redAccent : Colors.white24,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              _camModeOn ? Icons.videocam : Icons.videocam_outlined,
              color: _camModeOn ? _tacticalAmber : Colors.white54,
              size: 16,
            ),
            const SizedBox(width: 5),
            Text(
              'CAM',
              style: TextStyle(
                color: _camModeOn ? _tacticalAmber : Colors.white54,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 34,
              height: 18,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: _camModeOn ? _tacticalAmber : Colors.white12,
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                alignment:
                    _camModeOn ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _camModeOn ? Colors.black : Colors.white54,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCamControlsPill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Wi-Fi / Camera Setup',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(Icons.wifi, color: _tacticalAmber, size: 17),
            onPressed: _showCameraSettingsDialog,
          ),
          IconButton(
            tooltip: _camStreaming ? 'Pause stream' : 'Resume stream',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(
              _camStreaming ? Icons.pause_circle_outline : Icons.play_circle_outline,
              color: Colors.white70,
              size: 17,
            ),
            onPressed: () => setState(() => _camStreaming = !_camStreaming),
          ),
          IconButton(
            tooltip: 'Reconnect stream',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: const Icon(Icons.refresh, color: Colors.white70, size: 17),
            onPressed: () => setState(() {
              _camStreaming = true;
              _camRefreshKey++;
            }),
          ),
          IconButton(
            tooltip: 'Camera URL',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(Icons.settings, color: _tacticalAmber, size: 17),
            onPressed: _showCameraSettingsDialog,
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentLayout() {
    switch (_currentMode) {
      case 1: return _buildNeckLayout();
      case 2: return _buildHandLayout();
      default: return _buildDrivingLayout();
    }
  }

  Widget _buildCameraPanel() {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _cardBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Camera Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _camStreaming ? _redAccent : Colors.white24,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ESP32-CAM',
                    style: TextStyle(
                      color: _tacticalAmber,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.4,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: _camStreaming ? 'Pause stream' : 'Resume stream',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(
                    _camStreaming ? Icons.pause_circle_outline : Icons.play_circle_outline,
                    color: Colors.white70,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _camStreaming = !_camStreaming),
                ),
                IconButton(
                  tooltip: 'Reconnect stream',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.refresh, color: Colors.white70, size: 18),
                  onPressed: () => setState(() {
                    _camStreaming = true;
                    _camRefreshKey++;
                  }),
                ),
                IconButton(
                  tooltip: 'Camera URL',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(Icons.settings, color: _tacticalAmber, size: 18),
                  onPressed: _showCameraSettingsDialog,
                ),
              ],
            ),
          ),
          // Camera Stream Viewport
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  color: Colors.black,
                  child: Esp32CamView(
                    key: ValueKey('$_camUrl-$_camRefreshKey'),
                    streamUrl: _camUrl,
                    isStreaming: _camStreaming,
                    accentColor: _tacticalAmber,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCameraSettingsDialog() async {
    final controller = TextEditingController(text: _camUrl);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: Material(
            color: _cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: _tacticalAmber.withValues(alpha: 0.45), width: 1),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.videocam, color: _tacticalAmber, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        hintText: 'http://192.168.4.1:81/stream',
                        hintStyle: const TextStyle(color: Colors.white24),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _cardBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _tacticalAmber),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text('CANCEL', style: TextStyle(color: _redAccent, fontSize: 12)),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _tacticalAmber,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
                    child: const Text('CONNECT', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (result != null && result.isNotEmpty) {
      setState(() {
        _camUrl = result;
        _camStreaming = true;
        _camRefreshKey++;
      });
    }
  }

  // --- 1. DRIVING MODE ---
  Widget _buildDrivingLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Calculate responsive sizes
        double h = constraints.maxHeight;
        double w = constraints.maxWidth;
        
        // Increase capsule size slightly as requested
        double dpadHeight = math.min(h * (_camModeOn ? 0.94 : 0.82), _camModeOn ? 320.0 : 280.0);
        double ratio = _camModeOn ? 1.7 : 2.2;
        double dpadWidth = dpadHeight * ratio; 
        
        // Clamp width if needed
        double maxW = w * (_camModeOn ? 0.78 : 0.7);
        if (dpadWidth > maxW) {
          dpadWidth = maxW;
          dpadHeight = dpadWidth / ratio;
        }

        return Row(
          mainAxisAlignment: _camModeOn
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start, // Changed from center to push everything up
          children: [
            // LEFT GROUP: Lights 
            Flexible(
              flex: 1,
              child: Align(
                alignment: const Alignment(0, -1.0), // Maximum lift to the top
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: EdgeInsets.zero, // Removed top padding to hit the highest point
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                      const Text("v1.1", style: TextStyle(color: Colors.white24, fontSize: 10, letterSpacing: 1)),
                      const SizedBox(height: 8),
                      _buildLightControl(
                        label: "FRONT LIGHT",
                        isOn: _lightsOn,
                        onToggle: _toggleLights,
                        currentColorIndex: _frontColorIndex,
                        onColorSelect: _setFrontColor,
                      ),
                      const SizedBox(height: 18),
                      _buildLightControl(
                        label: "BACK LIGHT",
                        isOn: _backLightsOn,
                        onToggle: _toggleBackLights,
                        currentColorIndex: _backColorIndex,
                        onColorSelect: _setBackColor,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

            // CENTER GROUP: Driving Control (Capsule)
            Flexible(
              flex: _camModeOn ? 3 : 4,
              child: Align(
                alignment: _camModeOn ? Alignment.centerRight : Alignment.center,
                child: _buildDPadControl(
                  onUp: () => _startSending('F'),
                  onDown: () => _startSending('B'),
                  onLeft: () => _startSending('L'),
                  onRight: () => _startSending('R'),
                  centerLabel: "",
                  size: dpadHeight, 
                ),
              ),
            ),

            if (!_camModeOn)
              const Flexible(
                flex: 1,
                child: SizedBox(width: 10),
              ),
          ],
        );
      },
    );
  }

  Widget _buildLightControl({
    required String label,
    required bool isOn,
    required VoidCallback onToggle,
    required int currentColorIndex,
    required Function(int) onColorSelect,
  }) {
    final activeColor = systemLightColors[currentColorIndex].color;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildSystemToggle(
          label: label,
          icon: isOn ? Icons.lightbulb : Icons.lightbulb_outline,
          isActive: isOn,
          onTap: onToggle,
          activeColor: activeColor,
          showLabel: false,
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            _showColorPickerHelper(context, label == "FRONT LIGHT");
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _cardBorder, width: 0.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: activeColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1),
                    boxShadow: [
                      BoxShadow(color: activeColor.withOpacity(0.6), blurRadius: 4)
                    ]
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  "COLORS",
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: TextStyle(
            color: isOn ? activeColor : Colors.white24,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }

  Widget _buildSystemToggle({
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
    required Color activeColor,
    bool showLabel = true,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16), // Increased padding
            decoration: BoxDecoration(
              color: isActive ? activeColor.withOpacity(0.15) : _cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isActive ? activeColor.withOpacity(0.6) : _cardBorder,
                width: 1,
              ),
              boxShadow: isActive ? [
                BoxShadow(color: activeColor.withOpacity(0.2), blurRadius: 12)
              ] : [
                BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 6, offset: const Offset(0, 2)),
              ],
            ),
            child: Icon(icon, color: isActive ? activeColor : Colors.white38, size: 26),
          ),
        ),
        if (showLabel) ...[
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: isActive ? activeColor : Colors.white24,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ],
      ],
    );
  }

  // --- 2. NECK MODE ---
  Widget _buildNeckLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        double dpadHeight = math.min(constraints.maxHeight * 0.9, 320.0);

        return Center(
          child: _buildDPadControl(
            onUp: () {
              if (_activeNeckAxis == null || _activeNeckAxis == 'tilt') {
                _activeNeckAxis = 'tilt';
                _startSending('i');
              }
            },
            onDown: () {
              if (_activeNeckAxis == null || _activeNeckAxis == 'tilt') {
                _activeNeckAxis = 'tilt';
                _startSending('k');
              }
            },
            onLeft: () {
              if (_activeNeckAxis == null || _activeNeckAxis == 'pan') {
                _activeNeckAxis = 'pan';
                _startSending('j');
              }
            },
            onRight: () {
              if (_activeNeckAxis == null || _activeNeckAxis == 'pan') {
                _activeNeckAxis = 'pan';
                _startSending('l');
              }
            },
            onUpRelease: () {
              if (_activeNeckAxis == 'tilt') {
                _activeNeckAxis = null;
                _stopSending();
              }
            },
            onDownRelease: () {
              if (_activeNeckAxis == 'tilt') {
                _activeNeckAxis = null;
                _stopSending();
              }
            },
            onLeftRelease: () {
              if (_activeNeckAxis == 'pan') {
                _activeNeckAxis = null;
                _stopSending();
              }
            },
            onRightRelease: () {
              if (_activeNeckAxis == 'pan') {
                _activeNeckAxis = null;
                _stopSending();
              }
            },
            upLabel: "UP",
            downLabel: "DOWN",
            leftLabel: "LEFT",
            rightLabel: "RIGHT",
            centerLabel: "",
            size: dpadHeight,
          ),
        );
      }
    );
  }


  Widget _buildHandLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Reduced overhead buffer to give more vertical space
        double overhead = 120.0; 
        double capsuleMaxH = (constraints.maxHeight - overhead).clamp(100.0, 400.0);
        
        // Final dpadHeight based on available space and aspect ratio
        double panelMaxW = (constraints.maxWidth / 2) * 0.85;
        double dpadHeight = math.min(capsuleMaxH, panelMaxW / 1.4);
        dpadHeight = dpadHeight.clamp(100.0, 180.0);
        
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildHandControlPanel(
                  label: "LEFT HAND",
                  onTopLeft: () => _startSending('u'),
                  onTopRight: () => _startSending('U'),
                  onBottomLeft: () => _startSending('o'),
                  onBottomRight: () => _startSending('O'),
                  onRelease: _stopSending,
                  size: dpadHeight,
                ),
                const SizedBox(width: 40),
                _buildHandControlPanel(
                  label: "RIGHT HAND",
                  onTopLeft: () => _startSending('V'),
                  onTopRight: () => _startSending('v'),
                  onBottomLeft: () => _startSending('P'),
                  onBottomRight: () => _startSending('p'),
                  onRelease: _stopSending,
                  size: dpadHeight,
                ),
              ],
            ),
          ),
        );
      }
    );
  }

  Widget _buildHandControlPanel({
    required String label,
    required VoidCallback onTopLeft,
    required VoidCallback onTopRight,
    required VoidCallback onBottomLeft,
    required VoidCallback onBottomRight,
    required VoidCallback onRelease,
    required double size,
  }) {
    double h = size * 1.8; // Increased height factor to provide more room
    double w = h * 0.7; 
    double buttonSize = w * 0.35; 
    
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Container(
            width: w,
            height: h,
            margin: const EdgeInsets.only(top: 10), 
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              color: _camModeOn ? _tacticalDarkGrey.withOpacity(0.45) : _tacticalDarkGrey,
              border: Border.all(
                color: _camModeOn ? Colors.white.withOpacity(0.15) : _cardBorder,
                width: _camModeOn ? 0.8 : 0.5,
              ),
              boxShadow: _camModeOn
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.5),
                        blurRadius: 20,
                        spreadRadius: 2,
                        offset: const Offset(0, 6),
                      ),
                    ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly, // Distribute rows evenly
              children: [
                // Top Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildGridButton("LIFT", Icons.arrow_upward, onTopLeft, onRelease, buttonSize),
                    _buildGridButton("GRIP", Icons.arrow_downward, onTopRight, onRelease, buttonSize),
                  ],
                ),
                // Bottom Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildGridButton("ELBOW", Icons.arrow_upward, onBottomLeft, onRelease, buttonSize),
                    _buildGridButton("ELBOW", Icons.arrow_downward, onBottomRight, onRelease, buttonSize),
                  ],
                ),
              ],
            ),
          ),
          // Label Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF151515), 
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _cardBorder, width: 0.5),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 4, offset: const Offset(0, 2)),
              ],
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _tacticalAmber,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridButton(String label, IconData icon, VoidCallback onPress, VoidCallback onRelease, double size) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 8), // Tighter coupling of label to its specific button
        _buildHandControlBtn(onPress, onRelease, icon, size),
      ],
    );
  }

  Widget _buildHandControlBtn(VoidCallback onPress, VoidCallback onRelease, IconData icon, double diameter) {
    return GestureDetector(
      onTapDown: (_) => onPress(),
      onTapUp: (_) => onRelease(),
      onTapCancel: () => onRelease(),
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          color: _tacticalAmber,
          shape: BoxShape.circle,
          boxShadow: [
            // Stronger, softer glow matching the image
            BoxShadow(
              color: _tacticalAmber.withOpacity(0.45), 
              blurRadius: 22, 
              spreadRadius: 2,
            ),
          ],
        ),
        child: Icon(icon, color: Colors.black.withOpacity(0.85), size: diameter * 0.55),
      ),
    );
  }

  // --- REUSABLE CONTROL WIDGETS ---

  Widget _buildStatusPill(IconData icon, String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cardBorder, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color ?? _tacticalAmber.withOpacity(0.8), size: 14),
          const SizedBox(width: 6),
          Text(text, style: GoogleFonts.lora(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildDPadControl({
    required VoidCallback onUp,
    required VoidCallback onDown,
    required VoidCallback onLeft,
    required VoidCallback onRight,
    VoidCallback? onUpRelease,
    VoidCallback? onDownRelease,
    VoidCallback? onLeftRelease,
    VoidCallback? onRightRelease,
    String centerLabel = "DRIVE",
    String upLabel = "FWD",
    String downLabel = "REV",
    String leftLabel = "LEFT",
    String rightLabel = "RIGHT",
    double size = 280, // Height
  }) {
    double h = size;
    double w = h * (_camModeOn ? 1.65 : 1.9);
    // Keep top+bottom <= 0.88*h so FWD and REV never overlap
    double buttonSize = h * 0.44;
    double centerSize = h * 0.22;
    
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        clipBehavior: Clip.none, 
        alignment: Alignment.center,
        children: [
          // Base Capsule
          Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24), // Matches header & camera box radius
              color: _tacticalDarkGrey,
              border: Border.all(
                color: _camModeOn ? _tacticalAmber.withOpacity(0.4) : _cardBorder,
                width: _camModeOn ? 1.0 : 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.5),
                  blurRadius: 20,
                  spreadRadius: 2,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
          ),
          
          // Evenly aligned buttons inside the capsule border with zero overlap
          Positioned(top: 6, child: _buildDPadBtn(upLabel, Icons.arrow_upward, onUp, onUpRelease, size: buttonSize)),
          Positioned(bottom: 6, child: _buildDPadBtn(downLabel, Icons.arrow_downward, onDown, onDownRelease, size: buttonSize)),
          Positioned(left: 16, child: _buildDPadBtn(leftLabel, Icons.arrow_back, onLeft, onLeftRelease, size: buttonSize)),
          Positioned(right: 16, child: _buildDPadBtn(rightLabel, Icons.arrow_forward, onRight, onRightRelease, size: buttonSize)),

          // Center removed to maximize space
        ],
      ),
    );
  }

  Widget _buildCrossPad({
    VoidCallback? onUp,
    VoidCallback? onDown,
    VoidCallback? onLeft,
    VoidCallback? onRight,
    VoidCallback? onUpRelease,
    VoidCallback? onDownRelease,
    VoidCallback? onLeftRelease,
    VoidCallback? onRightRelease,
    String centerLabel = "",
    String upLabel = "UP",
    String downLabel = "DOWN",
    String leftLabel = "LEFT",
    String rightLabel = "RIGHT",
    double size = 180, // Height
  }) {
    double h = size;
    double w = h * 1.6; // Decreased width
    double buttonSize = h * 0.60; // Huge increase from 0.45, almost fills height
    
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (centerLabel.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _cardBorder),
            ),
            child: Text(
              centerLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _tacticalAmber,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          width: w,
          height: h,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: w,
                height: h,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(40),
                  color: _tacticalDarkGrey,
                  border: Border.all(color: _cardBorder, width: 0.5),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 20, spreadRadius: 2, offset: const Offset(0, 5)),
                  ],
                ),
              ),
              
              // Re-aligned buttons perfectly to the edges
              if (onUp != null) Positioned(top: 0, child: _buildDPadBtn(upLabel, Icons.arrow_upward, onUp, onUpRelease, size: buttonSize)),
              if (onDown != null) Positioned(bottom: 0, child: _buildDPadBtn(downLabel, Icons.arrow_downward, onDown, onDownRelease, size: buttonSize)),
              if (onLeft != null) Positioned(left: 0, child: _buildDPadBtn(leftLabel, Icons.arrow_back, onLeft, onLeftRelease, size: buttonSize)),
              if (onRight != null) Positioned(right: 0, child: _buildDPadBtn(rightLabel, Icons.arrow_forward, onRight, onRightRelease, size: buttonSize)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDPadBtn(String label, IconData icon, VoidCallback onPress, VoidCallback? onRelease, {required double size}) {
    return SizedBox(
      width: size,
      height: size,
      child: TacticalCircularControl(
        label: label,
        icon: icon,
        onPressed: onPress,
        onReleased: onRelease ?? _stopSending,
        accentColor: _tacticalAmber,
      ),
    );
  }
}

// --------------------------------------------------------------------------
// REUSABLE COMPONENTS
// --------------------------------------------------------------------------

class TacticalStatBox extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final double progress;
  final Color accentColor;

  const TacticalStatBox({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.progress,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white10),
        boxShadow: [
          BoxShadow(color: accentColor.withOpacity(0.05), blurRadius: 10, spreadRadius: 1),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.lora(
              color: Colors.white54,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w300,
                  fontFamily: "Courier",
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Stack(
            children: [
              Container(
                height: 4,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              FractionallySizedBox(
                widthFactor: progress,
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: [
                      BoxShadow(color: accentColor.withOpacity(0.5), blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class TacticalCircularControl extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final VoidCallback onReleased;
  final Color accentColor;

  const TacticalCircularControl({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.onReleased,
    required this.accentColor,
  });

  @override
  State<TacticalCircularControl> createState() => _TacticalCircularControlState();
}

class _TacticalCircularControlState extends State<TacticalCircularControl> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        setState(() => _isPressed = true);
        widget.onPressed();
      },
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onReleased();
      },
      onTapCancel: () {
        setState(() => _isPressed = false);
        widget.onReleased();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          double h = constraints.maxHeight;
          double gap = h < 60 ? 1 : 4; 
          double textHeight = h * 0.15;
          textHeight = textHeight.clamp(8, 14);
          
          // Safety margin to prevent sub-pixel overflows
          double availableHeightForCircle = h - gap - textHeight - 2; // reduced margins slightly
          double diameter = math.min(availableHeightForCircle, constraints.maxWidth);
          diameter = diameter.clamp(14, 120); // increased base clamping
          
          double innerRingDiameter = diameter * 0.85; // tighter inner ring
          double buttonDiameter = diameter * 0.72; // Bold circle without overflowing box
          double iconSize = buttonDiameter * 0.58;

          return Container(
            constraints: constraints,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.max,
              children: [
                FittedBox(
                  fit: BoxFit.contain,
                  child: Text(
                    widget.label,
                    style: TextStyle( 
                      color: Colors.white54,
                      fontSize: textHeight,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                SizedBox(height: gap),
                AnimatedScale(
                  scale: _isPressed ? 0.92 : 1.0,
                  duration: const Duration(milliseconds: 100),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Removed the complex outer rings to make it a simpler, cleaner button
                      // matching the reference design.
                      Container(
                        width: buttonDiameter, height: buttonDiameter,
                        decoration: BoxDecoration(
                          color: widget.accentColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: widget.accentColor.withOpacity(_isPressed ? 0.6 : 0.2),
                              blurRadius: _isPressed ? 15 : 8,
                              spreadRadius: _isPressed ? 2 : 0,
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.icon,
                          color: Colors.black.withOpacity(0.8),
                          size: iconSize,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
      ),
    );
  }
}

class TacticalButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final Color accentColor;

  const TacticalButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 220,
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF2A2A2A)),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Removed corner brackets
            
            Text(
              label,
               style: GoogleFonts.lora(
                 color: accentColor,
                 fontWeight: FontWeight.w900,
                 letterSpacing: 3,
                 fontSize: 14,
               ),
            ),
          ],
        ),
      ),
    );
  }
}

class DarkCircleButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final VoidCallback onReleased;
  final Color accentColor;

  const DarkCircleButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.onReleased,
    this.accentColor = const Color(0xFFD4A843), // Default to structural amber
  });

  @override
  State<DarkCircleButton> createState() => _DarkCircleButtonState();
}

class _DarkCircleButtonState extends State<DarkCircleButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        setState(() => _isPressed = true);
        widget.onPressed();
      },
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onReleased();
      },
      onTapCancel: () {
        setState(() => _isPressed = false);
        widget.onReleased();
      },
      child: AnimatedScale(
        scale: _isPressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A), // Card color
            shape: BoxShape.circle,
            boxShadow: [
              // Subtle drop shadow for depth
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                offset: const Offset(0, 4),
                blurRadius: 12,
              ),
              // Active Glow
              if(_isPressed)
                BoxShadow(
                  color: widget.accentColor.withOpacity(0.3),
                  blurRadius: 15,
                  spreadRadius: 1,
                )
            ],
            border: Border.all(
              color: _isPressed 
                ? widget.accentColor.withOpacity(0.5)
                : const Color(0xFF2A2A2A), 
              width: 1.0
            ),
          ),
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon, 
                color: widget.accentColor, 
                size: 28
              ),
              const SizedBox(height: 2),
              Text(
                widget.label, 
                style: TextStyle(
                  color: Colors.white70, 
                  fontSize: 10, 
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5
                )
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InteractivePowerButton extends StatefulWidget {
  final bool isConnected;
  final VoidCallback onTap;
  final Color activeColor;
  final Color inactiveColor;

  const InteractivePowerButton({
    super.key,
    required this.isConnected,
    required this.onTap,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  State<InteractivePowerButton> createState() => _InteractivePowerButtonState();
}

class _InteractivePowerButtonState extends State<InteractivePowerButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final currentColor = widget.isConnected ? widget.activeColor : widget.inactiveColor;
    
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isPressed ? 0.9 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 70, height: 70,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF1A1A1A), // Soft dark card bg
            border: Border.all(
              color: currentColor.withOpacity(0.8), 
              width: 1.5
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
              if (_isPressed || widget.isConnected)
                BoxShadow(
                  color: currentColor.withOpacity(_isPressed ? 0.6 : 0.3), 
                  blurRadius: _isPressed ? 20 : 12,
                  spreadRadius: _isPressed ? 2 : 0
                ),
            ]
          ),
          child: Icon(
            widget.isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
            color: currentColor, 
            size: 30
          ),
        ),
      ),
    );
  }
}


class RobotHologram extends StatefulWidget {
  final String activeCommand;
  final Color accentColor;

  const RobotHologram({
    super.key,
    required this.activeCommand,
    required this.accentColor,
  });

  @override
  State<RobotHologram> createState() => _RobotHologramState();
}

class _RobotHologramState extends State<RobotHologram> with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  late AnimationController _rotationController;
  
  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);
    
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulseAnimation, _rotationController]),
        builder: (context, child) {
          return Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              shape: BoxShape.circle,
              border: Border.all(color: widget.accentColor.withOpacity(0.1)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // SCHEMATIC BACKGROUND
                _buildHighTechGrid(),

                // BATMAN SCHEMATIC (High-Fidelity 3D)
                CustomPaint(
                  size: const Size(80, 100),
                  painter: BatmanSchematicPainter(
                    accentColor: widget.accentColor,
                    activeCommand: widget.activeCommand,
                    pulseValue: _pulseAnimation.value,
                    rotationValue: _rotationController.value,
                  ),
                ),

                // SCANLINE
                _buildUltraSubtleScanline(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHighTechGrid() {
    return Opacity(
      opacity: 0.08,
      child: CustomPaint(
        size: const Size(150, 150),
        painter: HighTechBlueprintPainter(color: widget.accentColor),
      ),
    );
  }

  Widget _buildUltraSubtleScanline() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: -1.0, end: 1.0),
      duration: const Duration(seconds: 10),
      curve: Curves.linear,
      builder: (context, value, child) {
        return Positioned(
          top: 80 + (value * 75),
          child: Opacity(
            opacity: (0.2 - value.abs()).clamp(0, 0.2),
            child: Container(
              height: 0.5,
              width: 140,
              color: widget.accentColor.withOpacity(0.3),
            ),
          ),
        );
      },
    );
  }
}

class HighTechBlueprintPainter extends CustomPainter {
  final Color color;
  HighTechBlueprintPainter({required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..strokeWidth = 0.5..style = PaintingStyle.stroke;
    double center = size.width / 2;
    
    // Circular constraints
    canvas.drawCircle(Offset(center, center), center * 0.95, paint);
    canvas.drawCircle(Offset(center, center), center * 0.75, paint..strokeWidth = 0.3);
    
    // Crosshair
    canvas.drawLine(Offset(0, center), Offset(size.width, center), paint..color = color.withOpacity(0.2));
    canvas.drawLine(Offset(center, 0), Offset(center, size.height), paint..color = color.withOpacity(0.2));
    
    // Annotation glyphs (Simplified)
    final textStyle = TextStyle(color: color.withOpacity(0.5), fontSize: 6, fontWeight: FontWeight.bold);
    void drawTag(String text, double x, double y) {
      final tp = TextPainter(text: TextSpan(text: text, style: textStyle), textDirection: TextDirection.ltr);
      tp.layout();
      tp.paint(canvas, Offset(x, y));
    }
    
    drawTag("SEC: ALPHA", 10, center - 10);
    drawTag("LINK: STABLE", size.width - 45, center + 5);
    drawTag("SCM_V4.2", center + 5, 15);
    
    // Vector lines
    for (double i = 0; i < 360; i += 30) {
      double rad = i * math.pi / 180;
      canvas.drawLine(
        Offset(center + math.cos(rad) * center * 0.85, center + math.sin(rad) * center * 0.85),
        Offset(center + math.cos(rad) * center * 0.95, center + math.sin(rad) * center * 0.95),
        paint,
      );
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BatmanSchematicPainter extends CustomPainter {
  final Color accentColor;
  final String activeCommand;
  final double pulseValue;
  final double rotationValue;

  BatmanSchematicPainter({
    required this.accentColor,
    required this.activeCommand,
    required this.pulseValue,
    required this.rotationValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 180 Degree Oscillation
    final double oscillation = math.sin(rotationValue * 2 * math.pi);
    final double angle = oscillation * (math.pi / 2.2); 
    
    final double cosA = math.cos(angle), sinA = math.sin(angle);
    final double centerX = size.width * 0.5;
    final double topY = size.height * 0.15 + (math.sin(pulseValue * math.pi * 2) * 2);

    Offset project(double x, double y, double z) {
      double rx = x * cosA - z * sinA;
      double rz = x * sinA + z * cosA;
      double p = 350 / (350 + rz); 
      return Offset(centerX + rx * p, topY + y * p);
    }

    final techPaint = Paint()..color = accentColor.withOpacity(0.3)..style = PaintingStyle.stroke..strokeWidth = 0.5;
    final meshPaint = Paint()..color = accentColor.withOpacity(0.12)..style = PaintingStyle.stroke..strokeWidth = 0.2;
    final glowPaint = Paint()..color = accentColor..style = PaintingStyle.stroke..strokeWidth = 1.2;
    final fillPaint = Paint()..color = accentColor.withOpacity(0.05)..style = PaintingStyle.fill;

    void drawMeshBox(double x, double y, double z, double w, double h, double d, {bool internal = false}) {
      final List<List<double>> v = [
        [x-w/2, y, z-d/2], [x+w/2, y, z-d/2], [x+w/2, y+h, z-d/2], [x-w/2, y+h, z-d/2],
        [x-w/2, y, z+d/2], [x+w/2, y, z+d/2], [x+w/2, y+h, z+d/2], [x-w/2, y+h, z+d/2],
      ];
      final edges = [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]];
      
      final frontPath = Path();
      frontPath.moveTo(project(v[0][0], v[0][1], v[0][2]).dx, project(v[0][0], v[0][1], v[0][2]).dy);
      for(var i in [1,2,3]) { Offset p = project(v[i][0], v[i][1], v[i][2]); frontPath.lineTo(p.dx, p.dy); }
      frontPath.close();
      canvas.drawPath(frontPath, fillPaint);

      for (var e in edges) {
        canvas.drawLine(project(v[e[0]][0], v[e[0]][1], v[e[0]][2]), project(v[e[1]][0], v[e[1]][1], v[e[1]][2]), internal ? meshPaint : techPaint);
      }
    }

    // 1. MECHANICAL CORE (Visible Spine/Ribs)
    for (double i = 20; i < 80; i += 8) {
      drawMeshBox(0, i, 0, 8, 4, 6, internal: true);
      if (i > 30 && i < 60) {
        canvas.drawLine(project(-15, i, 2), project(15, i, 2), meshPaint);
      }
    }

    // 2. TORSO (Layered Plates)
    drawMeshBox(0, 20, 0, 42, 35, 18);
    drawMeshBox(0, 55, 0, 28, 12, 14);

    // BAT-SYMBOL
    const double symZ = -10.0;
    final symPath = Path();
    symPath.moveTo(project(0, 32, symZ).dx, project(0, 32, symZ).dy);
    symPath.lineTo(project(-15, 28, symZ).dx, project(-15, 28, symZ).dy);
    symPath.quadraticBezierTo(project(0, 22, symZ).dx, project(0, 22, symZ).dy, project(15, 28, symZ).dx, project(15, 28, symZ).dy);
    symPath.close();
    canvas.drawPath(symPath, glowPaint);
    canvas.drawPath(symPath, Paint()..color = accentColor.withOpacity(0.4)..style = PaintingStyle.fill);

    // 3. COWL
    drawMeshBox(0, 0, 0, 20, 22, 16);
    canvas.drawLine(project(-9, 2, -4), project(-12, -15, -4), techPaint);
    canvas.drawLine(project(9, 2, -4), project(12, -15, -4), techPaint);
    bool headActive = ["i", "k", "j", "l"].contains(activeCommand);
    canvas.drawOval(Rect.fromCenter(center: project(-5, 10, -8.1), width: 6, height: 2), glowPaint..color = headActive ? accentColor : accentColor.withOpacity(0.5));
    canvas.drawOval(Rect.fromCenter(center: project(5, 10, -8.1), width: 6, height: 2), glowPaint..color = headActive ? accentColor : accentColor.withOpacity(0.5));

    // 4. LIMBS
    void drawTechLimb(double x, double y, double z, double w, double h, double d, bool active) {
      drawMeshBox(x, y, z, w, h, d);
    }

    bool lAct = ["U", "D", "O", "C", "u", "o"].contains(activeCommand);
    drawTechLimb(-28, 22, 0, 12, 18, 12, lAct);
    drawTechLimb(-38, lAct ? 5 : 30, 0, 10, 25, 10, lAct);

    bool rAct = ["V", "E", "P", "Q", "v", "p"].contains(activeCommand);
    drawTechLimb(28, 22, 0, 12, 18, 12, rAct);
    drawTechLimb(38, rAct ? 5 : 30, 0, 10, 25, 10, rAct);

    bool wAct = ["F", "B", "L", "R"].contains(activeCommand);
    double walkOffset = wAct ? math.sin(pulseValue * math.pi * 4) * 8 : 0;
    
    drawTechLimb(-14, 65 + walkOffset, 0, 14, 45, 14, wAct);
    drawTechLimb(14, 65 - walkOffset, 0, 14, 45, 14, wAct);

    // CAPE
    for (double i = -1; i <= 1; i += 0.5) {
      double cx = i * 20, cy = 25, cz = 10;
      double ex = i * 60, ey = 120, ez = 20;
      canvas.drawLine(project(cx, cy, cz), project(ex, ey, ez), meshPaint);
    }
  }

  @override
  bool shouldRepaint(covariant BatmanSchematicPainter oldDelegate) {
    return oldDelegate.rotationValue != rotationValue || oldDelegate.pulseValue != pulseValue || oldDelegate.activeCommand != activeCommand;
  }
}





