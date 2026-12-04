import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../models/models.dart';
import 'call_session.dart';

/// Where to get call tokens. Set at build time:
/// `--dart-define=HMS_API_URL=https://api.example.com`.
/// Without it the app uses the on-device demo call.
const hmsApiUrl = String.fromEnvironment('HMS_API_URL');

/// A LiveKit room URL and a short-lived access token for it.
typedef CallGrant = ({String url, String token});

/// Asks the backend for a room token. The LiveKit API key and secret live
/// only on the server; the client sends its own session token.
Future<CallGrant> fetchCallGrant({
  required String workspaceId,
  required String? bearer,
  required bool video,
  required bool aiInvited,
  String baseUrl = hmsApiUrl,
  http.Client? client,
}) async {
  if (bearer == null) throw StateError('Signed out');
  final c = client ?? http.Client();
  try {
    final res = await c.post(
      Uri.parse('$baseUrl/v1/workspaces/$workspaceId/calls/token'),
      headers: {
        'Authorization': 'Bearer $bearer',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'video': video, 'aiNotes': aiInvited}),
    );
    if (res.statusCode == 403) {
      throw StateError('You are not allowed to join calls in this workspace.');
    }
    if (res.statusCode != 200) {
      throw StateError('The call service is unavailable (${res.statusCode}).');
    }
    final j = jsonDecode(res.body) as Map<String, Object?>;
    return (url: j['url'] as String, token: j['token'] as String);
  } finally {
    if (client == null) c.close();
  }
}

/// A real call over LiveKit: audio, video, participants, connection
/// quality, reconnection, the AI agent's transcription and suggestions.
class LiveKitCallSession extends CallSession {
  LiveKitCallSession({required this.grant, required this.analyze});

  final Future<CallGrant> Function() grant;
  final SuggestionAnalyzer analyze;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  List<CallPeer> _peers = [];

  @override
  List<CallPeer> get peers => _peers;

  @override
  bool get isDemo => false;

  @override
  Future<void> join({required bool mic, required bool cam}) async {
    phase = CallPhase.connecting;
    error = null;
    changed();
    try {
      final g = await grant();
      final room = lk.Room(
        roomOptions: const lk.RoomOptions(adaptiveStream: true, dynacast: true),
      );
      _room = room;
      _events = room.createListener();
      _wire(_events!);
      await room.connect(g.url, g.token);
      phase = CallPhase.connected;
      connectedAt = DateTime.now();
      await setMic(mic);
      await setCam(cam);
      _sync();
    } catch (e) {
      phase = CallPhase.failed;
      error = e is StateError ? e.message : 'Could not connect to the call.';
      changed();
    }
  }

  void _wire(lk.EventsListener<lk.RoomEvent> l) {
    l
      ..on<lk.RoomReconnectingEvent>((_) {
        phase = CallPhase.reconnecting;
        changed();
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        phase = CallPhase.connected;
        _sync();
      })
      ..on<lk.RoomDisconnectedEvent>((e) {
        if (phase != CallPhase.ended) {
          phase = CallPhase.failed;
          error = 'The call was disconnected.';
          changed();
        }
      })
      ..on<lk.ParticipantConnectedEvent>((_) => _sync())
      ..on<lk.ParticipantDisconnectedEvent>((_) => _sync())
      ..on<lk.TrackSubscribedEvent>((_) => _sync())
      ..on<lk.TrackUnsubscribedEvent>((_) => _sync())
      ..on<lk.TrackMutedEvent>((_) => _sync())
      ..on<lk.TrackUnmutedEvent>((_) => _sync())
      ..on<lk.LocalTrackPublishedEvent>((_) => _sync())
      ..on<lk.ActiveSpeakersChangedEvent>((_) => _sync())
      ..on<lk.ParticipantConnectionQualityUpdatedEvent>((_) => _sync())
      ..on<lk.TranscriptionEvent>((e) {
        for (final seg in e.segments.where((s) => s.isFinal)) {
          final p = e.participant;
          final line = TranscriptLine(
            p.name.isEmpty ? p.identity : p.name,
            seg.text,
            seg.lastReceivedTime,
            isAi: p.kind == lk.ParticipantKind.AGENT,
          );
          transcript.add(line);
          final s = line.isAi ? null : analyze(line);
          if (s != null) suggestions.add(s);
        }
        changed();
      })
      // The Group Manager agent can also push suggestions as data messages.
      ..on<lk.DataReceivedEvent>((e) {
        if (e.topic != 'hms.suggestion') return;
        try {
          final j = jsonDecode(utf8.decode(e.data)) as Map<String, Object?>;
          suggestions.add(CallSuggestion(
            text: j['text'] as String? ?? '',
            evidence: j['evidence'] as String?,
            clauseRef: j['clauseRef'] as String?,
            request: j['request'] as String?,
            at: DateTime.now(),
          ));
          changed();
        } catch (_) {
          // Ignore malformed payloads; never log their content.
        }
      });
  }

  static NetQuality _q(lk.ConnectionQuality q) => switch (q) {
        lk.ConnectionQuality.excellent => NetQuality.excellent,
        lk.ConnectionQuality.good => NetQuality.good,
        lk.ConnectionQuality.poor => NetQuality.poor,
        lk.ConnectionQuality.lost => NetQuality.lost,
        lk.ConnectionQuality.unknown => NetQuality.unknown,
      };

  void _sync() {
    final room = _room;
    if (room == null) return;
    CallPeer peer(lk.Participant p, {bool local = false}) => CallPeer(
          id: p.identity,
          name: local ? 'You' : (p.name.isEmpty ? p.identity : p.name),
          isLocal: local,
          isAi: p.kind == lk.ParticipantKind.AGENT,
          micOn: p.isMicrophoneEnabled(),
          camOn: p.isCameraEnabled(),
          speaking: p.isSpeaking,
          quality: _q(p.connectionQuality),
        );
    _peers = [
      if (room.localParticipant != null)
        peer(room.localParticipant!, local: true),
      for (final p in room.remoteParticipants.values) peer(p),
    ];
    changed();
  }

  lk.Participant? _find(String identity) {
    final room = _room;
    if (room == null) return null;
    if (room.localParticipant?.identity == identity)
      return room.localParticipant;
    return room.remoteParticipants[identity];
  }

  @override
  Widget? videoView(CallPeer p) {
    final part = _find(p.id);
    if (part == null) return null;
    for (final pub in part.videoTrackPublications) {
      final t = pub.track;
      if (t is lk.VideoTrack && !pub.muted) {
        return lk.VideoTrackRenderer(t, fit: lk.VideoViewFit.cover);
      }
    }
    return null;
  }

  @override
  Future<void> setMic(bool on) async {
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(on);
      micOn = on;
    } catch (_) {
      micOn = false;
      error = 'Microphone access is off. Allow it in Settings to talk.';
    }
    _sync();
  }

  @override
  Future<void> setCam(bool on) async {
    try {
      await _room?.localParticipant?.setCameraEnabled(on);
      camOn = on;
    } catch (_) {
      camOn = false;
      error = 'Camera access is off. Allow it in Settings to share video.';
    }
    _sync();
  }

  @override
  Future<void> leave() async {
    phase = CallPhase.ended;
    await _events?.dispose();
    await _room?.disconnect();
    await _room?.dispose();
    _room = null;
    changed();
  }

  @override
  void dispose() {
    _events?.dispose();
    _room?.dispose();
    super.dispose();
  }
}
