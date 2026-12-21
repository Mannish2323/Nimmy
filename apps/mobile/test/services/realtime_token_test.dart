import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nimmy/services/voice/voice_token_client.dart';

void main() {
  test('Live requires a current login before any network request', () async {
    var called = false;
    final client = VoiceTokenClient(
      baseUrl: 'https://example.org',
      realtime: true,
      client: MockClient((_) async {
        called = true;
        return http.Response('', 401);
      }),
    );
    addTearDown(client.close);
    await expectLater(client.fetch(), throwsA(isA<VoiceTokenException>()
        .having((e) => e.code, 'code', 'authentication_required')));
    expect(called, isFalse);
  });

  for (final agent in ['Nimmy', 'nimmy-voice']) {
    test('Live requests only the conversational agent ($agent)', () async {
      final client = VoiceTokenClient(
        baseUrl: 'https://example.org',
        realtime: true,
        accessTokenProvider: () async => 'test',
        client: MockClient((request) async {
          expect(request.url.queryParameters['mode'], 'realtime');
          expect(request.headers['authorization'], 'Bearer test');
          return http.Response(jsonEncode({
            'url': 'wss://example.livekit.cloud',
            'room': 'test',
            'identity': 'user',
            'token': 'test',
            'agent_name': agent,
          }), 200);
        }),
      );
      addTearDown(client.close);
      if (agent == 'Nimmy') {
        expect((await client.fetch()).agentName, agent);
      } else {
        await expectLater(client.fetch(), throwsA(isA<VoiceTokenException>()));
      }
    });
  }
}
