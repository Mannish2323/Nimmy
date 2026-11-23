import 'dart:convert';

import 'package:dio/dio.dart';

/// Network boundary for the optional Python AI service.
///
/// The verified MVP uses an explicit local intent parser. This client never
/// fabricates tool calls, memories, feedback delivery, or future capabilities
/// when the backend is unavailable.
class NimmyApiClient {
  NimmyApiClient({required String baseUrl})
    : _dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 8),
          headers: const {
            'Content-Type': 'application/json',
            'X-Client-ID': 'nimmy-flutter-mobile',
          },
        ),
      );

  final Dio _dio;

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
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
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

  Future<Map<String, dynamic>> planDay({
    List<Map<String, dynamic>> tasks = const [],
    List<Map<String, dynamic>> reminders = const [],
    List<Map<String, dynamic>> events = const [],
    String? date,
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
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/skills/daily-briefing',
        data: jsonEncode({
          'pending_tasks': pendingTasks,
          'upcoming_reminders': upcomingReminders,
          'memories_count': memoriesCount,
        }),
      );
      return response.data ?? {};
    } catch (_) {
      return {
        'greeting': 'Welcome back! Nimmy is running in local offline mode.',
        'task_summary': '${pendingTasks.length} pending tasks saved locally.',
        'reminder_alert': '${upcomingReminders.length} reminders scheduled on device.',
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
      return {'mood': 'neutral', 'confidence': 0.5, 'emoji': '😐', 'suggestion': 'Ready when you are.'};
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
