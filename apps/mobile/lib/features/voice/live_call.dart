import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/state/nimmy_controller.dart';
import '../../core/state/companion_settings_controller.dart';
import '../../models/companion_config.dart' show NimmyCompanionConfig;
import '../../services/auth/auth_service.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_token_client.dart';
import '../../services/voice/wake_word_service.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';
import 'microphone_admission.dart';

/// A conversation-only call. No data messages are routed to the tool pipeline.
/// LiveKit transports both audio tracks. Gemini Live owns turn interruption.
class LiveCall extends StatefulWidget {
  const LiveCall({super.key});

  @override
  State<LiveCall> createState() => _LiveCallState();
}

class _LiveCallState extends State<LiveCall> with WidgetsBindingObserver {
  final _ticket = TextEditingController();
  lk.Room? _room;
  VoiceTokenClient? _client;
  WakeWordService? _wake;
  NimmyController? _owner;
  int? _session;
  Object? _lease;
  Timer? _meter;
  Timer? _deadline;
  bool _closing = false;
  bool _connected = false;
  bool _permissionDialog = false;
  String? _error;
  double? _level;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        !(state == AppLifecycleState.inactive && _permissionDialog)) {
      _ticket.clear();
      unawaited(_end());
    }
  }

  void _checkOwner() {
    if (_owner?.sessionActive != true || _owner?.sessionGeneration != _session) {
      unawaited(_end());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _ticket.dispose();
    unawaited(_end());
    super.dispose();
  }

  Future<void> _end([String? error]) async {
    final lease = _lease;
    if (lease == null || _closing) return;
    _closing = true;
    _lease = null;
    _owner?.removeListener(_checkOwner);
    _meter?.cancel();
    _deadline?.cancel();
    _client?.close();
    _client = null;
    final room = _room;
    _room = null;
    _connected = false;
    _speaking = false;
    _level = null;
    _error = error;
    if (mounted && !_disposed) setState(() {});
    try {
      await room?.disconnect();
    } catch (_) {
      // Dispose local tracks even when signalling is offline.
    } finally {
      try {
        await room?.dispose();
      } catch (_) {
        _error = 'Audio cleanup could not be confirmed. Reopen voice.';
      } finally {
        try {
          await _wake?.releaseAudio(lease, resumeWake: _error == null &&
              _owner?.sessionActive == true && _owner?.sessionGeneration == _session &&
              WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
        } finally {
          _closing = false;
          if (mounted && !_disposed) setState(() {});
        }
      }
    }
  }

  bool _disposed = false;

  Future<void> _start(bool paired) async {
    if (_lease != null || _closing) return;
    final owner = context.read<NimmyController>();
    if (!owner.sessionActive || owner.isBusy) return;
    final config = context.read<AppConfig>();
    final auth = context.read<AuthService>();
    final permissions = context.read<PermissionService>();
    final wake = context.read<WakeWordService>();
    final ticket = _ticket.text.trim();
    _ticket.clear();
    if (paired && !RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(ticket)) {
      setState(() => _error = 'Use a temporary room token from your Nimmy server.');
      return;
    }
    _wake = wake;
    _owner = owner;
    _session = owner.sessionGeneration;
    owner.addListener(_checkOwner);
    final lease = Object();
    setState(() {
      _lease = lease;
      _error = null;
    });
    bool current() => mounted && identical(_lease, lease);
    try {
      final access = context.read<OwnerLockService?>();
      final route = ModalRoute.of(context);
      _permissionDialog = true;
      final permission = await permissions.request(NimmyPermission.microphone);
      final admitted = await microphoneAdmitted(access,
          () => current() && route?.isCurrent == true);
      _permissionDialog = false;
      if (!current()) return;
      if (permission != NimmyPermissionStatus.allowed || !admitted) {
        return await _end('Allow microphone access and retry in the foreground.');
      }
      final acquired = await wake.acquireAudio(lease);
      if (!current()) {
        if (acquired) await wake.releaseAudio(lease, resumeWake: false);
        return;
      }
      if (!acquired) return await _end('Stop other audio and retry.');
      final String url;
      final String token;
      String? expectedRoom;
      String? expectedIdentity;
      if (paired) {
        url = 'wss://nimmy-gnq0ra7y.livekit.cloud';
        token = ticket;
      } else {
        final client = VoiceTokenClient(
          baseUrl: config.aiBaseUrl,
          realtime: true,
          accessTokenProvider: () async => auth.accessToken,
        );
        _client = client;
        final credentials = await client.fetch();
        if (!current()) return;
        if (credentials.isExpired) return await _end('Session expired. Retry.');
        url = credentials.url;
        token = credentials.token;
        expectedRoom = credentials.room;
        expectedIdentity = credentials.identity;
      }
      final room = lk.Room();
      _room = room;
      _deadline = Timer(const Duration(seconds: 35), () {
        if (current()) unawaited(_end('No agent audio. Check Nimmy dispatch and retry.'));
      });
      await room.connect(url, token);
      if (!current()) return;
      final local = room.localParticipant;
      if (local == null) return await _end('Room unavailable.');
      if (!paired && (room.name != expectedRoom || local.identity != expectedIdentity)) {
        return await _end('Room details changed. Start a fresh call.');
      }
      // Wait for agent dispatch before publishing any microphone audio.
      while (current() && room.agentParticipants.isEmpty) {
        if (room.connectionState == lk.ConnectionState.disconnected) {
          return await _end('Disconnected before Nimmy joined. Retry.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!current()) return;
      if (room.agentParticipants.length != 1 || room.remoteParticipants.length != 1) {
        return await _end('A private Nimmy room is required.');
      }
      final agent = room.agentParticipants.single;
      await local.setMicrophoneEnabled(true);
      if (!current()) {
        await local.setMicrophoneEnabled(false);
        return;
      }
      _meter = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!current()) return;
        if (room.connectionState == lk.ConnectionState.disconnected) {
          unawaited(_end('Call disconnected. Tap to reconnect.'));
          return;
        }
        if (room.remoteParticipants.length != 1 ||
            !identical(room.remoteParticipants[agent.identity], agent)) {
          unawaited(_end('Room participants changed. Start a fresh call.'));
          return;
        }
        if (!agent.audioTrackPublications.any((a) => a.track != null)) {
          if (_connected) unawaited(_end('Nimmy audio stopped. Retry.'));
          return;
        }
        _deadline?.cancel();
        final speaking = agent.isSpeaking && !local.isSpeaking;
        final level = speaking ? agent.audioLevel : local.audioLevel;
        if (_connected && speaking == _speaking && level == _level) return;
        setState(() {
          _connected = true;
          _speaking = speaking;
          _level = level;
        });
      });
    } on VoiceTokenException catch (e) {
      if (current()) await _end(e.message);
    } catch (_) {
      if (current()) await _end('Unable to join. Check network, room token and microphone.');
    } finally {
      _permissionDialog = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = context.read<AppConfig>();
    final name = context.watch<CompanionSettingsController?>()?.config.assistantName ??
        NimmyCompanionConfig.defaultAssistantName;
    final paired = !config.hasSecureAiEndpoint || config.usesChatOnlyGateway ||
        !context.read<AuthService>().isAuthenticated;
    final active = _lease != null;
    return Scaffold(
      backgroundColor: const Color(0xff0b1021),
      appBar: AppBar(title: Text('$name Live', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('GEMINI LIVE  ·  AOEDE', textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xff9ef5eb), letterSpacing: 2)),
          Center(child: NimmyOrbWidget(
            auroraBloom: true, size: 248, audioLevel: _level,
            state: !_connected ? NimmyOrbState.idle :
                _speaking ? NimmyOrbState.speaking : NimmyOrbState.listening,
          )),
          Text(_error ?? (_connected ? (_speaking ? 'Speaking · interrupt anytime' :
              'Listening…') : active ? 'Joining · microphone may be on' :
              'Talk in Hindi, English or Hinglish'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 21)),
          const SizedBox(height: 20),
          const Text('Your microphone stays on during the call. Audio goes to LiveKit and Gemini. No device actions.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
          if (!active && paired) ...[
            const SizedBox(height: 20),
            const Text('No signed-in voice backend in this session. Use a temporary Nimmy room token. Never enter an API key.',
                style: TextStyle(color: Colors.white)),
            TextField(controller: _ticket, obscureText: true, enableSuggestions: false,
                autocorrect: false, style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(hintText: 'Temporary room token',
                    hintStyle: TextStyle(color: Colors.white70))),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _closing ? null : active ? () => _end() : () => _start(paired),
            icon: Icon(active ? Icons.call_end : Icons.call),
            label: Text(_closing ? 'Ending…' : active ? 'End call' : 'Start live call'),
          ),
        ],
      )),
    );
  }
}
