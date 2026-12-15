import 'laser_protocol.dart';

/// True when this browser can talk to Bluetooth devices.
bool get webBluetoothAvailable => false;

/// A laser connected through the browser.
class WebLaserConnection {
  WebLaserConnection._();
  String get name => '';
  LaserProtocol get protocol => throw UnsupportedError('Web Bluetooth');
  void disconnect() {}
}

/// Opens the browser's device chooser and connects to the picked laser.
Future<WebLaserConnection> connectWebLaser({
  required void Function(String characteristic, List<int> data) onData,
  required void Function() onDisconnected,
}) => throw UnsupportedError('Web Bluetooth is not available here.');
