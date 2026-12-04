import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/app_state.dart';
import '../../models/models.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import '../documents/pdf_viewer_screen.dart';
import 'workspace_screen.dart';

String fileSize(int bytes) {
  if (bytes >= 1000000) return '${(bytes / 1000000).toStringAsFixed(1)} MB';
  return '${(bytes / 1000).round()} KB';
}

/// Lets the user pick a photo (gallery or camera) or a document.
/// Returns null when they cancel.
Future<Attachment?> pickAttachment(BuildContext context, String wid) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photo from gallery'),
            onTap: () => Navigator.pop(ctx, 'gallery'),
          ),
          if (!kIsWeb)
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Document'),
            subtitle: const Text('PDF, Word, spreadsheet…'),
            onTap: () => Navigator.pop(ctx, 'file'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null) return null;

  try {
    if (choice == 'file') {
      final f = await FilePicker.pickFile();
      if (f == null) return null;
      final bytes = await f.readAsBytes();
      final ext = (f.extension ?? '').toLowerCase();
      final isImage = const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic']
          .contains(ext.replaceAll('.', ''));
      return Attachment(
        workspaceId: wid,
        name: f.name,
        kind: isImage ? AttachmentKind.photo : AttachmentKind.document,
        sizeBytes: bytes.length,
        by: 'You',
        at: DateTime.now(),
        bytes: bytes,
      );
    }
    final x = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 85,
    );
    if (x == null) return null;
    final bytes = await x.readAsBytes();
    return Attachment(
      workspaceId: wid,
      name: x.name,
      kind: AttachmentKind.photo,
      sizeBytes: bytes.length,
      by: 'You',
      at: DateTime.now(),
      bytes: bytes,
    );
  } catch (e) {
    if (context.mounted) {
      showHmsSnack(context, 'Could not open that file. Please try again.',
          icon: Icons.error_outline_rounded);
    }
    return null;
  }
}

/// Photo thumbnail or document row, used in chat bubbles and the Files tab.
class AttachmentView extends StatelessWidget {
  const AttachmentView(this.file, {super.key, this.onDark = false});
  final Attachment file;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    if (file.kind == AttachmentKind.photo) {
      return GestureDetector(
        onTap: () => openAttachment(context, file),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 240,
            height: 170,
            child: file.bytes != null
                ? Image.memory(file.bytes!, fit: BoxFit.cover)
                : _PhotoPlaceholder(file.name),
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => openAttachment(context, file),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: onDark ? Hms.ink2 : Hms.paper,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: onDark ? Hms.ink3 : Hms.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.picture_as_pdf_outlined,
                color: onDark ? Hms.orange : Hms.ember),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.body(13.5,
                          color: onDark ? Hms.paper : Hms.ink,
                          weight: FontWeight.w600)),
                  Text(fileSize(file.sizeBytes),
                      style: T.body(12, color: onDark ? Hms.mist : Hms.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Hms.shade1, Hms.shade3],
          ),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_outlined, color: Hms.fog, size: 36),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.body(12, color: Hms.fog)),
            ),
          ],
        ),
      );
}

/// Full-screen photo, the PDF viewer, or the details of another file.
void openAttachment(BuildContext context, Attachment file) {
  if (file.kind == AttachmentKind.photo) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(file.name, style: T.body(15, color: Colors.white)),
        ),
        body: Center(
          child: file.bytes != null
              ? InteractiveViewer(
                  maxScale: 5, child: Image.memory(file.bytes!))
              : const SizedBox(
                  width: 320, height: 240, child: _PhotoPlaceholder('')),
        ),
      ),
    ));
    return;
  }
  final s = AppScope.read(context);
  if (file.isPdf && (file.bytes != null || s.isGeneratedSample(file))) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PdfViewerScreen(file: file),
    ));
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (file.signedOriginal)
              const Pill('Original signed document',
                  bg: Hms.coveredBg,
                  fg: Hms.coveredFg,
                  icon: Icons.verified_rounded),
            const SizedBox(height: 10),
            Text(file.name, style: T.display(20)),
            const SizedBox(height: 6),
            Text(
                '${fileSize(file.sizeBytes)} · shared by ${file.by} · ${fmtDay(file.at)}',
                style: T.body(13.5, color: Hms.slate)),
            const SizedBox(height: 4),
            Text('Who can open it: ${s.accessLabel(file)}',
                style: T.body(13, color: Hms.muted)),
            const SizedBox(height: 14),
            Text(
              file.bytes == null
                  ? 'This is a sample record with no file behind it.'
                  : 'Only PDFs and photos open inside the app. This file stays attached to the workspace.',
              style: T.body(13, color: Hms.muted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Where an AI answer or suggestion came from.
void showEvidence(BuildContext context,
    {required String source, required String detail}) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Eyebrow('Evidence'),
            const SizedBox(height: 8),
            Text(source, style: T.display(20)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Hms.paper,
                borderRadius: BorderRadius.circular(12),
                border:
                    const Border(left: BorderSide(color: Hms.orange, width: 3)),
              ),
              child: Text(detail, style: T.body(14.5, height: 1.45)),
            ),
            const SizedBox(height: 10),
            Text(
              'This is the original source the Group Manager used, not an AI interpretation.',
              style: T.body(12.5, color: Hms.muted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Asks before a sensitive action (approvals, payments). True = confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: T.display(20)),
      content: Text(body, style: T.body(14.5)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: Hms.orange, foregroundColor: Hms.ink),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Label that marks content written by the Group Manager.
class AiLabel extends StatelessWidget {
  const AiLabel({super.key, this.text = 'Group Manager · AI'});
  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.only(right: 5),
              child: Icon(Icons.auto_awesome_rounded,
                  size: 14, color: Hms.orange),
            ),
          ),
          TextSpan(text: text),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: T.body(12.5, color: Hms.ember, weight: FontWeight.w700),
      );
}

/// Asks for an invite code and opens the workspace it unlocks.
Future<void> showJoinWorkspaceDialog(BuildContext context) async {
  final wid = await showDialog<String>(
    context: context,
    builder: (_) => const _JoinDialog(),
  );
  if (wid == null || !context.mounted) return;
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => WorkspaceScreen(workspaceId: wid),
  ));
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog();

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _join() {
    final t = _code.text.trim();
    if (!RegExp(r'^[A-Za-z]{2,5}-[0-9]{4}$').hasMatch(t)) {
      setState(() => _error = 'Codes look like NW-2417');
      return;
    }
    final wid = AppScope.read(context).joinWorkspace(t);
    if (wid == null) {
      setState(() => _error =
          'No workspace uses that code. Check it with whoever sent it.');
      return;
    }
    Navigator.pop(context, wid);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Join a workspace', style: T.display(20)),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            onSubmitted: (_) => _join(),
            decoration: InputDecoration(
              labelText: 'Invite code',
              helperText: 'From a client or partner, e.g. NW-2417',
              errorText: _error,
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _join, child: const Text('Join')),
        ],
      );
}


/// Confirmation for approvals and other sensitive decisions. When
/// [acknowledge] is set, the person must tick it before confirming.
/// [requireNote] forces a reason (rejections). Returns the note ('' if
/// none) or null when cancelled.
Future<String?> confirmSensitive(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  String? acknowledge,
  bool requireNote = false,
  String noteLabel = 'Note for the other party (optional)',
  bool destructive = false,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _SensitiveDialog(
        title: title,
        body: body,
        confirm: confirm,
        acknowledge: acknowledge,
        requireNote: requireNote,
        noteLabel: noteLabel,
        destructive: destructive,
      ),
    );

class _SensitiveDialog extends StatefulWidget {
  const _SensitiveDialog({
    required this.title,
    required this.body,
    required this.confirm,
    required this.acknowledge,
    required this.requireNote,
    required this.noteLabel,
    required this.destructive,
  });
  final String title, body, confirm, noteLabel;
  final String? acknowledge;
  final bool requireNote, destructive;

  @override
  State<_SensitiveDialog> createState() => _SensitiveDialogState();
}

class _SensitiveDialogState extends State<_SensitiveDialog> {
  final _note = TextEditingController();
  bool _ack = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _ok() {
    if (widget.acknowledge != null && !_ack) {
      setState(() => _error = 'Tick the box to confirm you have checked it.');
      return;
    }
    if (widget.requireNote && _note.text.trim().isEmpty) {
      setState(() => _error = 'Give a short reason. The other party sees it.');
      return;
    }
    Navigator.pop(context, _note.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title, style: T.display(20)),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.body, style: T.body(14.5)),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: widget.noteLabel),
                ),
                if (widget.acknowledge != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _ack,
                    onChanged: (v) => setState(() {
                      _ack = v ?? false;
                      _error = null;
                    }),
                    title:
                        Text(widget.acknowledge!, style: T.body(13.5)),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_error!,
                        style: T.body(12.5, color: Hms.additionalFg)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: widget.destructive ? Hms.ink : Hms.orange,
                foregroundColor: widget.destructive ? Hms.paper : Hms.ink),
            onPressed: _ok,
            child: Text(widget.confirm),
          ),
        ],
      );
}
