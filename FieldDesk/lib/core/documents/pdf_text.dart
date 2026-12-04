import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Reads the text layer of a PDF on the device with PDFium. Scanned PDFs
/// without a text layer return an empty string (no OCR here).
Future<String> readPdfText(Uint8List bytes, {String name = 'upload'}) async {
  await pdfrxFlutterInitialize();
  // Copy: PDFium may take ownership of the buffer it is given.
  final doc = await PdfDocument.openData(Uint8List.fromList(bytes),
      sourceName: 'extract:$name');
  try {
    final out = StringBuffer();
    for (final page in doc.pages) {
      final text = await page.loadStructuredText(ensureLoaded: true);
      out.writeln(text.fullText);
    }
    return out.toString();
  } finally {
    await doc.dispose();
  }
}
