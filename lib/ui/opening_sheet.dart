import 'package:material_ui/material_ui.dart';

import '../models/room.dart';
import '../models/units.dart';
import 'measure_field.dart';

/// Bottom sheet for adding or adjusting a door, window or opening.
///
/// Edits [opening] in place and calls [onChanged] after every change so the
/// plan updates live behind the sheet. [onDelete] removes it.
class OpeningSheet extends StatefulWidget {
  const OpeningSheet({
    super.key,
    required this.opening,
    required this.wall,
    required this.wallNumber,
    required this.units,
    required this.onChanged,
    required this.onDelete,
  });

  final Opening opening;
  final Wall wall;
  final int wallNumber;
  final Units units;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  State<OpeningSheet> createState() => _OpeningSheetState();
}

class _OpeningSheetState extends State<OpeningSheet> {
  Opening get o => widget.opening;

  void _set(void Function() f) {
    setState(f);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.units;
    final maxOffset = (widget.wall.length - o.width).clamp(0.0, double.infinity);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Wall ${widget.wallNumber}', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    widget.onDelete();
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final t in OpeningType.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: o.type == t,
                    onSelected: (_) => _set(() {
                      o.type = t;
                      if (o.type != OpeningType.window) o.sillHeight = 0;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Position from wall start: ${u.length(o.offset)}'),
            Slider(
              value: o.offset.clamp(0.0, maxOffset),
              max: maxOffset == 0 ? 0.001 : maxOffset,
              onChanged: (v) => _set(() => o.offset = v),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 200,
                  child: MeasureField(
                    label: 'From wall start',
                    metres: o.offset,
                    units: u,
                    onChanged: (v) => _set(() => o.offset = v),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: MeasureField(
                    label: 'Width',
                    metres: o.width,
                    units: u,
                    autofocusTarget: true,
                    onChanged: (v) => _set(() => o.width = v),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: MeasureField(
                    label: 'Height',
                    metres: o.height,
                    units: u,
                    onChanged: (v) => _set(() => o.height = v),
                  ),
                ),
                if (o.type == OpeningType.window)
                  SizedBox(
                    width: 200,
                    child: MeasureField(
                      label: 'Sill height',
                      metres: o.sillHeight,
                      units: u,
                      onChanged: (v) => _set(() => o.sillHeight = v),
                    ),
                  ),
              ],
            ),
            if (o.type == OpeningType.door) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Hinge left end')),
                      ButtonSegment(value: false, label: Text('Hinge right end')),
                    ],
                    selected: {o.hingeAtStart},
                    onSelectionChanged: (s) => _set(() => o.hingeAtStart = s.first),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Swings in')),
                      ButtonSegment(value: false, label: Text('Swings out')),
                    ],
                    selected: {o.swingIn},
                    onSelectionChanged: (s) => _set(() => o.swingIn = s.first),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Tip: tap a field, then press measure on your laser. You can also drag '
              'the ${o.type.label.toLowerCase()} along the wall on the plan.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ],
        ),
      ),
    );
  }
}
