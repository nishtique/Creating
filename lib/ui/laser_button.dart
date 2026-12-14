import 'package:material_ui/material_ui.dart';

import '../laser/laser_service.dart';
import '../models/units.dart';

/// App bar button showing laser status; opens the connect sheet.
class LaserButton extends StatelessWidget {
  const LaserButton({super.key, required this.laser, this.units = Units.metric});
  final LaserService laser;
  final Units units;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: laser,
      builder: (context, _) {
        final connected = laser.status == LaserStatus.connected;
        return TextButton.icon(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => LaserSheet(laser: laser, units: units),
          ),
          icon: Icon(connected ? Icons.bluetooth_connected : Icons.bluetooth),
          label: Text(
            connected
                ? (laser.lastReading != null ? units.length(laser.lastReading!) : 'Laser ready')
                : 'Connect laser',
          ),
        );
      },
    );
  }
}

class LaserSheet extends StatefulWidget {
  const LaserSheet({super.key, required this.laser, required this.units});
  final LaserService laser;
  final Units units;

  @override
  State<LaserSheet> createState() => _LaserSheetState();
}

class _LaserSheetState extends State<LaserSheet> {
  @override
  void initState() {
    super.initState();
    if (widget.laser.status != LaserStatus.connected && !widget.laser.usesBrowserChooser) {
      widget.laser.startScan();
    }
  }

  @override
  void dispose() {
    widget.laser.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.laser;
    return ListenableBuilder(
      listenable: l,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Laser meter', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Works with Leica DISTO (D2, D110, D510, D810, S910, X-series) and Bosch GLM C '
              'models over Bluetooth. Turn Bluetooth on at the laser.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (l.message != null) ...[
              const SizedBox(height: 12),
              Text(
                l.message!,
                style: TextStyle(
                  color: l.status == LaserStatus.error ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (l.status == LaserStatus.connected) ...[
              ListTile(
                leading: const Icon(Icons.bluetooth_connected),
                title: Text(l.device?.name ?? 'Laser'),
                subtitle: Text(
                  l.lastReading == null
                      ? 'Press measure on the laser'
                      : 'Last reading ${widget.units.length(l.lastReading!)}',
                ),
                trailing: TextButton(onPressed: l.disconnect, child: const Text('Disconnect')),
              ),
            ] else if (l.usesBrowserChooser) ...[
              if (l.status == LaserStatus.connecting) const LinearProgressIndicator(),
              if (!l.bluetoothAvailable)
                const Text(
                  'This browser can\'t use Bluetooth. Open the app in Chrome or Edge to connect '
                  'your laser, or type measurements in.',
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: l.bluetoothAvailable && l.status != LaserStatus.connecting
                    ? l.connectInBrowser
                    : null,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Choose laser'),
              ),
            ] else ...[
              if (l.status == LaserStatus.scanning || l.status == LaserStatus.connecting)
                const LinearProgressIndicator(),
              for (final d in l.found.values)
                ListTile(
                  leading: const Icon(Icons.straighten),
                  title: Text(d.name),
                  subtitle: Text(d.protocol.brand),
                  trailing: FilledButton(
                    onPressed: () => l.connect(d),
                    child: const Text('Connect'),
                  ),
                ),
              if (l.found.isEmpty && l.status != LaserStatus.scanning)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No laser found yet.'),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: l.status == LaserStatus.scanning ? l.stopScan : l.startScan,
                icon: Icon(l.status == LaserStatus.scanning ? Icons.stop : Icons.search),
                label: Text(l.status == LaserStatus.scanning ? 'Stop searching' : 'Search again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
