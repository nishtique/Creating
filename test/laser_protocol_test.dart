import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:floor_plan/laser/laser_protocol.dart';

List<int> f32(double v) =>
    (ByteData(4)..setFloat32(0, v, Endian.little)).buffer.asUint8List().toList();

void main() {
  group('Leica DISTO', () {
    const p = LeicaDistoProtocol();

    test('decodes little-endian float metres from the distance characteristic', () {
      expect(p.decode(LeicaDistoProtocol.distance, f32(3.217)), closeTo(3.217, 1e-6));
      expect(p.decode(LeicaDistoProtocol.distance.toUpperCase(), f32(1.5)), closeTo(1.5, 1e-6));
    });

    test('ignores other characteristics and junk', () {
      expect(p.decode('3ab10102-f831-4395-b29d-570977d5bf94', f32(2)), isNull);
      expect(p.decode(LeicaDistoProtocol.distance, [1, 2]), isNull);
      expect(p.decode(LeicaDistoProtocol.distance, f32(-1)), isNull);
    });

    test('recognises DISTO names', () {
      expect(LaserProtocol.forName('DISTO 3E1A2B'), isA<LeicaDistoProtocol>());
      expect(
        LaserProtocol.forService(LeicaDistoProtocol.service.toUpperCase()),
        isA<LeicaDistoProtocol>(),
      );
    });
  });

  group('Bosch GLM', () {
    const p = BoschGlmProtocol();

    test('decodes measurement frames', () {
      final frame = [0xC0, 0x55, 0x10, 0x06, 0x00, 0x00, 0x00, ...f32(2.5), 0, 0, 0];
      expect(p.decode(BoschGlmProtocol.characteristic, frame), closeTo(2.5, 1e-6));
    });

    test('ignores non-measurement frames', () {
      expect(
        p.decode(BoschGlmProtocol.characteristic, [0xC0, 0x55, 0x02, 0x01, 0x00, 0x1A]),
        isNull,
      );
    });

    test('sends the auto-sync command', () {
      expect(p.enableCommand!.$2, [0xC0, 0x55, 0x02, 0x01, 0x00, 0x1A]);
      expect(LaserProtocol.forName('GLM50C'), isA<BoschGlmProtocol>());
    });
  });
}
