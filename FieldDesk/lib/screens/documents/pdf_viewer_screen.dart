import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../workspace/workspace_widgets.dart';

/// In-app PDF viewer. The banner always says what the file is: the original
/// signed contract, an uploaded file, or a demo document.
class PdfViewerScreen extends StatefulWidget {
  const PdfViewerScreen({super.key, required this.file});
  final Attachment file;

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  late final Future<Uint8List?> _bytes =
      AppScope.read(context).documentBytes(widget.file);
  final _controller = PdfViewerController();
  int _page = 1;
  int _pages = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final f = widget.file;
    final (bg, fg, icon, label) = f.signedOriginal
        ? s.isGeneratedSample(f)
            ? (
                Hms.coveredBg,
                Hms.coveredFg,
                Icons.verified_rounded,
                'Original signed contract · demo copy generated from the recorded text'
              )
            : (
                Hms.coveredBg,
                Hms.coveredFg,
                Icons.verified_rounded,
                'Original signed document, as uploaded'
              )
        : (
            Hms.doneBg,
            Hms.slate,
            Icons.description_outlined,
            'Shared file · not a signed contract'
          );

    return Scaffold(
      backgroundColor: Hms.paper,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(f.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.body(15.5, weight: FontWeight.w700)),
            Text(
                '${fileSize(f.sizeBytes)} · ${f.by} · ${fmtDay(f.at, withTime: false)}',
                style: T.body(12, color: Hms.muted)),
          ],
        ),
        actions: [
          if (_pages > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('$_page / $_pages',
                    style: T.body(13, weight: FontWeight.w600)),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: bg,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(label,
                      style: T.body(12.5, color: fg, weight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: Hms.card,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded,
                    size: 14, color: Hms.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Who can open it: ${s.accessLabel(f)}',
                      style: T.body(12, color: Hms.muted)),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<Uint8List?>(
              future: _bytes,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snap.data;
                if (data == null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'This sample record has no file behind it, so there is nothing to show.',
                        textAlign: TextAlign.center,
                        style: T.body(14, color: Hms.muted),
                      ),
                    ),
                  );
                }
                return PdfViewer.data(
                  data,
                  sourceName: f.id,
                  controller: _controller,
                  params: PdfViewerParams(
                    backgroundColor: Hms.doneBg,
                    onViewerReady: (doc, c) => setState(() {
                      _pages = doc.pages.length;
                    }),
                    onPageChanged: (n) {
                      if (n != null && n != _page) setState(() => _page = n);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
