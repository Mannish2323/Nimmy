import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/network/api_client.dart';

class _StreamAdapter implements HttpClientAdapter {
  _StreamAdapter(this.body);
  final Stream<Uint8List> body;
  RequestOptions? request;
  bool cancelled = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    cancelFuture?.then((_) => cancelled = true);
    return ResponseBody(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/x-ndjson'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

NimmyApiClient _client(_StreamAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://nimmy.example.invalid'));
  dio.httpClientAdapter = adapter;
  return NimmyApiClient(
    baseUrl: 'https://nimmy.example.invalid',
    dio: dio,
    useStreaming: true,
  );
}

Uint8List _bytes(String value) => Uint8List.fromList(utf8.encode(value));

const _messages = <Map<String, dynamic>>[
  {'role': 'user', 'content': 'Explain gravity'},
];

void main() {
  test('chat-only gateway cannot enable the streaming transport', () {
    expect(
      () => NimmyApiClient(
        baseUrl: 'https://nimmy.example.invalid',
        chatOnly: true,
        useStreaming: true,
      ),
      throwsA(isA<NimmyApiException>()),
    );
    expect(
      () =>
          NimmyApiClient(baseUrl: 'http://localhost:8000', useStreaming: true),
      throwsA(isA<NimmyApiException>()),
    );
  });

  test(
    'split UTF-8 delta events, verified bearer, and terminal metadata',
    () async {
      final bytes = _bytes(
        '{"type":"delta","text":"नमस्ते"}\n'
        '{"type":"delta","text":" Nimmy"}\n'
        '{"type":"done","provider":"gemini","model":"test"}\n',
      );
      final adapter = _StreamAdapter(
        Stream.fromIterable([
          Uint8List.fromList(bytes.sublist(0, 26)),
          Uint8List.fromList(bytes.sublist(26)),
        ]),
      );
      final client = _client(adapter);
      final updates = <String>[];
      client.onChatText = updates.add;
      final result = await client.sendChatConversation(
        _messages,
        accessToken: 'test-only-access-token',
        deviceId: 'private-device-id',
        context: {
          'retrieved_memories': ['PRIVATE-TEST'],
        },
      );
      expect(result.reply, 'नमस्ते Nimmy');
      expect(result.provider, 'gemini');
      expect(result.toolProposals, isEmpty);
      expect(updates, ['नमस्ते', 'नमस्ते Nimmy']);
      expect(adapter.request!.path, '/api/v1/chat/stream');
      expect(
        adapter.request!.headers['Authorization'],
        'Bearer test-only-access-token',
      );
      expect(adapter.request!.followRedirects, isFalse);
      expect(
        adapter.request!.headers.containsKey('X-Nimmy-Device-Id'),
        isFalse,
      );
      final payload = jsonDecode(adapter.request!.data as String) as Map;
      expect(payload.containsKey('context'), isFalse);
    },
  );

  test(
    'final controlled response preserves confirmation and tool proposals',
    () async {
      final adapter = _StreamAdapter(
        Stream.value(
          _bytes(
            '{"type":"final","response":{"reply":"Review first",'
            '"intent":"reminder_creation","session_id":"s",'
            '"requires_confirmation":true,"tool_proposals":[{"request_id":"p",'
            '"tool_name":"create_reminder","intent":"reminder_creation",'
            '"arguments":{"title":"Tea"},"requires_confirmation":true,"summary":"Tea"}]}}\n',
          ),
        ),
      );
      final result = await _client(
        adapter,
      ).sendChatConversation(_messages, accessToken: 'test-only');
      expect(result.requiresConfirmation, isTrue);
      expect(result.toolProposals.single.toolName, 'create_reminder');
    },
  );

  test('partial answer is not silently completed or retried', () async {
    final adapter = _StreamAdapter(
      Stream.value(
        _bytes(
          '{"type":"delta","text":"partial"}\n'
          '{"type":"error","code":"provider_unavailable","partial":true}\n',
        ),
      ),
    );
    await expectLater(
      _client(
        adapter,
      ).sendChatConversation(_messages, accessToken: 'test-only'),
      throwsA(
        isA<NimmyApiException>().having((e) => e.partial, 'partial', true),
      ),
    );
  });

  test('EOF without done is a failed stream', () async {
    final adapter = _StreamAdapter(
      Stream.value(_bytes('{"type":"delta","text":"unfinished"}\n')),
    );
    await expectLater(
      _client(
        adapter,
      ).sendChatConversation(_messages, accessToken: 'test-only'),
      throwsA(
        isA<NimmyApiException>().having((e) => e.partial, 'partial', true),
      ),
    );
  });

  test('missing bearer never sends a stream request', () async {
    final adapter = _StreamAdapter(const Stream<Uint8List>.empty());
    await expectLater(
      _client(adapter).sendChatConversation(_messages),
      throwsA(isA<NimmyApiException>()),
    );
    expect(adapter.request, isNull);
  });

  test('stop closes pending response subscription', () async {
    final stopped = Completer<void>();
    final chunks = StreamController<Uint8List>(
      onCancel: () {
        if (!stopped.isCompleted) stopped.complete();
      },
    );
    final adapter = _StreamAdapter(chunks.stream);
    final client = _client(adapter);
    final first = Completer<void>();
    client.onChatText = (_) {
      if (!first.isCompleted) first.complete();
    };
    final future = client.sendChatConversation(
      _messages,
      accessToken: 'test-only',
    );
    final rejected = expectLater(future, throwsA(isA<NimmyApiException>()));
    chunks.add(_bytes('{"type":"delta","text":"first"}\n'));
    await first.future.timeout(const Duration(seconds: 2));
    client.cancelActiveChatRequests();
    await rejected;
    await stopped.future.timeout(const Duration(seconds: 2));
    await chunks.close();
    expect(adapter.cancelled, isTrue);
  });
}
