import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:nimmy/services/voice/livekit_voice_service.dart';
import 'package:nimmy/services/voice/voice_protocol.dart';
import 'package:nimmy/services/voice/voice_token_client.dart';

class _Source implements VoiceTokenSource {
  @override
  Future<VoiceCredentials> fetch() async => const VoiceCredentials(
    url: 'wss://example.invalid',
    token: 'fixture',
    room: 'fixture',
    identity: 'owner',
    agentName: 'nimmy-voice',
  );
  @override
  void close() {}
}

class _Room extends Fake implements lk.Room {
  final stream = lk.EventsEmitter<lk.RoomEvent>();
  @override
  late final _Participant localParticipant = _Participant(this);
  @override
  lk.EventsListener<lk.RoomEvent> createListener({bool synchronized = false}) =>
      lk.EventsListener(stream);
  void receive(Map<String, Object?> message) {
    stream.streamCtrl.add(
      lk.DataReceivedEvent(
        participant: null,
        topic: VoiceProtocol.topic,
        data: utf8.encode(VoiceProtocol.encode(message)),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #connect || call.memberName == #disconnect) {
      return Future<void>.value();
    }
    if (call.memberName == #dispose) return stream.dispose();
    return super.noSuchMethod(call);
  }
}

class _Participant extends Fake implements lk.LocalParticipant {
  _Participant(this.owner);
  final _Room owner;
  final mic = <bool>[];
  String? request;
  Completer<void>? sending;
  bool deny = false;
  @override
  Future<lk.LocalTrackPublication?> setMicrophoneEnabled(
    bool enabled, {
    lk.AudioCaptureOptions? audioCaptureOptions,
  }) async {
    mic.add(enabled);
    if (enabled && deny) throw StateError('permission denied');
    return null;
  }

  @override
  Future<void> publishData(
    List<int> data, {
    bool? reliable,
    List<String>? destinationIdentities,
    String? topic,
  }) async {
    final message = VoiceProtocol.decode(data)!;
    switch (message['type']) {
      case 'ping':
        owner.receive({'type': 'state', 'value': 'idle'});
      case 'capture.start':
        request = message['request_id'] as String;
      case 'capture.stop':
      case 'capture.cancel':
        await sending?.future;
    }
  }
}

void main() {
  late _Room room;
  late LiveKitVoiceService service;
  late _Participant local;
  final finals = <String>[];
  Future<bool> start() async => (await service.startCommandCapture(
    onTranscript: (text, finalResult) {
      if (finalResult) finals.add(text);
    },
    onError: (_) {},
    onStatus: (_) {},
  )).started;
  setUp(() {
    finals.clear();
    room = _Room();
    local = room.localParticipant;
    service = LiveKitVoiceService(
      tokenSource: _Source(),
      roomFactory: () => room,
    );
  });
  tearDown(() => service.shutdown());
  for (final cancel in [false, true]) {
    test(
      'mute before delayed ${cancel ? "cancel" : "stop"} and block overlapping retry',
      () async {
        expect(await start(), isTrue);
        final pending = local.sending = Completer<void>();
        final closing = cancel
            ? service.cancelListening()
            : service.stopListening();
        try {
          expect(local.mic, [true, false]);
          expect(await start(), isFalse);
        } finally {
          pending.complete();
          await closing;
        }
        expect(await start(), isTrue);
      },
    );
  }
  test('duplicate final transcripts cannot trigger two commands', () async {
    expect(await start(), isTrue);
    for (var i = 0; i < 2; i++) {
      room.receive({
        'type': 'transcript',
        'request_id': local.request,
        'text': 'hello',
        'final': true,
      });
    }
    await Future<void>.delayed(Duration.zero);
    expect(finals, ['hello']);
    expect(local.mic, [true, false]);
  });
  test('denied capture releases any partial track and permits retry', () async {
    local.deny = true;
    expect(await start(), isFalse);
    expect(local.mic, [true, false]);
    local.deny = false;
    expect(await start(), isTrue);
  });
}
