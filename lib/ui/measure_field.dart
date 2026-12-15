import 'package:material_ui/material_ui.dart';

import '../models/units.dart';

/// Tracks which measurement field the next laser reading goes into.
class LaserTarget extends ChangeNotifier {
  MeasureFieldState? _active;
  MeasureFieldState? get active => _active;

  void activate(MeasureFieldState? f) {
    if (_active == f) return;
    _active = f;
    notifyListeners();
  }

  /// Called when a field goes away. No rebuild is needed (and none is
  /// allowed while the tree is being torn down), so this doesn't notify.
  void release(MeasureFieldState f) {
    if (_active == f) _active = null;
  }

  /// Sends a reading in metres to the active field. Returns false if none.
  bool deliver(double metres) {
    final f = _active;
    if (f == null || !f.mounted) return false;
    f.receive(metres);
    return true;
  }
}

class LaserTargetScope extends InheritedNotifier<LaserTarget> {
  const LaserTargetScope({super.key, required LaserTarget target, required super.child})
    : super(notifier: target);

  static LaserTarget of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LaserTargetScope>()!.notifier!;
}

/// A length input that can be typed or filled from the laser.
///
/// Tap the field (or its laser icon) to make it the target; the next laser
/// reading fills it. Values are always reported in metres.
class MeasureField extends StatefulWidget {
  const MeasureField({
    super.key,
    required this.label,
    required this.metres,
    required this.units,
    required this.onChanged,
    this.onLaser,
    this.autofocusTarget = false,
    this.dense = false,
  });

  final String label;
  final double metres;
  final Units units;
  final ValueChanged<double> onChanged;

  /// Called after a laser reading fills this field (e.g. to move to the next).
  final VoidCallback? onLaser;
  final bool autofocusTarget;
  final bool dense;

  @override
  State<MeasureField> createState() => MeasureFieldState();
}

class MeasureFieldState extends State<MeasureField> {
  late final TextEditingController _c;
  final _focus = FocusNode();
  LaserTarget? _target;
  bool _autoDone = false;

  String _fmt(double m) {
    final v = widget.units.fromMetres(m);
    return v == 0 ? '' : v.toStringAsFixed(widget.units == Units.metric ? 3 : 2);
  }

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _fmt(widget.metres));
    _focus.addListener(() {
      if (_focus.hasFocus) makeTarget();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _target = LaserTargetScope.of(context);
    if (widget.autofocusTarget && !_autoDone) {
      _autoDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) makeTarget();
      });
    }
  }

  @override
  void didUpdateWidget(MeasureField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget.units.toMetres(double.tryParse(_c.text) ?? 0);
    if (!_focus.hasFocus &&
        ((current - widget.metres).abs() > 1e-4 || oldWidget.units != widget.units)) {
      _c.text = _fmt(widget.metres);
    }
  }

  void makeTarget() => _target?.activate(this);

  void receive(double metres) {
    _c.text = _fmt(metres);
    widget.onChanged(metres);
    widget.onLaser?.call();
  }

  @override
  void dispose() {
    _target?.release(this);
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTarget = LaserTargetScope.of(context).active == this;
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _c,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: widget.dense,
        suffixText: widget.units.inputSuffix,
        filled: isTarget,
        fillColor: scheme.primaryContainer.withValues(alpha: 0.4),
        border: const OutlineInputBorder(),
        prefixIcon: IconButton(
          tooltip: 'Fill from laser',
          icon: Icon(Icons.straighten, color: isTarget ? scheme.primary : scheme.outline),
          onPressed: makeTarget,
        ),
      ),
      onChanged: (t) {
        final v = double.tryParse(t);
        if (v != null && v >= 0) widget.onChanged(widget.units.toMetres(v));
      },
    );
  }
}
