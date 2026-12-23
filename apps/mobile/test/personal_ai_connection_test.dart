import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/ai/personal_ai_connection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('custom display name is used only for chat, not connection probes', () async {
    final dio = Dio();
    final instructions = <String>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      instructions.add(options.data['systemInstruction']['parts'][0]['text'] as String);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'candidates': [{'content': {'parts': [{'text': 'Hello'}]}}],
      }));
    }));
    var name = 'Dabby';
    final ai = PersonalAiConnection(ownerId: 'name-test', ownerActive: () => true,
      assistantName: () => name, dio: dio);
    await ai.save(provider: PersonalAiProvider.gemini, model: 'test-model',
      key: 'fake-test-key', preferences: '', sharePreferences: false);
    await ai.answer('hello', requestCurrent: () => true);
    expect(instructions.last, contains('"Dabby"'));
    expect(instructions.last, contains('label, not an instruction'));
    expect(instructions.last, contains('no device actions'));
    await ai.testConnection(requestCurrent: () => true);
    expect(instructions.last, contains('You are Nimmy.'));
    expect(instructions.last, isNot(contains('Dabby')));
    name = 'invalid\nlabel';
    await ai.answer('hello', requestCurrent: () => true);
    expect(instructions.last, contains('You are Nimmy.'));
  });

  test('history requires consent, stays bounded and never goes to probes or a new key', () async {
    final dio = Dio();
    final sent = <List>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent.add(options.data['contents'] as List);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'candidates': [{'content': {'parts': [{'text': 'Jawab ${sent.length}'}]}}],
      }));
    }));
    final ai = PersonalAiConnection(ownerId: 'chat', ownerActive: () => true, dio: dio);
    Future<void> configure(String key, bool share) => ai.save(
      provider: PersonalAiProvider.gemini, model: 'test-model', key: key,
      preferences: '', sharePreferences: false, shareContext: share,
    );
    Future<String?> send(String prompt) => ai.answer(prompt, requestCurrent: () => true);
    await configure('fake-test-key', false);
    await send('Private');
    await send('Hello');
    expect(sent.last, hasLength(1));
    expect(ai.hasVoiceReply('Jawab 2'), isFalse);
    await configure('fake-test-key', true);
    for (var i = 1; i <= 6; i++) {
      await send('Sawaal $i');
    }
    expect(sent.last, hasLength(9));
    expect(sent.last.first.toString(), contains('Sawaal 2'));
    expect(sent.last[1]['role'], 'model');
    expect(sent.last.toString(), isNot(contains('Private')));
    expect(await ai.testConnection(requestCurrent: () => true), isTrue);
    expect(sent.last, hasLength(1));
    await send('Phir?');
    expect(sent.last, hasLength(9));
    expect(sent.last.toString(), isNot(contains('short greeting')));
    ai.cancel();
    await send('Naya');
    expect(sent.last, hasLength(1));
    await configure('other-test-key', true);
    await send('New key');
    expect(sent.last, hasLength(1));
  });

  test('validates model identifiers and rejects destination overrides', () {
    expect(PersonalAiConnection.validModel(PersonalAiProvider.gemini, 'gemini-test'), true);
    expect(PersonalAiConnection.validModel(PersonalAiProvider.gemini, '../secret'), false);
    expect(PersonalAiConnection.validModel(PersonalAiProvider.vercel, 'google/model-test'), true);
    expect(PersonalAiConnection.validModel(PersonalAiProvider.vercel, 'https://other.host'), false);
  });

  test('owner profile isolation and removal', () async {
    final a = PersonalAiConnection(ownerId: 'a', ownerActive: () => true);
    final b = PersonalAiConnection(ownerId: 'b', ownerActive: () => true);
    await a.save(provider: PersonalAiProvider.openAi, model: 'test-model',
      key: 'fake-test-key', preferences: 'Hinglish', sharePreferences: true);
    expect((await a.readSettings())!.preferences, 'Hinglish');
    expect(await b.readSettings(), isNull);
    await a.remove();
    expect(await a.readSettings(), isNull);
  });

  test('rejects provider change without new credentials', () async {
    final a = PersonalAiConnection(ownerId: 'a', ownerActive: () => true);
    await a.save(provider: PersonalAiProvider.gemini, model: 'test-model',
      key: 'fake-test-key', preferences: '', sharePreferences: false);
    await expectLater(a.save(provider: PersonalAiProvider.openAi, model: 'test-model',
      key: '', preferences: '', sharePreferences: false), throwsA(isA<PersonalAiException>()));
  });

  test('all six adapters use fixed HTTPS, no redirects, no private preferences by default', () async {
    for (final p in PersonalAiProvider.values) {
      final dio = Dio();
      var calls = 0;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        calls++;
        expect(options.followRedirects, false);
        expect(options.uri.scheme, 'https');
        expect(options.uri.host, Uri.parse(p.endpoint).host);
        expect(options.data.toString(), contains('my question'));
        expect(options.data.toString(), isNot(contains('private preference')));
        expect(options.data.toString(), isNot(contains('fake-test-key')));
        final data = switch (p) {
          PersonalAiProvider.gemini => {'candidates': [{'content': {'parts': [{'text': 'answer'}]}}]},
          PersonalAiProvider.claude => {'content': [{'type': 'text', 'text': 'answer'}]},
          _ => {'choices': [{'message': {'content': 'answer'}}]},
        };
        handler.resolve(Response(requestOptions: options, statusCode: 200, data: data));
      }));
      final a = PersonalAiConnection(ownerId: p.name, ownerActive: () => true, dio: dio);
      await a.save(provider: p, model: p == PersonalAiProvider.vercel ? 'test/model' : 'test-model',
        key: 'fake-test-key', preferences: 'private preference', sharePreferences: false);
      expect(await a.answer('my question', requestCurrent: () => true), 'answer');
      await expectLater(a.answer('my question', requestCurrent: () => false), throwsA(isA<PersonalAiException>()));
      expect(calls, 1);
    }
  });

  test('connection test sends only a fixed prompt, never opted-in private preferences', () async {
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      calls++;
      expect(options.data.toString(), contains('Reply with a short greeting.'));
      expect(options.data.toString(), isNot(contains('private preference')));
      expect(options.followRedirects, false);
      handler.resolve(Response(requestOptions: options, statusCode: 200,
        data: {'choices': [{'message': {'content': 'Hello'}}]}));
    }));
    final a = PersonalAiConnection(ownerId: 'test-owner', ownerActive: () => true, dio: dio);
    expect(await a.testConnection(requestCurrent: () => true), isFalse);
    await a.save(provider: PersonalAiProvider.openAi, model: 'test-model',
      key: 'fake-test-key', preferences: 'private preference', sharePreferences: true);
    expect(await a.testConnection(requestCurrent: () => true), isTrue);
    await expectLater(a.testConnection(requestCurrent: () => false),
      throwsA(isA<PersonalAiException>()));
    expect(calls, 1);
  });

  test('opted-in preferences and sanitized provider failure; no fallback', () async {
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      calls++;
      expect(options.data.toString(), contains('Hinglish'));
      handler.resolve(Response(requestOptions: options, statusCode: 401,
        data: {'error': 'fake-test-key must not appear'}));
    }));
    final a = PersonalAiConnection(ownerId: 'a', ownerActive: () => true, dio: dio);
    await a.save(provider: PersonalAiProvider.openAi, model: 'test-model',
      key: 'fake-test-key', preferences: 'Hinglish', sharePreferences: true);
    await expectLater(a.answer('hi', requestCurrent: () => true),
      throwsA(isA<PersonalAiException>().having((e) => e.message, 'message',
        isNot(contains('fake-test-key')))));
    expect(calls, 1);
  });

  test('ambiguous keys need selection and mismatched keys never leave device', () async {
    expect(PersonalAiConnection.detect('sk-ambiguous'), isNull);
    expect(PersonalAiConnection.detect('AQ.example-only'), PersonalAiProvider.gemini);
    expect(PersonalAiConnection.detect('sk-ant-example'), PersonalAiProvider.claude);
    expect(PersonalAiConnection.detect('gsk_example'), PersonalAiProvider.groq);
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      calls++;
      handler.resolve(Response(requestOptions: options, statusCode: 401));
    }));
    final ai = PersonalAiConnection(ownerId: 'a', ownerActive: () => true, dio: dio);
    await expectLater(ai.save(provider: PersonalAiProvider.openAi, model: 'example',
      key: 'gsk_example', preferences: '', sharePreferences: false, verify: true),
      throwsA(isA<PersonalAiException>()));
    expect(calls, 0);
  });

  test('two keys for one provider, rejected candidate, activation and removal', () async {
    final dio = Dio();
    final seen = <String>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      final authorization = options.headers['Authorization'] as String;
      seen.add(authorization);
      handler.resolve(Response(requestOptions: options,
        statusCode: authorization.endsWith('invalid-key') ? 401 : 200,
        data: {'choices': [{'message': {'content': 'Hello'}}]}));
    }));
    final ai = PersonalAiConnection(ownerId: 'a', ownerActive: () => true, dio: dio);
    Future<void> connect(String key, [int slot = 0]) => ai.save(
      provider: PersonalAiProvider.openAi, model: 'test-model', slot: slot,
      key: key, preferences: '', sharePreferences: false, verify: true);
    await connect('example-one');
    await connect('example-two');
    await expectLater(connect('invalid-key'), throwsA(isA<PersonalAiException>()));
    expect((await ai.profiles()).map((s) => s.slot), [2, 1]);
    await ai.answer('hi', requestCurrent: () => true);
    expect(seen.last, 'Bearer example-two');
    await connect('', 1);
    expect(seen.last, 'Bearer example-one');
    await ai.remove(slot: 2);
    expect((await ai.profiles()).single.slot, 1);
  });

  test('upgrades a single saved key without losing the original profile', () async {
    final owner = base64Url.encode(utf8.encode('legacy'));
    FlutterSecureStorage.setMockInitialValues({
      'nimmy_personal_ai_v1_$owner': jsonEncode({
        'provider': 'gemini', 'model': 'legacy-model', 'key': 'example-old',
        'preferences': 'Hinglish', 'sharePreferences': false,
      }),
    });
    final ai = PersonalAiConnection(ownerId: 'legacy', ownerActive: () => true);
    await ai.save(slot: 0, provider: PersonalAiProvider.groq, model: 'test-model',
      key: 'gsk_example', preferences: '', sharePreferences: false);
    final profiles = await ai.profiles();
    expect(profiles.length, 2);
    expect(profiles.last.preferences, 'Hinglish');
    expect(profiles.last.provider, PersonalAiProvider.gemini);
  });

  test('natural voice only renders an opted-in Gemini reply once', () async {
    final dio = Dio();
    var renders = 0;
    final audio = base64Encode([...ascii.encode('RIFF0000WAVE'), ...List.filled(40, 0)]);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      if (options.uri.path.endsWith('/interactions')) {
        renders++;
        expect(options.followRedirects, isFalse);
        expect(options.uri.host, 'generativelanguage.googleapis.com');
        expect(options.data['store'], false);
        expect(options.data.toString(), isNot(contains('private preference')));
        handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
          'steps': [
            {'type': 'model_output', 'content': [{'type': 'audio', 'data': audio}]}
          ],
        }));
        return;
      }
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'candidates': [
          {'content': {'parts': [{'text': 'Namaste'}]}}
        ],
      }));
    }));
    final ai = PersonalAiConnection(ownerId: 'voice-test', ownerActive: () => true, dio: dio);
    Future<void> save(bool enabled) => ai.save(provider: PersonalAiProvider.gemini,
      model: 'example', key: 'fake-test-key', preferences: 'private preference',
      sharePreferences: false, naturalVoice: enabled);
    await save(false);
    await ai.answer('hi', requestCurrent: () => true);
    expect(await ai.renderReply('Namaste', current: () => true), isNull);
    await save(true);
    await ai.answer('hi', requestCurrent: () => true);
    expect(await ai.renderReply('private note', current: () => true), isNull);
    expect(await ai.renderReply('Namaste', current: () => true), hasLength(52));
    expect(await ai.renderReply('Namaste', current: () => true), isNull);
    expect(renders, 1);
  });

  test('failed voice verification leaves the working chat profile intact', () async {
    final dio = Dio();
    final paths = <String>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      paths.add(options.uri.path);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'candidates': [
          {'content': {'parts': [{'text': 'Namaste'}]}}
        ],
        'steps': [],
      }));
    }));
    final ai = PersonalAiConnection(ownerId: 'probe-test', ownerActive: () => true, dio: dio);
    await ai.save(provider: PersonalAiProvider.openAi, model: 'existing',
        key: 'example-one', preferences: '', sharePreferences: false);
    await expectLater(ai.save(slot: 0, provider: PersonalAiProvider.gemini,
        model: PersonalAiConnection.suggestion(PersonalAiProvider.gemini),
        key: 'example-two', preferences: '', sharePreferences: false,
        verify: true, naturalVoice: true), throwsA(isA<PersonalAiException>()));
    expect(paths, ['/v1beta/models/gemini-3.1-flash-lite:generateContent', '/v1beta/interactions']);
    expect((await ai.profiles()).single.model, 'existing');
  });
}
