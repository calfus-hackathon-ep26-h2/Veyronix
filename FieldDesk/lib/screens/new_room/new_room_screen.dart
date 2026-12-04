/// "New contract room": contract first, then people, then details.
///
/// Layer: presentation. Holds the draft for the three steps in one [State]
/// and hands the result to [AppState.createWorkspace]. File reading lives
/// in the data layer ([ContractFileReader]); picking a file is injected
/// ([ContractPicker]) so the flow can be tested without platform plugins.
/// Visual reference: the prototype's `group-new` → `group-people` →
/// `group-details` screens (messaging-app-ui/js/room-contract.js).
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/documents/pdf_text.dart';
import '../../core/validation.dart';
import '../../data/app_state.dart';
import '../../data/contract_upload.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../widgets/common.dart';
import '../workspace/workspace_screen.dart';

/// Where the contract comes from.
enum ContractSource { files, camera }

/// A picked file: its name and bytes. Null when the user cancels.
typedef PickedFile = ({String name, Uint8List bytes});

/// Opens the platform picker for [source].
typedef ContractPicker = Future<PickedFile?> Function(ContractSource source);

/// Default picker: any file from storage, or a photo of the signed pages.
Future<PickedFile?> pickContractFile(ContractSource source) async {
  if (source == ContractSource.files) {
    final f = await FilePicker.pickFile();
    if (f == null) return null;
    return (name: f.name, bytes: await f.readAsBytes());
  }
  final x = await ImagePicker()
      .pickImage(source: ImageSource.camera, imageQuality: 85);
  if (x == null) return null;
  return (name: x.name, bytes: await x.readAsBytes());
}

/// Contract types offered in step 3; the first word labels clause refs.
const contractKinds = [
  'Statement of work',
  'Retainer',
  'Support agreement',
  'Milestone agreement',
  'Vendor contract',
  'Master services agreement',
];

/// The three-step flow. Pops after creating and opens the new room.
class NewRoomScreen extends StatefulWidget {
  const NewRoomScreen({
    super.key,
    this.picker = pickContractFile,
    this.reader = const ContractFileReader(readPdf: _readPdf),
  });

  final ContractPicker picker;
  final ContractFileReader reader;

  /// Adapts [readPdfText] to the reader's signature.
  static Future<String> _readPdf(Uint8List bytes, String name) =>
      readPdfText(bytes, name: name);

  @override
  State<NewRoomScreen> createState() => _NewRoomScreenState();
}

class _NewRoomScreenState extends State<NewRoomScreen> {
  int _step = 0;

  // Step 1: contract.
  ContractUpload? _contract;
  bool _reading = false;
  String? _error;

  // Step 2: people.
  final _counterparty = TextEditingController();
  final List<({String name, String email, String title})> _people = [];

  // Step 3: details.
  final _detailsForm = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _purpose = TextEditingController();
  final _rate = TextEditingController(text: '2500');
  String _kind = contractKinds.first;

  static const _titles = ['Contract', 'Add participants', 'Room details'];

  @override
  void initState() {
    super.initState();
    _counterparty.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _counterparty.dispose();
    _name.dispose();
    _purpose.dispose();
    _rate.dispose();
    super.dispose();
  }

  /// Picks and reads the contract, pre-filling later steps from it.
  Future<void> _pick(ContractSource source) async {
    setState(() => _error = null);
    final PickedFile? picked;
    try {
      picked = await widget.picker(source);
    } on Exception {
      if (mounted) {
        setState(() => _error = source == ContractSource.camera
            ? 'The camera is not available. Choose a file instead.'
            : 'Could not open the file. Try again.');
      }
      return;
    }
    if (picked == null || !mounted) return;
    setState(() => _reading = true);
    try {
      final c = await widget.reader.read(picked.name, picked.bytes);
      if (!mounted) return;
      setState(() {
        _contract = c;
        if (_name.text.isEmpty) _name.text = c.suggestedTitle;
        final party = c.suggestedCounterparty;
        if (_counterparty.text.isEmpty && party != null) {
          _counterparty.text = party;
        }
      });
    } on ContractUploadException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  /// Adds a participant from the client or partner side.
  Future<void> _addPerson() async {
    final p = await showDialog<({String name, String email, String title})>(
      context: context,
      builder: (_) => const _PersonDialog(),
    );
    if (p != null) setState(() => _people.add(p));
  }

  /// Validates the details and creates the room.
  void _create() {
    final c = _contract;
    if (c == null || !_detailsForm.currentState!.validate()) return;
    final s = AppScope.read(context);
    final w = s.createWorkspace(
      name: _name.text,
      counterparty: _counterparty.text,
      contract: c,
      purpose: _purpose.text,
      kind: _kind,
      ratePerHour: int.tryParse(_rate.text.replaceAll(',', '')) ?? 0,
      invitees: _people,
    );
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => WorkspaceScreen(workspaceId: w.id),
    ));
    showHmsSnack(context, 'Room created. The contract is attached.',
        icon: Icons.task_alt_rounded);
  }

  bool get _canContinue => switch (_step) {
        0 => _contract != null && !_reading,
        1 => _counterparty.text.trim().isNotEmpty,
        _ => true,
      };

  /// Moves forward, or creates the room on the last step.
  void _next() {
    if (_step < 2) {
      setState(() => _step++);
    } else {
      _create();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        backgroundColor: Hms.paper,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Step ${_step + 1} of 3 · ${_titles[_step]}',
                  style: T.body(13, color: Hms.slate)),
              Text('New contract room', style: T.display(20)),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: (_step + 1) / 3,
              minHeight: 3,
              backgroundColor: Hms.line,
              color: Hms.orange,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: switch (_step) {
                  0 => _contractStep(),
                  1 => _peopleStep(),
                  _ => _detailsStep(),
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: HmsButton(
                  switch (_step) {
                    0 => 'Next: add people',
                    1 => 'Next: room details',
                    _ => 'Create room',
                  },
                  height: 56,
                  fontSize: 17,
                  onPressed: _canContinue ? _next : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Step 1 ─────────────────────────────────────────────────────────────

  Widget _contractStep() {
    final c = _contract;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        Text('Upload the contract', style: T.display(22)),
        const SizedBox(height: 6),
        Text(
          'Every contract room starts with its contract, so scope checks, holds and approvals have something to point to. Any format works: PDF, Word, a photo of the signed pages, a scan.',
          style: T.body(14.5, color: Hms.slate),
        ),
        const SizedBox(height: 18),
        if (_error != null) _Notice(_error!, error: true),
        if (_reading)
          const HmsCard(
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                SizedBox(width: 14),
                Expanded(child: Text('Reading the contract…')),
              ],
            ),
          )
        else if (c == null)
          _DropZone(onPick: _pick)
        else ...[
          _FileCard(
            contract: c,
            onReplace: () => _pick(ContractSource.files),
            onRemove: () => setState(() => _contract = null),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            value: c.signed,
            onChanged: (v) => setState(() => _contract = c.copyWith(signed: v)),
            title: Text('This is the signed version',
                style: T.body(15, weight: FontWeight.w600)),
            subtitle: Text(
                c.signed
                    ? 'Signed originals are visible to every party.'
                    : 'Saved as a draft. Upload the signed copy later.',
                style: T.body(13, color: Hms.muted)),
          ),
          const SizedBox(height: 8),
          _FoundCard(contract: c),
        ],
      ],
    );
  }

  // ─── Step 2 ─────────────────────────────────────────────────────────────

  Widget _peopleStep() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        Text('Who is on the other side?', style: T.display(22)),
        const SizedBox(height: 6),
        Text(
          'The client or partner organization joins with its own people. You can add more later from the room.',
          style: T.body(14.5, color: Hms.slate),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _counterparty,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Client or partner organization',
            helperText: 'Read from the contract when possible',
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text('PEOPLE · ${_people.length}',
                  style: T.eyebrow(color: Hms.slate, size: 12)),
            ),
            TextButton.icon(
              onPressed: _counterparty.text.trim().isEmpty ? null : _addPerson,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add person'),
            ),
          ],
        ),
        if (_people.isEmpty)
          Text('Optional. They get an invite and join when they accept.',
              style: T.body(14, color: Hms.muted))
        else
          for (var i = 0; i < _people.length; i++)
            Card(
              elevation: 0,
              color: Hms.card,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Hms.line),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Hms.doneBg,
                  child: Text(_people[i].name[0].toUpperCase(),
                      style: T.display(16)),
                ),
                title: Text(_people[i].name,
                    style: T.body(15, weight: FontWeight.w600)),
                subtitle: Text(
                    [_people[i].title, _people[i].email]
                        .where((x) => x.isNotEmpty)
                        .join(' · '),
                    style: T.body(12.5, color: Hms.muted)),
                trailing: IconButton(
                  tooltip: 'Remove ${_people[i].name}',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _people.removeAt(i)),
                ),
              ),
            ),
      ],
    );
  }

  // ─── Step 3 ─────────────────────────────────────────────────────────────

  Widget _detailsStep() {
    final c = _contract!;
    return Form(
      key: _detailsForm,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        children: [
          HmsCard(
            padding: const EdgeInsets.all(14),
            onTap: () => setState(() => _step = 0),
            child: Row(
              children: [
                Icon(_iconFor(c.kind), color: Hms.ember, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body(15, weight: FontWeight.w600)),
                      Text(
                          '${c.signed ? 'Signed' : 'Draft'} · ${c.text.clauses.length} clauses · ${_counterparty.text.trim()}',
                          style: T.body(12.5, color: Hms.muted)),
                    ],
                  ),
                ),
                Text('Change',
                    style: T.body(13.5,
                        color: Hms.ember, weight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 60,
            validator: (v) => Validate.required(v, 'a room name'),
            decoration: const InputDecoration(labelText: 'Room name'),
          ),
          const SizedBox(height: 4),
          TextFormField(
            controller: _purpose,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 2,
            decoration:
                const InputDecoration(labelText: 'Description (optional)'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Contract type'),
            items: [
              for (final k in contractKinds)
                DropdownMenuItem(value: k, child: Text(k)),
            ],
            onChanged: (v) => setState(() => _kind = v ?? _kind),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _rate,
            keyboardType: TextInputType.number,
            validator: (v) {
              final n = int.tryParse((v ?? '').replaceAll(',', ''));
              return n == null || n < 0
                  ? 'Enter the hourly rate in rupees'
                  : null;
            },
            decoration: const InputDecoration(
              labelText: 'Rate for extra work (₹ per hour)',
              helperText: 'Scope Judge prices additional work with this',
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon for a contract file kind.
IconData _iconFor(ContractFileKind k) => switch (k) {
      ContractFileKind.pdf => Icons.picture_as_pdf_rounded,
      ContractFileKind.word => Icons.description_rounded,
      ContractFileKind.image => Icons.image_rounded,
      ContractFileKind.text => Icons.article_rounded,
      ContractFileKind.sheet => Icons.table_chart_rounded,
      ContractFileKind.other => Icons.insert_drive_file_rounded,
    };

/// Empty upload area with the two sources.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.onPick});
  final ValueChanged<ContractSource> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Hms.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Hms.mist, width: 1.5),
      ),
      child: Column(
        children: [
          const Icon(Icons.upload_file_rounded, size: 40, color: Hms.ember),
          const SizedBox(height: 10),
          Text('Add the contract file',
              style: T.body(16, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('PDF, Word, photos, scans, text or any other file · up to 50 MB',
              textAlign: TextAlign.center, style: T.body(13, color: Hms.muted)),
          const SizedBox(height: 16),
          HmsButton('Choose a file',
              icon: Icons.folder_open_rounded,
              height: 50,
              fontSize: 16,
              onPressed: () => onPick(ContractSource.files)),
          const SizedBox(height: 10),
          HmsButton('Photograph the pages',
              icon: Icons.photo_camera_outlined,
              kind: BtnKind.outline,
              height: 50,
              fontSize: 16,
              onPressed: () => onPick(ContractSource.camera)),
        ],
      ),
    );
  }
}

/// The picked file with replace and remove.
class _FileCard extends StatelessWidget {
  const _FileCard(
      {required this.contract,
      required this.onReplace,
      required this.onRemove});
  final ContractUpload contract;
  final VoidCallback onReplace;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = contract;
    return HmsCard(
      accent: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        children: [
          if (c.kind == ContractFileKind.image)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(c.bytes,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      Icon(_iconFor(c.kind), size: 40, color: Hms.ember)),
            )
          else
            Icon(_iconFor(c.kind), size: 40, color: Hms.ember),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body(15, weight: FontWeight.w700)),
                Text('${c.kind.label} · ${formatBytes(c.bytes.length)}',
                    style: T.body(12.5, color: Hms.muted)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 15, color: Hms.coveredFg),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text('Uploaded and read',
                          style: T.body(12.5, color: Hms.coveredFg)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
              tooltip: 'Replace file',
              onPressed: onReplace,
              icon: const Icon(Icons.swap_horiz_rounded)),
          IconButton(
              tooltip: 'Remove file',
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
    );
  }
}

/// What the device found in the file, or why nothing was listed.
class _FoundCard extends StatelessWidget {
  const _FoundCard({required this.contract});
  final ContractUpload contract;

  @override
  Widget build(BuildContext context) {
    final c = contract;
    if (!c.hasClauses) {
      return _Notice(c.kind.canReadText
          ? 'No text could be read (it may be a scan). The file is kept as the record; you can add clauses later.'
          : 'Kept as the record. Text is not read from this format on the device, so no clauses are listed yet.');
    }
    final party = c.suggestedCounterparty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Hms.clarifyBg.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
                  size: 16, color: Hms.clarifyFg),
              const SizedBox(width: 6),
              Expanded(
                child: Text('What we found · read automatically',
                    style: T.body(13,
                        color: Hms.clarifyFg, weight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
              '${c.text.clauses.length} clauses${party == null ? '' : ' · client: $party'}',
              style: T.body(14, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final cl in c.text.clauses.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: '${cl.ref} ${cl.heading}  ',
                        style: T.body(13.5, weight: FontWeight.w700)),
                    TextSpan(
                        text: cl.text, style: T.body(13.5, color: Hms.slate)),
                  ]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
          Text('Check these against the file after the room is created.',
              style: T.body(12.5, color: Hms.muted)),
        ],
      ),
    );
  }
}

/// Inline notice; [error] uses the warning colours.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: error,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: error ? Hms.additionalBg : Hms.doneBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                  error
                      ? Icons.error_outline_rounded
                      : Icons.info_outline_rounded,
                  color: error ? Hms.additionalFg : Hms.slate,
                  size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    style: T.body(13.5,
                        color: error ? Hms.additionalFg : Hms.slate)),
              ),
            ],
          ),
        ),
      );
}

/// Name, email and job title of someone from the other organization.
class _PersonDialog extends StatefulWidget {
  const _PersonDialog();

  @override
  State<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends State<_PersonDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _title = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _title.dispose();
    super.dispose();
  }

  /// Returns the person when the form is valid.
  void _add() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop((
      name: _name.text.trim(),
      email: _email.text.trim().toLowerCase(),
      title: _title.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add a person'),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                validator: Validate.name,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                validator: Validate.email,
                decoration: const InputDecoration(labelText: 'Work email'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                onFieldSubmitted: (_) => _add(),
                decoration:
                    const InputDecoration(labelText: 'Job title (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel')),
          FilledButton(onPressed: _add, child: const Text('Add')),
        ],
      );
}
