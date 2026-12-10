import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

class AiToolProposalPayload {
  const AiToolProposalPayload({
    required this.requestId,
    required this.toolName,
    required this.intent,
    required this.arguments,
    required this.requiresConfirmation,
    required this.summary,
    this.expiresAt,
  });

  final String requestId;
  final String toolName;
  final String intent;
  final Map<String, dynamic> arguments;
  final bool requiresConfirmation;
  final String summary;
  final DateTime? expiresAt;

  factory AiToolProposalPayload.fromJson(Map<String, dynamic> json) {
    return AiToolProposalPayload(
      requestId: json['request_id'] as String? ?? '',
      toolName: json['tool_name'] as String? ?? '',
      intent: json['intent'] as String? ?? 'unknown',
      arguments: Map<String, dynamic>.from(
        (json['arguments'] as Map?) ?? const {},
      ),
      requiresConfirmation: json['requires_confirmation'] as bool? ?? true,
      summary: json['summary'] as String? ?? '',
      expiresAt: json['expires_at'] == null
          ? null
          : DateTime.parse(json['expires_at'] as String).toUtc(),
    );
  }
}

class AiChatResponse {
  const AiChatResponse({
    required this.reply,
    required this.intent,
    required this.toolProposals,
    required this.requiresConfirmation,
    required this.sessionId,
    this.clarification,
    this.knowledgeRoute,
    this.provider,
  });

  final String reply;
  final String intent;
  final List<AiToolProposalPayload> toolProposals;
  final bool requiresConfirmation;
  final String sessionId;
  final String? clarification;
  final String? knowledgeRoute;
  final String? provider;

  factory AiChatResponse.fromJson(Map<String, dynamic> json) {
    final rawProposals = (json['tool_proposals'] as List?) ?? const [];
    final proposals = rawProposals
        .whereType<Map>()
        .map(
          (e) => AiToolProposalPayload.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
    final meta = json['metadata'] as Map?;
    return AiChatResponse(
      reply: json['reply'] as String? ?? '',
      intent: json['intent'] as String? ?? 'general_conversation',
      toolProposals: proposals,
      requiresConfirmation: json['requires_confirmation'] as bool? ?? false,
      sessionId: json['session_id'] as String? ?? 'mobile-session',
      clarification: json['clarification'] as String?,
      knowledgeRoute: json['knowledge_route'] as String?,
      provider: meta?['provider'] as String?,
    );
  }
}

/// Network boundary for the Nimmy Python AI Brain service.
///
/// Never fabricates tool calls, memories, or server results when offline;
/// callers fall back cleanly to the local intent parser and repository.
class NimmyApiClient {
  NimmyApiClient({required String baseUrl, Dio? dio, bool useStreaming = false})
    : _useStreaming = useStreaming,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 15),
              followRedirects: false,
              headers: const {
                'Content-Type': 'application/json',
                'X-Client-ID': 'nimmy-flutter-mobile',
              },
            ),
          );

  final Dio _dio;
  final bool _useStreaming;
  CancelToken? _chatCancelToken;
  StreamIterator<String>? _chatLines;
  /// Receives cumulative visible answer text, never tool data.
  void Function(String)? onChatText;

  void cancelChat() {
    final token = _chatCancelToken;
    final lines = _chatLines;
    _chatCancelToken = null;
    _chatLines = null;
    token?.cancel('Interaction stopped');
    if (lines != null) unawaited(_closeLines(lines));
  }

  static Future<void> _closeLines(StreamIterator<String> lines) async {
    try {
      await lines.cancel();
    } catch (_) {
      // Cancellation must not replace the result or expose transport details.
    }
  }

  Map<String, String> _authHeaders({String? accessToken, String? deviceId}) {
    final headers = <String, String>{};
    if (accessToken != null && accessToken.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${accessToken.trim()}';
    }
    if (deviceId != null && deviceId.trim().isNotEmpty) {
      headers['X-Nimmy-Device-Id'] = deviceId.trim();
    }
    return headers;
  }

  Future<dynamic> automationRequest(
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
    String? deviceId,
  }) async {
    final options = Options(
      headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
    );
    final url = '/api/v1/automations$path';
    final response = body == null
        ? await _dio.get<dynamic>(url, options: options)
        : await _dio.post<dynamic>(url, data: body, options: options);
    return response.data;
  }

  Future<AiChatResponse> sendChatConversation(
    List<Map<String, dynamic>> messages, {
    String? accessToken,
    String? deviceId,
    String sessionId = 'mobile-session',
    String timezone = 'Asia/Kolkata',
    String source = 'text',
    Map<String, dynamic>? context,
  }) async {
    if (_useStreaming && (accessToken == null || accessToken.trim().isEmpty)) {
      throw const NimmyApiException('Sign in to use cloud AI. Local commands still work.');
    }
    cancelChat();
    final token = CancelToken();
    _chatCancelToken = token;
    final body = jsonEncode({
      'messages': messages,
      'session_id': sessionId,
      'timezone': timezone,
      'source': source,
      if (context != null) 'context': context,
    });
    final headers = _authHeaders(accessToken: accessToken, deviceId: deviceId);
    try {
      if (_useStreaming) {
        return await _sendStream(body, headers, sessionId, token, onChatText);
      }
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/chat',
        data: body,
        cancelToken: token,
        options: Options(headers: headers, followRedirects: false),
      );
      final data = response.data;
      if (response.statusCode == 200 && data != null) {
        return AiChatResponse.fromJson(data);
      }
      throw const NimmyApiException('The AI service returned an invalid response.');
    } on DioException catch (error) {
      throw NimmyApiException(_networkMessage(error));
    } finally {
      if (identical(_chatCancelToken, token)) _chatCancelToken = null;
    }
  }

  static String _networkMessage(DioException error) {
    if (CancelToken.isCancel(error)) return 'Interaction stopped.';
    return switch (error.response?.statusCode) {
      401 => 'Sign in again to use cloud AI. Local commands still work.',
      403 => 'This account is not enabled for the AI service.',
      429 => 'AI service is busy. Try again shortly.',
      _ => 'Cloud AI is unavailable. Local commands still work.',
    };
  }

  static String _streamMessage(String? code) => switch (code) {
    'not_configured' || 'invalid_provider_configuration' =>
      'No supported AI model is configured on the server.',
    'provider_auth_failed' => 'The configured AI provider rejected its credentials.',
    'live_data_unavailable' => 'Live information is not available in this AI mode.',
    'provider_stopped' => 'The AI provider stopped this answer.',
    'busy' => 'AI service is busy. Try again shortly.',
    _ => 'The AI answer could not be completed. Try again.',
  };

  Future<AiChatResponse> _sendStream(
    String body,
    Map<String, String> headers,
    String sessionId,
    CancelToken token,
    void Function(String)? onText,
  ) async {
    final buffer = StringBuffer();
    StreamIterator<String>? lines;
    try {
      final response = await _dio.post<ResponseBody>(
        '/api/v1/chat/stream',
        data: body,
        cancelToken: token,
        options: Options(
          headers: {...headers, 'Accept': 'application/x-ndjson'},
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 100),
          followRedirects: false,
        ),
      );
      if (response.statusCode != 200 || response.data == null || token.isCancelled) {
        throw const FormatException('Invalid stream response');
      }
      lines = StreamIterator<String>(response.data!.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter()));
      _chatLines = lines;
      while (await lines.moveNext()) {
        if (token.isCancelled) break;
        final line = lines.current;
        if (line.trim().isEmpty) continue;
        final event = jsonDecode(line);
        if (event is! Map<String, dynamic>) throw const FormatException('Invalid stream event');
        switch (event['type']) {
          case 'delta':
            final delta = event['text'];
            if (delta is! String || buffer.length + delta.length > 16000) {
              throw const FormatException('Invalid answer delta');
            }
            buffer.write(delta);
            onText?.call(buffer.toString());
            break;
          case 'done':
            if (buffer.toString().trim().isEmpty || event['provider'] is! String) {
              throw const FormatException('Missing answer');
            }
            return AiChatResponse(
              reply: buffer.toString(), intent: 'general_conversation',
              toolProposals: const [], requiresConfirmation: false,
              sessionId: sessionId, provider: event['provider'] as String,
            );
          case 'final':
            if (buffer.isNotEmpty || event['response'] is! Map<String, dynamic>) {
              throw const FormatException('Invalid controlled response');
            }
            return AiChatResponse.fromJson(event['response'] as Map<String, dynamic>);
          case 'error':
            throw NimmyApiException(_streamMessage(event['code'] is String ? event['code'] as String : null),
                partial: buffer.isNotEmpty || event['partial'] == true);
          default:
            throw const FormatException('Unknown stream event');
        }
      }
      throw NimmyApiException(token.isCancelled ? 'Interaction stopped.' : 'The AI stream ended before completion.',
          partial: buffer.isNotEmpty);
    } on DioException catch (error) {
      throw NimmyApiException(_networkMessage(error), partial: buffer.isNotEmpty);
    } on NimmyApiException {
      rethrow;
    } catch (_) {
      // Includes malformed UTF-8 and socket failures after headers arrive.
      throw NimmyApiException('The AI response was incomplete or invalid.', partial: buffer.isNotEmpty);
    } finally {
      if (identical(_chatLines, lines)) _chatLines = null;
      if (lines != null) await _closeLines(lines);
    }
  }

  Future<Map<String, dynamic>> sendChatMessage(
    String prompt, {
    required String accessToken,
    String sessionId = 'mobile-session',
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/chat',
        data: jsonEncode({
          'messages': [
            {'role': 'user', 'content': prompt},
          ],
          'session_id': sessionId,
        }),
        options: Options(headers: _authHeaders(accessToken: accessToken)),
      );
      final data = response.data;
      if (response.statusCode == 200 && data != null) return data;
      throw const NimmyApiException(
        'The AI service returned an invalid response.',
      );
    } on DioException catch (error) {
      throw NimmyApiException(
        'Nimmy\'s AI service is temporarily unavailable.',
        cause: error,
      );
    }
  }

  /// Client-reported local outcome only: never sends arguments or executes a tool.
  Future<bool> recordLocalToolReceipt({
    required String requestId,
    required String toolName,
    String? localRecordId,
    bool wasDuplicate = false,
    String? warning,
    String source = 'text',
    String? accessToken,
    String? deviceId,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/tools/receipts',
        data: jsonEncode({
          'request_id': requestId,
          'tool_name': toolName,
          'source': source,
          'outcome': 'local_success',
          'was_duplicate': wasDuplicate,
          if (localRecordId != null) 'local_record_id': localRecordId,
          if (warning != null) 'warning': warning,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
          receiveTimeout: const Duration(seconds: 3),
        ),
      );
      return response.statusCode == 200 && response.data?['recorded'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncToolCancellation({
    required String requestId,
    required String toolName,
    String source = 'text',
    String? reason,
    String? accessToken,
    String? deviceId,
  }) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/api/v1/tools/cancel',
        data: jsonEncode({
          'request_id': requestId,
          'tool_name': toolName,
          'source': source,
          if (reason != null) 'reason': reason,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
        ),
      );
    } catch (_) {
      // Best-effort server audit
    }
  }

  Future<String?> submitCorrection({
    required String originalData,
    required String correctedData,
    String? context,
    String sessionId = 'mobile-session',
    String? accessToken,
    String? deviceId,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/intelligence/correct',
        data: jsonEncode({
          'original_data': originalData,
          'corrected_data': correctedData,
          'context': context,
          'session_id': sessionId,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
        ),
      );
      return response.data?['response'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> planDay({
    List<Map<String, dynamic>> tasks = const [],
    List<Map<String, dynamic>> reminders = const [],
    List<Map<String, dynamic>> events = const [],
    String? date,
    String? accessToken,
    String? deviceId,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/skills/plan-day',
        data: jsonEncode({
          'tasks': tasks,
          'reminders': reminders,
          'events': events,
          if (date != null) 'date': date,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
        ),
      );
      return response.data ?? {};
    } catch (_) {
      return {'summary': 'Offline mode active. Planning with local data.'};
    }
  }

  Future<Map<String, dynamic>> getDailyBriefing({
    List<Map<String, dynamic>> pendingTasks = const [],
    List<Map<String, dynamic>> upcomingReminders = const [],
    int memoriesCount = 0,
    String? accessToken,
    String? deviceId,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/skills/daily-briefing',
        data: jsonEncode({
          'pending_tasks': pendingTasks,
          'upcoming_reminders': upcomingReminders,
          'memories_count': memoriesCount,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
        ),
      );
      return response.data ?? {};
    } catch (_) {
      return {
        'greeting': 'Welcome back! Nimmy is running in local offline mode.',
        'task_summary': '${pendingTasks.length} pending tasks saved locally.',
        'reminder_alert':
            '${upcomingReminders.length} reminders scheduled on device.',
        'motivational_note': 'Small steps every day lead to big results.',
      };
    }
  }

  Future<Map<String, dynamic>> checkMood(String text) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/skills/mood-check',
        data: jsonEncode({'text': text}),
      );
      return response.data ?? {};
    } catch (_) {
      return {
        'mood': 'neutral',
        'confidence': 0.5,
        'emoji': '😐',
        'suggestion': 'Ready when you are.',
      };
    }
  }
}

class NimmyApiException implements Exception {
  const NimmyApiException(this.message, {this.cause, this.partial = false});

  final String message;
  final Object? cause;
  final bool partial;

  @override
  String toString() => 'NimmyApiException: $message';
}
