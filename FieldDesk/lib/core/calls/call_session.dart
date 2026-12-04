import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../models/models.dart';

enum CallPhase { idle, connecting, connected, reconnecting, ended, failed }

enum NetQuality { excellent, good, poor, lost, unknown }

/// Someone in the call. [isAi] marks the Group Manager agent.
class CallPeer {
  CallPeer({
    required this.id,
    required this.name,
    this.org,
    this.isLocal = false,
    this.isAi = false,
    this.micOn = true,
    this.camOn = false,
    this.speaking = false,
    this.quality = NetQuality.good,
  });
  final String id;
  final String name;
  final String? org;
  final bool isLocal;
  final bool isAi;
  bool micOn;
  bool camOn;
  bool speaking;
  NetQuality quality;
}

/// Something the AI noticed during the call, with the clause it relates to.
class CallSuggestion {
  const CallSuggestion({
    required this.text,
    required this.at,
    this.evidence,
    this.clauseRef,
    this.request,
  });
  final String text;
  final DateTime at;
  final String? evidence;
  final String? clauseRef;

  /// The words that triggered it, to hold after the call.
  final String? request;
}

/// A live call. The UI depends only on this; LiveKit and the demo both
/// implement it.
abstract class CallSession extends ChangeNotifier {
  CallPhase phase = CallPhase.idle;
  String? error;
  DateTime? connectedAt;
  bool micOn = true;
  bool camOn = false;
  final List<TranscriptLine> transcript = [];
  final List<CallSuggestion> suggestions = [];

  List<CallPeer> get peers;
  CallPeer? get local => peers.where((p) => p.isLocal).firstOrNull;
  bool get aiPresent => peers.any((p) => p.isAi);

  /// True when no media is sent (the on-device demo).
  bool get isDemo;

  Future<void> join({required bool mic, required bool cam});
  Future<void> setMic(bool on);
  Future<void> setCam(bool on);
  Future<void> leave();

  /// Live video for a participant, when there is any.
  Widget? videoView(CallPeer p) => null;

  bool _disposed = false;
  bool get disposed => _disposed;

  void changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Turns a final transcript line into a suggestion, or null.
typedef SuggestionAnalyzer = CallSuggestion? Function(TranscriptLine line);

/// A call simulated on the device: people join, talk, the network wobbles
/// and the Group Manager transcribes. No audio or video leaves the device.
class DemoCallSession extends CallSession {
  DemoCallSession({
    required this.me,
    required this.others,
    required this.aiInvited,
    required this.analyze,
    this.speed = 1.0,
  });

  /// You.
  final String me;

  /// Everyone else invited: (name, organization).
  final List<(String, String)> others;
  final bool aiInvited;
  final SuggestionAnalyzer analyze;
  final double speed;

  final List<CallPeer> _peers = [];
  final List<Timer> _timers = [];
  final _rand = Random(3);
  int _line = 0;

  @override
  List<CallPeer> get peers => List.unmodifiable(_peers);

  @override
  bool get isDemo => true;

  void _later(int ms, void Function() f) =>
      _timers.add(Timer(Duration(milliseconds: (ms * speed).round()), () {
        if (!disposed && phase != CallPhase.ended) f();
      }));

  @override
  Future<void> join({required bool mic, required bool cam}) async {
    micOn = mic;
    camOn = cam;
    phase = CallPhase.connecting;
    changed();
    _later(900, () {
      phase = CallPhase.connected;
      connectedAt = DateTime.now();
      _peers.add(CallPeer(
          id: 'local', name: me, isLocal: true, micOn: mic, camOn: cam));
      changed();
    });
    for (var i = 0; i < others.length; i++) {
      final (name, org) = others[i];
      _later(1800 + i * 1400, () {
        _peers.add(CallPeer(
            id: 'p$i',
            name: name,
            org: org,
            camOn: i.isEven,
            quality: NetQuality.excellent));
        changed();
      });
    }
    if (aiInvited) {
      _later(2600, () {
        _peers.add(CallPeer(
            id: 'agent', name: 'Group Manager', isAi: true, micOn: false));
        changed();
        _scheduleLine();
      });
    }
    _timers.add(Timer.periodic(
        Duration(milliseconds: (5000 * speed).round()), (_) => _wobble()));
  }

  List<(String, String)> get _script {
    final client = others.where((o) => o.$2 != others.first.$2).firstOrNull ??
        others.firstOrNull;
    final team = others.firstOrNull;
    final c = client?.$1 ?? 'Client';
    final t = team?.$1 ?? 'Team';
    return [
      (
        c,
        'Thanks for joining. Quick update, the content for the About page is almost ready.'
      ),
      (
        t,
        'Great. Staging has five of the six screens, checkout goes up tomorrow.'
      ),
      (
        c,
        'Can we also add a blog section before launch? Marketing is asking for it.'
      ),
      (
        t,
        'That would be outside the six screens, so we will send an estimate first.'
      ),
      (c, 'Okay, agreed. Let us keep the launch on January 20.'),
      (t, 'I will share the staging link and test accounts by Friday.'),
      (c, 'Perfect, thanks everyone.'),
    ];
  }

  void _scheduleLine() {
    final script = _script;
    if (_line >= script.length) return;
    _later(3600 + _rand.nextInt(1200), () {
      final (who, text) = script[_line++];
      for (final p in _peers) {
        p.speaking = p.name == who;
      }
      final line = TranscriptLine(who, text, DateTime.now());
      transcript.add(line);
      final s = analyze(line);
      if (s != null) suggestions.add(s);
      changed();
      _later(2400, () {
        for (final p in _peers) {
          p.speaking = false;
        }
        changed();
      });
      _scheduleLine();
    });
  }

  void _wobble() {
    if (phase != CallPhase.connected) return;
    for (final p in _peers) {
      if (p.isAi) continue;
      final r = _rand.nextInt(10);
      p.quality = r < 6
          ? NetQuality.excellent
          : r < 9
              ? NetQuality.good
              : NetQuality.poor;
    }
    changed();
  }

  /// Drops the connection and reconnects, as on a weak mobile network.
  void simulateDrop() {
    if (phase != CallPhase.connected) return;
    phase = CallPhase.reconnecting;
    for (final p in _peers) {
      if (p.isLocal) p.quality = NetQuality.lost;
    }
    changed();
    _later(3200, () {
      phase = CallPhase.connected;
      for (final p in _peers) {
        if (p.isLocal) p.quality = NetQuality.good;
      }
      changed();
    });
  }

  @override
  Future<void> setMic(bool on) async {
    micOn = on;
    local?.micOn = on;
    changed();
  }

  @override
  Future<void> setCam(bool on) async {
    camOn = on;
    local?.camOn = on;
    changed();
  }

  @override
  Future<void> leave() async {
    for (final t in _timers) {
      t.cancel();
    }
    phase = CallPhase.ended;
    changed();
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }
}
