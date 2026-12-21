import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Scoped connection details returned by `POST /api/v1/voice/token`.
class VoiceCredentials {
  const VoiceCredentials({
    required this.url,
    required this.token,
    required this.room,
    required this.identity,
    required this.agentName,
    this.expiresAt,
  });

  final String url;
  final String token;
  final String room;
  final String identity;
  final String agentName;
  final DateTime? expiresAt;

  bool get isExpired {
    final expiry = expiresAt;
    return expiry != null && expiry.isBefore(DateTime.now().toUtc());
  }
}

class VoiceTokenException implements Exception {
  const VoiceTokenException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => 'VoiceTokenException(${code ?? 'unknown'}): $message';
}

abstract interface class VoiceTokenSource {
  Future<VoiceCredentials> fetch();

  /// Releases the underlying HTTP client, if any.
  void close();
}

/// Fetches a short-lived, room-scoped LiveKit token from the Nimmy AI brain.
///
/// The LiveKit API secret never reaches the app; only the signed token does.
class VoiceTokenClient implements VoiceTokenSource {
  VoiceTokenClient({
    required String baseUrl,
    http.Client? client,
    this.accessTokenProvider,
    this.realtime = false,
    this.deviceIdProvider,
    this.timeout = const Duration(seconds: 10),
  }) : _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = client ?? http.Client();

  final String _baseUrl;
  final bool realtime;
  final http.Client _client;
  final Future<String?> Function()? accessTokenProvider;
  final Future<String?> Function()? deviceIdProvider;
  final Duration timeout;

  @override
  Future<VoiceCredentials> fetch() async {
    final headers = <String, String>{
      'content-type': 'application/json',
      'accept': 'application/json',
    };

    final accessToken = await accessTokenProvider?.call();
    if (realtime && (accessToken == null || accessToken.trim().isEmpty)) {
      throw const VoiceTokenException(
        'Sign in again to start Nimmy Live.',
        code: 'authentication_required',
      );
    }
    if (accessToken != null && accessToken.isNotEmpty) {
      headers['authorization'] = 'Bearer $accessToken';
    }

    final deviceId = await deviceIdProvider?.call();
    if (deviceId != null && deviceId.isNotEmpty) {
      headers['x-nimmy-device-id'] = deviceId;
    }

    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_baseUrl/api/v1/voice/token').replace(
              queryParameters: realtime ? const {'mode': 'realtime'} : null,
            ),
            headers: headers,
            body: jsonEncode(const {'client': 'nimmy-mobile'}),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const VoiceTokenException(
        'The voice service did not respond in time.',
        code: 'timeout',
      );
    } catch (_) {
      throw const VoiceTokenException(
        'Could not reach the voice service.',
        code: 'network_error',
      );
    }

    final body = _decodeBody(response.body);

    if (response.statusCode != 200) {
      throw VoiceTokenException(
        _errorMessage(body, response.statusCode),
        code: _errorCode(body, response.statusCode),
      );
    }

    final url = body['url'];
    final token = body['token'];
    final room = body['room'];
    final identity = body['identity'];
    if (url is! String ||
        token is! String ||
        room is! String ||
        identity is! String ||
        url.isEmpty ||
        token.isEmpty) {
      throw const VoiceTokenException(
        'The voice service returned an invalid session.',
        code: 'invalid_response',
      );
    }

    final endpoint = Uri.tryParse(url);
    if (realtime && (body['agent_name'] != 'Nimmy' ||
        endpoint == null || endpoint.scheme != 'wss' || endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty || endpoint.hasQuery || endpoint.hasFragment ||
        room.trim().isEmpty || identity.trim().isEmpty)) {
      throw const VoiceTokenException(
        'Update the signed-in voice backend to support Nimmy Live.',
        code: 'wrong_agent',
      );
    }
    return VoiceCredentials(
      url: url,
      token: token,
      room: room,
      identity: identity,
      agentName: body['agent_name'] is String
          ? body['agent_name']! as String
          : 'nimmy-voice',
      expiresAt: DateTime.tryParse(body['expires_at']?.toString() ?? ''),
    );
  }

  @override
  void close() => _client.close();

  static Map<String, Object?> _decodeBody(String raw) {
    if (raw.isEmpty) return const <String, Object?>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, Object?>{};
      return <String, Object?>{
        for (final entry in decoded.entries) entry.key.toString(): entry.value,
      };
    } on FormatException {
      return const <String, Object?>{};
    }
  }

  static String _errorMessage(Map<String, Object?> body, int status) {
    final detail = body['detail'];
    if (detail is Map) {
      final message = detail['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    if (detail is String && detail.isNotEmpty) return detail;
    return 'The voice service rejected the request (HTTP $status).';
  }

  static String _errorCode(Map<String, Object?> body, int status) {
    final detail = body['detail'];
    if (detail is Map) {
      final code = detail['code'];
      if (code is String && code.isNotEmpty) return code;
    }
    return 'http_$status';
  }
}
