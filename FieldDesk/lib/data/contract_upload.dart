/// Reads a contract file picked when creating a contract room.
///
/// Layer: data. Accepts any format (PDF, Word, photos of signed pages,
/// scans, text, sheets): every file is kept as the record, and text is
/// extracted where the device can read it (PDF text layer, plain text).
/// Formats that cannot be read are still accepted, with no clauses listed.
/// Used by the "New contract room" flow and [AppState.createWorkspace].
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import 'contract_text.dart';

/// What kind of file the contract is, by extension.
enum ContractFileKind {
  pdf('PDF', canReadText: true),
  word('Word document'),
  image('Photo or scan'),
  text('Text file', canReadText: true),
  sheet('Spreadsheet'),
  other('File');

  const ContractFileKind(this.label, {this.canReadText = false});

  /// Shown under the file name, e.g. "PDF · 1.2 MB".
  final String label;

  /// True when the device can extract clauses from this kind of file.
  final bool canReadText;

  /// Classifies [fileName] by its extension.
  static ContractFileKind of(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    return switch (ext) {
      'pdf' => pdf,
      'doc' || 'docx' || 'odt' || 'rtf' || 'pages' => word,
      'jpg' ||
      'jpeg' ||
      'png' ||
      'heic' ||
      'heif' ||
      'webp' ||
      'tif' ||
      'tiff' ||
      'gif' ||
      'bmp' =>
        image,
      'txt' || 'md' => text,
      'xls' || 'xlsx' || 'csv' || 'ods' || 'numbers' => sheet,
      _ => other,
    };
  }
}

/// A contract file that was read and is ready to attach to a new room.
class ContractUpload {
  const ContractUpload({
    required this.fileName,
    required this.bytes,
    required this.kind,
    required this.text,
    this.signed = true,
  });

  final String fileName;
  final Uint8List bytes;
  final ContractFileKind kind;

  /// Clauses, parties and obligations found in the file. Empty for formats
  /// the device cannot read.
  final ContractText text;

  /// Signed version or draft; set by the user.
  final bool signed;

  /// True when at least one clause was found.
  bool get hasClauses => text.clauses.isNotEmpty;

  /// Room name suggested from the file name ("Acme SOW (signed).pdf" →
  /// "Acme SOW").
  String get suggestedTitle {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    return base
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(
            RegExp(r'\((signed|draft|final)\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Counterparty found in the parties clause, if any.
  String? get suggestedCounterparty {
    final parties = extractParties(text.clauses);
    for (final e in parties.entries) {
      if (e.key.toLowerCase() == 'client') return e.value;
    }
    return parties.values.firstOrNull;
  }

  /// Returns a copy with the signed flag changed.
  ContractUpload copyWith({bool? signed}) => ContractUpload(
        fileName: fileName,
        bytes: bytes,
        kind: kind,
        text: text,
        signed: signed ?? this.signed,
      );
}

/// Why a picked file was refused. [message] is safe to show.
class ContractUploadException implements Exception {
  const ContractUploadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads PDF text; injected so tests do not need a real PDF engine.
typedef PdfTextReader = Future<String> Function(Uint8List bytes, String name);

/// Turns a picked file into a [ContractUpload].
class ContractFileReader {
  const ContractFileReader({required this.readPdf});

  /// Largest accepted file.
  static const maxBytes = 50 * 1024 * 1024;

  final PdfTextReader readPdf;

  /// Validates the file and extracts text where possible.
  ///
  /// Throws [ContractUploadException] for empty or oversized files. A PDF
  /// that cannot be read (encrypted, damaged, scanned) is still accepted
  /// without clauses rather than refused, so the record is never lost.
  Future<ContractUpload> read(String fileName, Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const ContractUploadException(
          'That file is empty. Choose the contract file again.');
    }
    if (bytes.length > maxBytes) {
      throw const ContractUploadException(
          'That file is larger than 50 MB. Compress it or upload the main pages.');
    }
    final kind = ContractFileKind.of(fileName);
    var raw = '';
    switch (kind) {
      case ContractFileKind.pdf:
        try {
          raw = await readPdf(bytes, fileName);
        } on Exception {
          raw = ''; // Kept as the record; no clauses can be listed.
        }
      case ContractFileKind.text:
        raw = utf8.decode(bytes, allowMalformed: true);
      default:
        raw = '';
    }
    return ContractUpload(
      fileName: fileName,
      bytes: bytes,
      kind: kind,
      text: extractContractText(raw),
    );
  }
}

/// Human-readable size: "860 KB", "1.2 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
