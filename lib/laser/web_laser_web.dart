import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'laser_protocol.dart';

// Minimal bindings for the Web Bluetooth API.

@JS('navigator.bluetooth')
external _Bluetooth? get _bluetooth;

extension type _Bluetooth._(JSObject _) implements JSObject {
  external JSPromise<_Device> requestDevice(JSAny options);
}

extension type _Device._(JSObject _) implements web.EventTarget {
  external String? get name;
  external _Server? get gatt;
}

extension type _Server._(JSObject _) implements JSObject {
  external JSPromise<_Server> connect();
  external void disconnect();
  external bool get connected;
  external JSPromise<_Service> getPrimaryService(JSString uuid);
}

extension type _Service._(JSObject _) implements JSObject {
  external JSPromise<_Characteristic> getCharacteristic(JSString uuid);
}

extension type _Characteristic._(JSObject _) implements web.EventTarget {
  external String get uuid;
  external JSDataView? get value;
  external JSPromise<_Characteristic> startNotifications();
  external JSPromise<JSAny?> writeValueWithResponse(JSUint8Array value);
}

bool get webBluetoothAvailable => _bluetooth != null;

class WebLaserConnection {
  WebLaserConnection._(this._device, this.protocol);
  final _Device _device;
  final LaserProtocol protocol;

  String get name => _device.name ?? protocol.brand;

  void disconnect() => _device.gatt?.disconnect();
}

Future<WebLaserConnection> connectWebLaser({
  required void Function(String characteristic, List<int> data) onData,
  required void Function() onDisconnected,
}) async {
  final bt = _bluetooth;
  if (bt == null) throw UnsupportedError('This browser has no Bluetooth. Try Chrome or Edge.');
  final services = [for (final p in LaserProtocol.all) p.serviceUuid];
  final options = {
    'filters': [
      {'namePrefix': 'DISTO'},
      {'namePrefix': 'GLM'},
      {'namePrefix': 'Bosch'},
      for (final s in services)
        {
          'services': [s],
        },
    ],
    'optionalServices': services,
  }.jsify()!;
  final device = await bt.requestDevice(options).toDart;
  device.addEventListener('gattserverdisconnected', ((web.Event _) => onDisconnected()).toJS);
  final server = await device.gatt!.connect().toDart;

  for (final p in LaserProtocol.all) {
    final _Service service;
    try {
      service = await server.getPrimaryService(p.serviceUuid.toJS).toDart;
    } catch (_) {
      continue; // not this brand
    }
    var subscribed = 0;
    for (final uuid in p.measurementCharacteristics) {
      try {
        final c = await service.getCharacteristic(uuid.toJS).toDart;
        c.addEventListener(
          'characteristicvaluechanged',
          ((web.Event _) {
            final v = c.value;
            if (v == null) return;
            final bytes = v.toDart;
            onData(uuid, bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
          }).toJS,
        );
        await c.startNotifications().toDart;
        subscribed++;
      } catch (_) {
        // Characteristic not on this model; try the next one.
      }
    }
    if (subscribed == 0) continue;
    final cmd = p.enableCommand;
    if (cmd != null) {
      final c = await service.getCharacteristic(cmd.$1.toJS).toDart;
      await c.writeValueWithResponse(Uint8List.fromList(cmd.$2).toJS).toDart;
    }
    return WebLaserConnection._(device, p);
  }
  server.disconnect();
  throw StateError('That device is not a supported laser.');
}
