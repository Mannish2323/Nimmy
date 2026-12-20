import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/settings/personal_ai_dialog.dart';
import 'package:nimmy/services/ai/personal_ai_connection.dart';

void main() {
  testWidgets('pasting a known prefix sets the destination without making a request', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final ai = PersonalAiConnection(ownerId: 'dialog', ownerActive: () => true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PersonalAiDialog(
      connection: ai, initial: null, sessionCurrent: () => true,
    ))));
    await tester.pumpAndSettle();
    final key = find.byWidgetPredicate((w) => w is TextField && w.obscureText);
    await tester.enterText(key, 'gsk_example');
    await tester.pumpAndSettle();
    expect(find.text('Direct API · api.groq.com'), findsOneWidget);
    expect(await ai.profiles(), isEmpty);
    await tester.enterText(key, 'sk-ambiguous');
    await tester.pumpAndSettle();
    expect(find.text('Direct API · api.groq.com'), findsNothing);
    expect(await ai.profiles(), isEmpty);
  });
}
