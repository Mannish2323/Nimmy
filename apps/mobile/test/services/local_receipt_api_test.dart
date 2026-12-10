import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/network/api_client.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool recorded = true;
  int status = 200;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({
        'recorded': recorded,
        'receipt_id': 'receipt',
        'was_duplicate': false,
      }),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late NimmyApiClient api;
  setUp(() {
    adapter = _Adapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'))
      ..httpClientAdapter = adapter;
    api = NimmyApiClient(baseUrl: 'https://test.invalid', dio: dio);
  });
  test('local result sends a receipt without executable arguments', () async {
    expect(
      await api.recordLocalToolReceipt(
        requestId: 'req',
        toolName: 'create_task',
        localRecordId: 'task',
        warning: 'Local only',
        source: 'voice',
        accessToken: 'test-token',
      ),
      isTrue,
    );
    final request = adapter.requests.single;
    expect(request.path, '/api/v1/tools/receipts');
    expect(request.headers['Authorization'], 'Bearer test-token');
    expect(jsonDecode(request.data as String), {
      'request_id': 'req',
      'tool_name': 'create_task',
      'local_record_id': 'task',
      'warning': 'Local only',
      'source': 'voice',
      'outcome': 'local_success',
      'was_duplicate': false,
    });
    expect(request.path, isNot(contains('/execute')));
  });
  test('receipt rejection is not retried as a tool execution', () async {
    adapter.recorded = false;
    expect(
      await api.recordLocalToolReceipt(
        requestId: 'req',
        toolName: 'create_task',
      ),
      isFalse,
    );
    adapter.status = 409;
    expect(
      await api.recordLocalToolReceipt(
        requestId: 'req',
        toolName: 'create_task',
      ),
      isFalse,
    );
    expect(adapter.requests.length, 2);
    expect(
      adapter.requests.every((r) => r.path == '/api/v1/tools/receipts'),
      isTrue,
    );
  });
}
