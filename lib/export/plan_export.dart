import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/room.dart';
import '../ui/house_plan_painter.dart';

/// A4 landscape at 300 dpi.
const Size printSize = Size(3508, 2480);

Future<ui.Image> _render(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  required TextStyle textStyle,
  required Size size,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  HousePlanPainter(
    rooms: rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
  ).paint(canvas, size);
  return recorder.endRecording().toImage(size.width.round(), size.height.round());
}

/// Renders the finished plan to JPEG bytes (white background, print size).
Future<Uint8List> renderPlanJpeg(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
  Size size = printSize,
  int quality = 92,
}) async {
  final image = await _render(
    rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
    size: size,
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = image.width, h = image.height;
  image.dispose();
  final pixels = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: data!.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(pixels, quality: quality);
}

/// Renders the finished plan to PNG bytes.
Future<Uint8List> renderPlanPng(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
  Size size = printSize,
}) async {
  final image = await _render(
    rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
    size: size,
  );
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
  await Printing.sharePdf(bytes: bytes, filename: '${fileBaseName(title)}.pdf');
}

/// Opens the share sheet (or download in a browser) with a JPEG of the plan.
/// [origin] is where the share popover points on iPad.
Future<void> sharePlanJpeg(
  List<Room> rooms, {
  required String title,
  required double northAngle,
  TextStyle textStyle = const TextStyle(),
  Rect? origin,
}) async {
  final bytes = await renderPlanJpeg(
    rooms,
    title: title,
    northAngle: northAngle,
    textStyle: textStyle,
  );
  final name = '${fileBaseName(title)}.jpg';
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'image/jpeg', name: name)],
      fileNameOverrides: [name],
      sharePositionOrigin: origin,
    ),
  );
}

/// "15A Clubpoint Drive, Chirnside Park" -> "15A-Clubpoint-Drive-Chirnside-Park".
String fileBaseName(String title) {
  final n = title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return n.isEmpty ? 'floor-plan' : n;
}
