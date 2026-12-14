import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

import 'laser_protocol.dart';
import 'web_laser.dart';

enum LaserStatus { idle, scanning, connecting, connected, error }

class FoundLaser {
  FoundLaser(this.id, this.name, this.protocol, this.rssi);
  final String id;
  final String name;
  final LaserProtocol protocol;
  final int rssi;
}

/// Finds, connects to and listens to a Bluetooth laser meter.
///
/// Readings arrive on [readings] in metres. The UI decides which field a
/// reading fills.
class LaserService extends ChangeNotifier {
  LaserService({FlutterReactiveBle? ble}) : _bleOverride = ble;

  final FlutterReactiveBle? _bleOverride;

  /// Created on first use so the app (and tests) start without Bluetooth.
  late final FlutterReactiveBle _ble = _bleOverride ?? FlutterReactiveBle();
  final _readings = StreamController<double>.broadcast();

  Stream<double> get readings => _readings.stream;

  LaserStatus status = LaserStatus.idle;
  String? message;
  FoundLaser? device;
  double? lastReading;
  final Map<String, FoundLaser> found = {};

  StreamSubscription<DiscoveredDevice>? _scan;
  StreamSubscription<ConnectionStateUpdate>? _conn;
  final List<StreamSubscription<List<int>>> _subs = [];

  Future<bool> _ensurePermissions() async {
    // iOS asks on first use; browsers ask in their device chooser.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    final res = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse, // needed for scanning on Android 11 and older
    ].request();
    final scanOk =
        res[Permission.bluetoothScan]!.isGranted || res[Permission.locationWhenInUse]!.isGranted;
    return scanOk;
  }

  /// In a browser there's no background scan: the browser shows its own
  /// device chooser, which must be opened from a button press.
  bool get usesBrowserChooser => kIsWeb;

  /// False in browsers without Web Bluetooth (Safari, Firefox).
  bool get bluetoothAvailable => !kIsWeb || webBluetoothAvailable;

  WebLaserConnection? _web;

  Future<void> connectInBrowser() async {
    if (!webBluetoothAvailable) {
      _set(
        LaserStatus.error,
        'This browser can\'t use Bluetooth. Use Chrome or Edge, or type measurements in.',
      );
      return;
    }
    _set(LaserStatus.connecting, 'Pick your laser in the browser window…');
    try {
      final conn = await connectWebLaser(
        onData: (c, data) {
          final m = _web?.protocol.decode(c, data);
          if (m != null) {
            lastReading = m;
            _readings.add(m);
            notifyListeners();
          }
        },
        onDisconnected: () {
          _web = null;
          device = null;
          _set(LaserStatus.idle, 'Laser disconnected.');
        },
      );
      _web = conn;
      device = FoundLaser('web', conn.name, conn.protocol, 0);
      _set(LaserStatus.connected, 'Connected to ${conn.name}');
    } catch (e) {
      final msg = '$e';
      // Closing the chooser isn't an error worth shouting about.
      if (msg.contains('NotFoundError') || msg.contains('cancelled')) {
        _set(LaserStatus.idle, null);
      } else {
        _set(LaserStatus.error, 'Could not connect: $msg');
      }
    }
  }

  Future<void> startScan() async {
    if (usesBrowserChooser) return;
    await stopScan();
    found.clear();
    if (!await _ensurePermissions()) {
      _set(LaserStatus.error, 'Bluetooth permission was not granted.');
      return;
    }
    _set(LaserStatus.scanning, 'Press the Bluetooth button on your laser.');
    _scan = _ble
        .scanForDevices(withServices: const [], requireLocationServicesEnabled: false)
        .listen((d) {
          LaserProtocol? p = LaserProtocol.forName(d.name);
          for (final s in d.serviceUuids) {
            p ??= LaserProtocol.forService(s.toString());
          }
          if (p == null) return;
          found[d.id] = FoundLaser(d.id, d.name.isEmpty ? p.brand : d.name, p, d.rssi);
          notifyListeners();
        }, onError: (Object e) => _set(LaserStatus.error, 'Scan failed: $e'));
    Timer(const Duration(seconds: 20), () {
      if (status == LaserStatus.scanning) stopScan();
    });
  }

  Future<void> stopScan() async {
    await _scan?.cancel();
    _scan = null;
    if (status == LaserStatus.scanning) _set(LaserStatus.idle, null);
  }

  Future<void> connect(FoundLaser laser) async {
    await stopScan();
    await disconnect();
    device = laser;
    _set(LaserStatus.connecting, 'Connecting to ${laser.name}…');
    _conn = _ble
        .connectToDevice(id: laser.id, connectionTimeout: const Duration(seconds: 15))
        .listen((u) async {
          switch (u.connectionState) {
            case DeviceConnectionState.connected:
              try {
                await _subscribe(laser);
                _set(LaserStatus.connected, 'Connected to ${laser.name}');
              } catch (e) {
                _set(LaserStatus.error, 'Could not read from ${laser.name}: $e');
              }
            case DeviceConnectionState.disconnected:
              _cancelSubs();
              _set(LaserStatus.idle, '${laser.name} disconnected.');
            default:
              break;
          }
        }, onError: (Object e) => _set(LaserStatus.error, 'Connection failed: $e'));
  }

  Future<void> _subscribe(FoundLaser laser) async {
    _cancelSubs();
    final p = laser.protocol;
    final services = await _ble.getDiscoveredServices(laser.id);
    final service = services.where((s) => s.id.toString().toLowerCase() == p.serviceUuid);
    if (service.isEmpty) {
      throw StateError('laser service not found');
    }
    for (final c in service.first.characteristics) {
      final cid = c.id.toString().toLowerCase();
      if (!p.measurementCharacteristics.contains(cid)) continue;
      if (!(c.isNotifiable || c.isIndicatable)) continue;
      final q = QualifiedCharacteristic(
        characteristicId: c.id,
        serviceId: service.first.id,
        deviceId: laser.id,
      );
      _subs.add(
        _ble.subscribeToCharacteristic(q).listen((data) {
          final m = p.decode(cid, data);
          if (m != null) {
            lastReading = m;
            _readings.add(m);
            notifyListeners();
          }
        }),
      );
    }
    final cmd = p.enableCommand;
    if (cmd != null) {
      final q = QualifiedCharacteristic(
        characteristicId: Uuid.parse(cmd.$1),
        serviceId: Uuid.parse(p.serviceUuid),
        deviceId: laser.id,
      );
      await _ble.writeCharacteristicWithResponse(q, value: cmd.$2);
    }
  }

  void _cancelSubs() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  Future<void> disconnect() async {
    _web?.disconnect();
    _web = null;
    _cancelSubs();
    await _conn?.cancel(); // cancelling the connection stream disconnects
    _conn = null;
    if (status == LaserStatus.connected || status == LaserStatus.connecting) {
      _set(LaserStatus.idle, null);
    }
  }

  /// Lets the UI (and tests) feed a reading as if it came from the laser.
  @visibleForTesting
  void simulate(double metres) {
    lastReading = metres;
    _readings.add(metres);
    notifyListeners();
  }

  void _set(LaserStatus s, String? msg) {
    status = s;
    message = msg;
    notifyListeners();
  }

  @override
  void dispose() {
    _scan?.cancel();
    _conn?.cancel();
    _cancelSubs();
    _readings.close();
    super.dispose();
  }
}
