import 'package:billy_frontend/screens/auth/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('로그인하지 않아도 개인정보처리방침 링크가 보인다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    expect(find.text('개인정보처리방침'), findsOneWidget);
  });
}
