import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/room.dart';
import '../ui/house_plan_painter.dart';

/// A4 landscape at 300 dpi.
const Size printSize = Size(3508, 2480);

/// Renders the finished plan to PNG bytes.
Future<Uint8List> renderPlanPng(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
  Size size = printSize,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  HousePlanPainter(
    rooms: rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
  ).paint(canvas, size);
  final image = await recorder.endRecording().toImage(size.width.round(), size.height.round());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Builds a one-page A4 landscape PDF of the plan.
Future<Uint8List> buildPlanPdf(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
}) async {
  final png = await renderPlanPng(
    rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
  );
  final doc = pw.Document(title: title.isEmpty ? 'Floor plan' : title);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.contain),
    ),
  );
  return doc.save();
}

/// Opens the share sheet (or download in a browser) with the PDF.
Future<void> sharePlanPdf(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
}) async {
  final bytes = await buildPlanPdf(
    rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
  );
  final name = (title.isEmpty ? 'floor-plan' : title)
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  await Printing.sharePdf(bytes: bytes, filename: '$name.pdf');
}
