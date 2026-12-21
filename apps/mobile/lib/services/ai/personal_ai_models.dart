part of 'personal_ai_connection.dart';

void _validateBackup(
  PersonalAiProvider provider,
  String primary,
  String? backup,
) {
  if (backup == null) return;
  if (provider != PersonalAiProvider.gemini ||
      backup == primary ||
      !PersonalAiConnection.validModel(provider, backup)) {
    throw const PersonalAiException('Choose a different Gemini backup model.');
  }
}

/// In-memory text responses only. No messages, keys, error bodies or estimates.
class ModelUsage {
  const ModelUsage(
    this.model, {
    this.responses = 0,
    this.tokens = 0,
    this.metered = 0,
    this.limits = 0,
    this.backups = 0,
  });
  final String model;
  final int responses, tokens, metered, limits, backups;

  ModelUsage record(int? status, dynamic data, {required bool backup}) {
    final map = data is Map ? data : const {};
    final usage = map['usageMetadata'] ?? map['usage'];
    int? count;
    if (usage is Map) {
      final total = usage['totalTokenCount'] ?? usage['total_tokens'];
      final input = usage['input_tokens'];
      final output = usage['output_tokens'];
      if (total is int && total >= 0) {
        count = total;
      } else if (input is int && output is int && input >= 0 && output >= 0) {
        count = input + output;
      }
    }
    return ModelUsage(
      model,
      responses: responses + 1,
      tokens: tokens + (count ?? 0),
      metered: metered + (count == null ? 0 : 1),
      limits: limits + (status == 402 || status == 429 ? 1 : 0),
      backups: backups + (backup ? 1 : 0),
    );
  }
}

extension GeminiModelDiscovery on PersonalAiConnection {
  /// Explicit metadata lookup only. No prompts or response preferences.
  Future<List<String>> geminiModels({
    required int slot,
    required String key,
    required bool Function() current,
  }) async {
    _guard();
    final revision = _revision;
    key = key.trim();
    if (key.isEmpty && slot != 0) {
      for (final row in await _all()) {
        if (row.settings.slot == slot &&
            row.settings.provider == PersonalAiProvider.gemini) {
          key = row.key;
        }
      }
    }
    final detected = PersonalAiConnection.detect(key);
    if (!PersonalAiConnection._validKey(key) ||
        (detected != null && detected != PersonalAiProvider.gemini)) {
      throw const PersonalAiException('Enter a Gemini key first.');
    }
    if (_active != null || _writing) {
      throw const PersonalAiException('Finish the current AI request first.');
    }
    final token = CancelToken();
    _active = token;
    void check() {
      _guard();
      if (!current() || token.isCancelled || revision != _revision) {
        throw const PersonalAiException('Interaction stopped.');
      }
    }

    try {
      final names = <String>{};
      final seen = <String>{};
      String? next;
      do {
        check();
        final response = await _dio.get<dynamic>(
          '${PersonalAiProvider.gemini.endpoint}/v1beta/models',
          queryParameters: {'pageSize': 100, 'pageToken': ?next},
          cancelToken: token,
          options: Options(
            headers: {'x-goog-api-key': key},
            followRedirects: false,
            maxRedirects: 0,
            receiveTimeout: const Duration(seconds: 15),
            validateStatus: (_) => true,
          ),
        );
        check();
        if (response.statusCode != 200) {
          throw const PersonalAiException(
            'Could not list Gemini models. Check key access or enter a model ID.',
          );
        }
        final data = response.data as Map;
        for (final row
            in (data['models'] as List? ?? const []).whereType<Map>()) {
          final name = row['name'];
          final methods = row['supportedGenerationMethods'];
          if (name is! String ||
              !name.startsWith('models/') ||
              methods is! List ||
              !methods.contains('generateContent')) {
            continue;
          }
          final id = name.substring(7);
          if (PersonalAiConnection.validModel(PersonalAiProvider.gemini, id)) {
            names.add(id);
          }
        }
        next = data['nextPageToken'] as String?;
        if (next == null || next.isEmpty) break;
        if (!seen.add(next) || seen.length >= 10) {
          throw const PersonalAiException(
            'Model list incomplete. Enter a model ID instead.',
          );
        }
      } while (true);
      if (names.isEmpty) {
        throw const PersonalAiException(
          'No generation models listed. Enter a model ID manually.',
        );
      }
      return names.toList()..sort();
    } on PersonalAiException {
      rethrow;
    } catch (_) {
      throw const PersonalAiException('Model lookup failed or was cancelled.');
    } finally {
      if (identical(_active, token)) _active = null;
    }
  }
}
