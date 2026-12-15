/// Display units. Everything is stored in metres internally.
enum Units { metric, imperial }

extension UnitsFormat on Units {
  String length(double m) {
    if (this == Units.metric) return '${m.toStringAsFixed(2)} m';
    final totalInches = m / 0.0254;
    var feet = totalInches ~/ 12;
    var inches = (totalInches - feet * 12).round();
    if (inches == 12) {
      feet += 1;
      inches = 0;
    }
    return "$feet' $inches\"";
  }

  String area(double m2) => this == Units.metric
      ? '${m2.toStringAsFixed(2)} m²'
      : '${(m2 * 10.7639).toStringAsFixed(1)} ft²';

  String get inputSuffix => this == Units.metric ? 'm' : 'ft';

  /// Converts what the user typed in display units to metres.
  double toMetres(double v) => this == Units.metric ? v : v * 0.3048;

  /// Converts metres to the number shown in an input field.
  double fromMetres(double m) => this == Units.metric ? m : m / 0.3048;
}
