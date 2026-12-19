import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/ai/personal_ai_connection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('validates model identifiers and rejects destination overrides', () {
    expect(
      PersonalAiConnection.validModel(PersonalAiProvider.gemini, 'gemini-test'),
      true,
    );
    expect(
      PersonalAiConnection.validModel(PersonalAiProvider.gemini, '../secret'),
      false,
    );
    expect(
      PersonalAiConnection.validModel(
        PersonalAiProvider.vercel,
        'google/model-test',
      ),
      true,
    );
    expect(
      PersonalAiConnection.validModel(
        PersonalAiProvider.vercel,
        'https://other.host',
      ),
      false,
    );
  });

  test('owner profile isolation and removal', () async {
    final a = PersonalAiConnection(ownerId: 'a', ownerActive: () => true);
    final b = PersonalAiConnection(ownerId: 'b', ownerActive: () => true);
    await a.save(
      provider: PersonalAiProvider.openAi,
      model: 'test-model',
      key: 'fake-test-key',
      preferences: 'Hinglish',
      sharePreferences: true,
    );
    expect((await a.readSettings())!.preferences, 'Hinglish');
    expect(await b.readSettings(), isNull);
    await a.remove();
    expect(await a.readSettings(), isNull);
  });

  test('rejects provider change without new credentials', () async {
    final a = PersonalAiConnection(ownerId: 'a', ownerActive: () => true);
    await a.save(
      provider: PersonalAiProvider.gemini,
      model: 'test-model',
      key: 'fake-test-key',
      preferences: '',
      sharePreferences: false,
    );
    await expectLater(
      a.save(
        provider: PersonalAiProvider.openAi,
        model: 'test-model',
        key: '',
        preferences: '',
        sharePreferences: false,
      ),
      throwsA(isA<PersonalAiException>()),
    );
  });

  test(
    'all six adapters use fixed HTTPS, no redirects, no private preferences by default',
    () async {
      for (final p in PersonalAiProvider.values) {
        final dio = Dio();
        var calls = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              calls++;
              expect(options.followRedirects, false);
              expect(options.uri.scheme, 'https');
              expect(options.uri.host, Uri.parse(p.endpoint).host);
              expect(options.data.toString(), contains('my question'));
              expect(
                options.data.toString(),
                isNot(contains('private preference')),
              );
              expect(options.data.toString(), isNot(contains('fake-test-key')));
              final data = switch (p) {
                PersonalAiProvider.gemini => {
                  'candidates': [
                    {
                      'content': {
                        'parts': [
                          {'text': 'answer'},
                        ],
                      },
                    },
                  ],
                },
                PersonalAiProvider.claude => {
                  'content': [
                    {'type': 'text', 'text': 'answer'},
                  ],
                },
                _ => {
                  'choices': [
                    {
                      'message': {'content': 'answer'},
                    },
                  ],
                },
              };
              handler.resolve(
                Response(requestOptions: options, statusCode: 200, data: data),
              );
            },
          ),
        );
        final a = PersonalAiConnection(
          ownerId: p.name,
          ownerActive: () => true,
          dio: dio,
        );
        await a.save(
          provider: p,
          model: p == PersonalAiProvider.vercel ? 'test/model' : 'test-model',
          key: 'fake-test-key',
          preferences: 'private preference',
          sharePreferences: false,
        );
        expect(
          await a.answer('my question', requestCurrent: () => true),
          'answer',
        );
        await expectLater(
          a.answer('my question', requestCurrent: () => false),
          throwsA(isA<PersonalAiException>()),
        );
        expect(calls, 1);
      }
    },
  );

  test(
    'connection test sends only a fixed prompt, never opted-in private preferences',
    () async {
      final dio = Dio();
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            expect(
              options.data.toString(),
              contains('Reply with a short greeting.'),
            );
            expect(
              options.data.toString(),
              isNot(contains('private preference')),
            );
            expect(options.followRedirects, false);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'choices': [
                    {
                      'message': {'content': 'Hello'},
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final a = PersonalAiConnection(
        ownerId: 'test-owner',
        ownerActive: () => true,
        dio: dio,
      );
      expect(await a.testConnection(requestCurrent: () => true), isFalse);
      await a.save(
        provider: PersonalAiProvider.openAi,
        model: 'test-model',
        key: 'fake-test-key',
        preferences: 'private preference',
        sharePreferences: true,
      );
      expect(await a.testConnection(requestCurrent: () => true), isTrue);
      await expectLater(
        a.testConnection(requestCurrent: () => false),
        throwsA(isA<PersonalAiException>()),
      );
      expect(calls, 1);
    },
  );

  test(
    'opted-in preferences and sanitized provider failure; no fallback',
    () async {
      final dio = Dio();
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            expect(options.data.toString(), contains('Hinglish'));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 401,
                data: {'error': 'fake-test-key must not appear'},
              ),
            );
          },
        ),
      );
      final a = PersonalAiConnection(
        ownerId: 'a',
        ownerActive: () => true,
        dio: dio,
      );
      await a.save(
        provider: PersonalAiProvider.openAi,
        model: 'test-model',
        key: 'fake-test-key',
        preferences: 'Hinglish',
        sharePreferences: true,
      );
      await expectLater(
        a.answer('hi', requestCurrent: () => true),
        throwsA(
          isA<PersonalAiException>().having(
            (e) => e.message,
            'message',
            isNot(contains('fake-test-key')),
          ),
        ),
      );
      expect(calls, 1);
    },
  );
}
