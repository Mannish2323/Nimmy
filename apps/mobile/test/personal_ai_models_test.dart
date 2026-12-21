import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/settings/personal_ai_dialog.dart';
import 'package:nimmy/services/ai/personal_ai_connection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PersonalAiConnection ai;
  late List<RequestOptions> calls;
  late List<(int, Object)> responses;
  late bool unlocked;
  void Function()? beforeReply;
  const ok = {
    'candidates': [
      {
        'content': {
          'parts': [
            {'text': 'Haan, bolo!'},
          ],
        },
      },
    ],
    'usageMetadata': {'totalTokenCount': 31},
  };
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    unlocked = true;
    calls = [];
    responses = [];
    beforeReply = null;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          calls.add(o);
          beforeReply?.call();
          final (status, data) = responses.isEmpty
              ? (500, {})
              : responses.removeAt(0);
          h.resolve(
            Response(requestOptions: o, statusCode: status, data: data),
          );
        },
      ),
    );
    ai = PersonalAiConnection(
      ownerId: 'owner',
      ownerActive: () => unlocked,
      dio: dio,
    );
  });
  Future<void> save({String? backup, bool verify = false}) => ai.save(
    provider: PersonalAiProvider.gemini,
    model: 'primary',
    key: 'AIza-fixture',
    backupModel: backup,
    preferences: 'Hinglish',
    sharePreferences: true,
    verify: verify,
  );
  Future<String?> chat() => ai.answer('kaise ho?', requestCurrent: () => true);
  test(
    'list generation models with no prompts, redirects or keys in URLs',
    () async {
      await save();
      responses.addAll([
        (
          200,
          {
            'models': [
              {
                'name': 'models/b',
                'supportedGenerationMethods': ['generateContent'],
              },
              {
                'name': 'models/../bad',
                'supportedGenerationMethods': ['generateContent'],
              },
              {
                'name': 'models/skip',
                'supportedGenerationMethods': ['embedContent'],
              },
            ],
            'nextPageToken': 'next',
          },
        ),
        (
          200,
          {
            'models': [
              {
                'name': 'models/a',
                'supportedGenerationMethods': ['generateContent'],
              },
            ],
          },
        ),
      ]);
      expect(await ai.geminiModels(slot: 1, key: '', current: () => true), [
        'a',
        'b',
      ]);
      expect(calls.length, 2);
      for (final c in calls) {
        expect(c.uri.host, 'generativelanguage.googleapis.com');
        expect(c.uri.path, '/v1beta/models');
        expect(c.uri.toString(), isNot(contains('AIza')));
        expect(c.headers['x-goog-api-key'], 'AIza-fixture');
        expect(c.followRedirects, isFalse);
        expect(c.data, isNull);
      }
      expect(calls.last.queryParameters['pageToken'], 'next');
      expect(ai.usageFor(1), isEmpty);
    },
  );
  test(
    'opted-in retry preserves Google key and meters only reported tokens',
    () async {
      await save(backup: 'second');
      expect((await ai.readSettings())!.backupModel, 'second');
      responses.addAll([(429, {}), (200, ok)]);
      expect(await chat(), 'Haan, bolo!');
      expect(calls.map((c) => c.uri.path), [
        '/v1beta/models/primary:generateContent',
        '/v1beta/models/second:generateContent',
      ]);
      expect(calls.first.data, calls.last.data);
      expect(calls.last.headers['x-goog-api-key'], 'AIza-fixture');
      final rows = ai.usageFor(1);
      expect(rows.first.limits, 1);
      expect(rows.first.metered, 0);
      expect(rows.last.tokens, 31);
      expect(rows.last.backups, 1);
      expect(
        PersonalAiConnection(
          ownerId: 'other',
          ownerActive: () => true,
        ).usageFor(1),
        isEmpty,
      );
      unlocked = false;
      expect(() => ai.usageFor(1), throwsA(isA<PersonalAiException>()));
      unlocked = true;
      await ai.remove();
      expect(ai.usageFor(1), isEmpty);
    },
  );
  test(
    'retry has a hard limit and never runs for a probe or rejected credential',
    () async {
      await save(backup: 'second');
      responses.addAll([(503, {}), (503, {}), (401, {}), (429, {})]);
      await expectLater(chat(), throwsA(isA<PersonalAiException>()));
      expect(calls.length, 2);
      await expectLater(chat(), throwsA(isA<PersonalAiException>()));
      expect(calls.length, 3);
      await expectLater(
        ai.testConnection(requestCurrent: () => true),
        throwsA(isA<PersonalAiException>()),
      );
      expect(calls.length, 4);
      expect(ai.usageFor(1).first.responses, 2);
    },
  );
  test('session closure suppresses retry and usage', () async {
    await save(backup: 'second');
    beforeReply = () => unlocked = false;
    responses.add((503, {}));
    await expectLater(chat(), throwsA(isA<PersonalAiException>()));
    expect(calls.length, 1);
    unlocked = true;
    expect(ai.usageFor(1), isEmpty);
  });
  test('disabled backup, invalid backup and foreign key fail closed', () async {
    await save();
    responses.add((503, {}));
    await expectLater(chat(), throwsA(isA<PersonalAiException>()));
    for (final bad in ['primary', '../bad', '']) {
      await expectLater(save(backup: bad), throwsA(isA<PersonalAiException>()));
    }
    await expectLater(
      ai.geminiModels(slot: 0, key: 'sk-ant-fixture', current: () => true),
      throwsA(isA<PersonalAiException>()),
    );
    expect(calls.length, 1);
  });
  test(
    'compatible and Claude usage fields ignore missing or malformed counts',
    () {
      const row = ModelUsage('model');
      expect(
        row.record(200, {
          'usage': {'total_tokens': 11},
        }, backup: false).tokens,
        11,
      );
      expect(
        row.record(200, {
          'usage': {'input_tokens': 2, 'output_tokens': 5},
        }, backup: false).tokens,
        7,
      );
      expect(
        row.record(200, {
          'usage': {'total_tokens': -1},
        }, backup: false).metered,
        0,
      );
    },
  );
  test(
    'cancel during an unavailable response prevents a second send',
    () async {
      await save(backup: 'second');
      beforeReply = ai.cancel;
      responses.add((503, {}));
      await expectLater(chat(), throwsA(isA<PersonalAiException>()));
      expect(calls.length, 1);
      expect(ai.usageFor(1), isEmpty);
    },
  );

  testWidgets(
    'saved Gemini profile offers opt-in backup and explicit discovery',
    (tester) async {
      await save();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: Scaffold(
            body: PersonalAiDialog(
              connection: ai,
              initial: null,
              sessionCurrent: () => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('List models using this Google key'), findsOneWidget);
      expect(find.text('Backup Gemini model ID'), findsNothing);
      final toggle = find.text('Allow one backup attempt');
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Backup Gemini model ID'), findsOneWidget);
      expect(calls, isEmpty);
    },
  );
}
