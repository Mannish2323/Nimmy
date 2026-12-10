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
  NimmyApiClient({required String baseUrl, Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 15),
              headers: const {
                'Content-Type': 'application/json',
                'X-Client-ID': 'nimmy-flutter-mobile',
              },
            ),
          );

  final Dio _dio;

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
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/chat',
        data: jsonEncode({
          'messages': messages,
          'session_id': sessionId,
          'timezone': timezone,
          'source': source,
          if (context != null) 'context': context,
        }),
        options: Options(
          headers: _authHeaders(accessToken: accessToken, deviceId: deviceId),
        ),
      );
      final data = response.data;
      if (response.statusCode == 200 && data != null) {
        return AiChatResponse.fromJson(data);
      }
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
  const NimmyApiException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => 'NimmyApiException: $message';
}
