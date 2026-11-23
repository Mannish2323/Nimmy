import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nimmy/services/voice/voice_token_client.dart';

void main() {
  group('VoiceTokenClient', () {
    test('sends auth + device headers and parses credentials', () async {
      late http.Request captured;
      final client = VoiceTokenClient(
        baseUrl: 'http://localhost:8000/',
        accessTokenProvider: () async => 'access-token',
        deviceIdProvider: () async => 'device_1234',
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'url': 'wss://example.livekit.cloud',
              'token': 'signed-token',
              'room': 'nimmy-user-abc-1234',
              'identity': 'user-abc',
              'agent_name': 'nimmy-voice',
              'expires_at': '2030-01-01T00:00:00+00:00',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final credentials = await client.fetch();

      expect(captured.url.path, '/api/v1/voice/token');
      expect(captured.headers['authorization'], 'Bearer access-token');
      expect(captured.headers['x-nimmy-device-id'], 'device_1234');
      expect(credentials.url, 'wss://example.livekit.cloud');
      expect(credentials.token, 'signed-token');
      expect(credentials.identity, 'user-abc');
      expect(credentials.agentName, 'nimmy-voice');
      expect(credentials.isExpired, isFalse);
    });

    test('surfaces structured server errors', () async {
      final client = VoiceTokenClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'detail': {
                'code': 'authentication_required',
                'message': 'Sign in to use voice.',
              },
            }),
            401,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );

      await expectLater(
        client.fetch(),
        throwsA(
          isA<VoiceTokenException>()
              .having((e) => e.code, 'code', 'authentication_required')
              .having((e) => e.message, 'message', 'Sign in to use voice.'),
        ),
      );
    });

    test('rejects incomplete success payloads', () async {
      final client = VoiceTokenClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'url': 'wss://example.livekit.cloud'}),
            200,
          ),
        ),
      );

      await expectLater(
        client.fetch(),
        throwsA(
          isA<VoiceTokenException>().having(
            (e) => e.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    });
  });
}
