import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learnozi_app/screens/login_screen.dart';
import 'package:learnozi_app/utils/app_theme.dart';

void main() {
  testWidgets('LoginScreen renders core showcase entry points', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Create an account'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
}
