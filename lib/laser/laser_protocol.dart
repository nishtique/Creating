import 'dart:typed_data';

/// Describes how to talk to one family of Bluetooth laser meters.
///
/// Kept free of any Bluetooth plugin types so the decoding can be unit
/// tested without a device.
abstract class LaserProtocol {
  const LaserProtocol();

  String get brand;

  /// Primary GATT service the meter exposes.
  String get serviceUuid;

  /// Characteristics to subscribe to (notify or indicate).
  List<String> get measurementCharacteristics;

  /// Optional (characteristic, bytes) to write after subscribing, to switch
  /// the meter into a mode where it pushes readings.
  (String, List<int>)? get enableCommand => null;

  /// Whether an advertised device name looks like this meter family.
  bool matchesName(String name);

  /// Returns a distance in metres, or null if the packet isn't a distance.
  double? decode(String characteristicUuid, List<int> data);

  static const all = <LaserProtocol>[LeicaDistoProtocol(), BoschGlmProtocol()];

  static LaserProtocol? forName(String name) {
    for (final p in all) {
      if (p.matchesName(name)) return p;
    }
    return null;
  }

  static LaserProtocol? forService(String uuid) {
    final u = uuid.toLowerCase();
    for (final p in all) {
      if (p.serviceUuid == u) return p;
    }
    return null;
  }
}

double _float32le(List<int> data, int offset) =>
    ByteData.sublistView(Uint8List.fromList(data.sublist(offset, offset + 4)))
        .getFloat32(0, Endian.little);

bool _plausible(double m) => m.isFinite && m > 0 && m < 300;

/// Leica DISTO with Bluetooth Smart (D2, D110, D510, D810, S910, X3, X4...).
///
/// The DISTO service pushes the last distance as a little-endian float32 in
/// metres on the distance characteristic whenever the user presses measure.
class LeicaDistoProtocol extends LaserProtocol {
  const LeicaDistoProtocol();

  static const service = '3ab10100-f831-4395-b29d-570977d5bf94';
  static const distance = '3ab10101-f831-4395-b29d-570977d5bf94';

  /// Newer DISTO X-series firmware reports on this "basic measurement"
  /// characteristic instead; the first four bytes are the same float.
  static const basicMeasurement = '3ab1010d-f831-4395-b29d-570977d5bf94';

  @override
  String get brand => 'Leica DISTO';

  @override
  String get serviceUuid => service;

  @override
  List<String> get measurementCharacteristics => const [distance, basicMeasurement];

  @override
  bool matchesName(String name) => name.toUpperCase().contains('DISTO');

  @override
  double? decode(String characteristicUuid, List<int> data) {
    final c = characteristicUuid.toLowerCase();
    if (c != distance && c != basicMeasurement) return null;
    if (data.length < 4) return null;
    final m = _float32le(data, 0);
    return _plausible(m) ? m : null;
  }
}

/// Bosch GLM with Bluetooth Low Energy (GLM 50 C, 50-27 C(G), 100 C on
/// newer firmware). Uses Bosch's MT protocol framed over one characteristic.
class BoschGlmProtocol extends LaserProtocol {
  const BoschGlmProtocol();

  static const service = '02a6c0d0-0451-4000-b000-fb3210111989';
  static const characteristic = '02a6c0d1-0451-4000-b000-fb3210111989';

  /// Turns on automatic sync so each measurement is pushed to the app.
  static const syncOn = [0xC0, 0x55, 0x02, 0x01, 0x00, 0x1A];

  @override
  String get brand => 'Bosch GLM';

  @override
  String get serviceUuid => service;

  @override
  List<String> get measurementCharacteristics => const [characteristic];

  @override
  (String, List<int>)? get enableCommand => (characteristic, syncOn);

  @override
  bool matchesName(String name) {
    final n = name.toUpperCase();
    return n.contains('GLM') || n.contains('BOSCH') || n.contains('PLR');
  }

  @override
  double? decode(String characteristicUuid, List<int> data) {
    if (characteristicUuid.toLowerCase() != characteristic) return null;
    if (data.length < 11) return null;
    if (data[0] != 0xC0 || data[1] != 0x55 || data[2] != 0x10 || data[3] != 0x06) {
      return null;
    }
    final m = _float32le(data, 7);
    return _plausible(m) ? m : null;
  }
}
