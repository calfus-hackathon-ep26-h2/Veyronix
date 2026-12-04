import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Connection state of the realtime channel.
enum RealtimeStatus { connecting, online, offline }

/// Something that happened in a workspace chat. Every event carries the
/// workspace it belongs to; the server only delivers events for workspaces
/// the signed-in user is a member of.
sealed class RtEvent {
  const RtEvent(this.workspaceId);
  final String workspaceId;

  String get type;
  Map<String, Object?> get body;

  Map<String, Object?> toJson() =>
      {'type': type, 'workspaceId': workspaceId, ...body};

  static RtEvent? fromJson(Map<String, Object?> j) {
    final wid = j['workspaceId'] as String? ?? '';
    DateTime at() =>
        DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now();
    return switch (j['type']) {
      'message' => RtMessage(
          workspaceId: wid,
          id: j['id'] as String,
          authorName: j['authorName'] as String,
          authorOrg: j['authorOrg'] as String? ?? '',
          text: j['text'] as String? ?? '',
          at: at(),
          replyToId: j['replyToId'] as String?,
          threadId: j['threadId'] as String?,
        ),
      'ack' => RtAck(wid, j['id'] as String),
      'receipt' => RtReceipt(wid, j['id'] as String, j['by'] as String,
          read: j['read'] == true, at: at()),
      'typing' =>
        RtTyping(wid, j['name'] as String, typing: j['typing'] == true),
      'edit' =>
        RtEdit(wid, j['id'] as String, j['text'] as String? ?? '', at()),
      'delete' => RtDelete(wid, j['id'] as String, j['by'] as String? ?? ''),
      _ => null,
    };
  }
}

class RtMessage extends RtEvent {
  const RtMessage({
    required String workspaceId,
    required this.id,
    required this.authorName,
    required this.authorOrg,
    required this.text,
    required this.at,
    this.replyToId,
    this.threadId,
  }) : super(workspaceId);
  final String id;
  final String authorName;
  final String authorOrg;
  final String text;
  final DateTime at;
  final String? replyToId;
  final String? threadId;

  @override
  String get type => 'message';
  @override
  Map<String, Object?> get body => {
        'id': id,
        'authorName': authorName,
        'authorOrg': authorOrg,
        'text': text,
        'at': at.toUtc().toIso8601String(),
        if (replyToId != null) 'replyToId': replyToId,
        if (threadId != null) 'threadId': threadId,
      };
}

/// The server stored a message.
class RtAck extends RtEvent {
  const RtAck(super.workspaceId, this.id);
  final String id;
  @override
  String get type => 'ack';
  @override
  Map<String, Object?> get body => {'id': id};
}

/// Someone received ([read] false) or read a message.
class RtReceipt extends RtEvent {
  const RtReceipt(super.workspaceId, this.id, this.by,
      {required this.read, required this.at});
  final String id;
  final String by;
  final bool read;
  final DateTime at;
  @override
  String get type => 'receipt';
  @override
  Map<String, Object?> get body =>
      {'id': id, 'by': by, 'read': read, 'at': at.toUtc().toIso8601String()};
}

class RtTyping extends RtEvent {
  const RtTyping(super.workspaceId, this.name, {required this.typing});
  final String name;
  final bool typing;
  @override
  String get type => 'typing';
  @override
  Map<String, Object?> get body => {'name': name, 'typing': typing};
}

class RtEdit extends RtEvent {
  const RtEdit(super.workspaceId, this.id, this.text, this.at);
  final String id;
  final String text;
  final DateTime at;
  @override
  String get type => 'edit';
  @override
  Map<String, Object?> get body =>
      {'id': id, 'text': text, 'at': at.toUtc().toIso8601String()};
}

class RtDelete extends RtEvent {
  const RtDelete(super.workspaceId, this.id, this.by);
  final String id;
  final String by;
  @override
  String get type => 'delete';
  @override
  Map<String, Object?> get body => {'id': id, 'by': by};
}

/// A live channel to the chat service.
abstract class RealtimeTransport {
  ValueListenable<RealtimeStatus> get status;
  Stream<RtEvent> get events;
  Future<void> connect();

  /// Sends now, or queues until the connection is back.
  void publish(RtEvent e);
  Future<void> dispose();
}

// ─── WebSocket (real server) ──────────────────────────────────────────────

/// Talks JSON over a WebSocket. The first frame authenticates with the
/// session's access token; the server then streams events for the user's
/// workspaces. Reconnects with exponential backoff and replays the outbox.
///
/// Wire format: one JSON object per frame, see [RtEvent.toJson].
class WebSocketRealtime implements RealtimeTransport {
  WebSocketRealtime(this.url, {required this.token, this.connector});
  final Uri url;
  final Future<String?> Function() token;

  /// For tests.
  final WebSocketChannel Function(Uri)? connector;

  final _status = ValueNotifier(RealtimeStatus.offline);
  final _events = StreamController<RtEvent>.broadcast();
  final List<RtEvent> _outbox = [];
  WebSocketChannel? _ch;
  StreamSubscription<Object?>? _sub;
  Timer? _retry;
  int _attempt = 0;
  bool _closed = false;

  @override
  ValueListenable<RealtimeStatus> get status => _status;
  @override
  Stream<RtEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    if (_closed) return;
    _status.value = RealtimeStatus.connecting;
    try {
      final ch = (connector ?? WebSocketChannel.connect)(url);
      await ch.ready;
      final t = await token();
      if (t == null) throw StateError('signed out');
      ch.sink.add(jsonEncode({'type': 'auth', 'token': t}));
      _ch = ch;
      _sub = ch.stream
          .listen(_onFrame, onDone: _onDrop, onError: (_) => _onDrop());
      _attempt = 0;
      _status.value = RealtimeStatus.online;
      final pending = [..._outbox];
      _outbox.clear();
      pending.forEach(publish);
    } catch (_) {
      _onDrop();
    }
  }

  void _onFrame(Object? frame) {
    if (frame is! String) return;
    try {
      final j = jsonDecode(frame);
      if (j is Map<String, Object?>) {
        final e = RtEvent.fromJson(j);
        if (e != null) _events.add(e);
      }
    } catch (_) {
      // Ignore malformed frames; never log their content.
    }
  }

  void _onDrop() {
    _sub?.cancel();
    _sub = null;
    _ch = null;
    if (_closed) return;
    _status.value = RealtimeStatus.offline;
    final wait = Duration(seconds: min(30, 1 << min(_attempt++, 5)));
    _retry?.cancel();
    _retry = Timer(wait, connect);
  }

  @override
  void publish(RtEvent e) {
    final ch = _ch;
    if (ch == null || _status.value != RealtimeStatus.online) {
      _outbox.add(e);
      return;
    }
    ch.sink.add(jsonEncode(e.toJson()));
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    _retry?.cancel();
    await _sub?.cancel();
    await _ch?.sink.close();
    await _events.close();
    _status.value = RealtimeStatus.offline;
  }
}

// ─── Demo (no server) ─────────────────────────────────────────────────────

/// A person on the other end of the demo channel.
class DemoPeer {
  const DemoPeer(this.name, this.org);
  final String name;
  final String org;
}

/// Simulates the chat service on the device: acknowledges your messages,
/// sends delivery and read receipts from the other participants, shows them
/// typing and lets them answer a direct question. Nothing leaves the device.
class DemoRealtime implements RealtimeTransport {
  DemoRealtime({required this.peers, this.speed = 1.0});

  /// Other participants of a workspace (not you).
  final List<DemoPeer> Function(String workspaceId) peers;

  /// 1.0 = realistic delays. Lower is faster (tests).
  final double speed;

  final _status = ValueNotifier(RealtimeStatus.offline);
  final _events = StreamController<RtEvent>.broadcast();
  final List<RtEvent> _outbox = [];
  final List<Timer> _timers = [];
  final Map<String, DateTime> _lastReply = {};
  final _rand = Random(7);
  bool _closed = false;

  @override
  ValueListenable<RealtimeStatus> get status => _status;
  @override
  Stream<RtEvent> get events => _events.stream;

  void _later(int ms, void Function() f) {
    if (_closed) return;
    _timers.add(Timer(Duration(milliseconds: (ms * speed).round()), () {
      if (!_closed) f();
    }));
  }

  void _emit(RtEvent e) {
    if (!_closed) _events.add(e);
  }

  @override
  Future<void> connect() async {
    _status.value = RealtimeStatus.connecting;
    _later(500, () {
      _status.value = RealtimeStatus.online;
      final pending = [..._outbox];
      _outbox.clear();
      pending.forEach(publish);
    });
  }

  /// Drops the connection for a few seconds, as a train tunnel would.
  void simulateDrop() {
    _status.value = RealtimeStatus.offline;
    _later(3500, connect);
  }

  @override
  void publish(RtEvent e) {
    if (_status.value != RealtimeStatus.online) {
      _outbox.add(e);
      return;
    }
    if (e is! RtMessage) return;
    final wid = e.workspaceId;
    final others = peers(wid);
    _later(250 + _rand.nextInt(250), () => _emit(RtAck(wid, e.id)));
    for (var i = 0; i < others.length; i++) {
      _later(
          900 + i * 200,
          () => _emit(RtReceipt(wid, e.id, others[i].name,
              read: false, at: DateTime.now())));
      _later(
          2400 + i * 900,
          () => _emit(RtReceipt(wid, e.id, others[i].name,
              read: true, at: DateTime.now())));
    }

    // A direct question gets an answer, at most once every 20 seconds.
    final text = e.text.toLowerCase();
    final addressed = others.where(
        (p) => text.contains('@${p.name.split(' ').first.toLowerCase()}'));
    final asks = text.trim().endsWith('?') || addressed.isNotEmpty;
    final last = _lastReply[wid];
    if (!asks ||
        e.threadId != null && addressed.isEmpty ||
        others.isEmpty ||
        (last != null && DateTime.now().difference(last).inSeconds < 20)) {
      return;
    }
    _lastReply[wid] = DateTime.now();
    final who = addressed.isNotEmpty
        ? addressed.first
        : others.firstWhere((p) => p.org != others.first.org,
            orElse: () => others.first);
    _later(2600, () => _emit(RtTyping(wid, who.name, typing: true)));
    _later(5600, () {
      _emit(RtTyping(wid, who.name, typing: false));
      _emit(RtMessage(
        workspaceId: wid,
        id: 'rt-${DateTime.now().microsecondsSinceEpoch}',
        authorName: who.name,
        authorOrg: who.org,
        text: _replyTo(text),
        at: DateTime.now(),
        replyToId: e.id,
        threadId: e.threadId,
      ));
    });
  }

  String _replyTo(String t) {
    if (t.contains('staging') || t.contains('build')) {
      return 'Got it, we will review staging and come back by tomorrow.';
    }
    if (t.contains('invoice') || t.contains('pay')) {
      return 'Checking with finance, will confirm the payment date today.';
    }
    if (t.contains('content') || t.contains('copy')) {
      return 'Our team is finishing the content, expect it by Friday.';
    }
    if (t.contains('call') || t.contains('meet')) {
      return 'Works for me. Send an invite?';
    }
    return const [
      'Thanks, noted. Will get back to you shortly.',
      'Makes sense. Let me check internally and confirm.',
      'Yes, go ahead with that.',
    ][_rand.nextInt(3)];
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    for (final t in _timers) {
      t.cancel();
    }
    await _events.close();
  }
}
