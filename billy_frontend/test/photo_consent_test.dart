import 'package:billy_frontend/utils/photo_consent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<bool> answers;

  Future<void> ask(WidgetTester tester) async {
    await tester.tap(find.text('올리기'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    answers = [];
  });

  Widget app() => MaterialApp(
        home: Builder(
          builder: (context) => TextButton(onPressed: () async => answers.add(await ensurePhotoConsent(context)), child: const Text('올리기')),
        ),
      );

  testWidgets('동의하면 다음부터 묻지 않는다', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    expect(find.textContaining('AI로 보내'), findsOneWidget);
    expect(find.text('개인정보처리방침'), findsOneWidget);
    await tester.tap(find.text('동의하고 계속'));
    await tester.pumpAndSettle();
    await ask(tester);
    expect(find.text('동의하고 계속'), findsNothing);
    expect(answers, [true, true]);
  });

  testWidgets('동의하지 않으면 막고, 다음에 다시 묻는다', (tester) async {
    await tester.pumpWidget(app());
    await ask(tester);
    await tester.tap(find.text('동의 안 함'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    await ask(tester);
    expect(find.text('동의하고 계속'), findsOneWidget);
  });
}
