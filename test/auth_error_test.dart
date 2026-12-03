import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vocabify_app/main.dart';
import 'package:vocabify_app/providers/auth_provider.dart';

class _FailingAuthProvider extends AuthProvider {
  _FailingAuthProvider()
    : super(coreInitialization: Future<void>.error(StateError('test-init')));

  @override
  Future<String?> signIn(String email, String password) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return 'Email yoki parol noto\'g\'ri';
  }
}

void main() {
  testWidgets(
    'AuthGate preserves input fields and displays error on failed sign in',
    (tester) async {
      final authProvider = _FailingAuthProvider();
      addTearDown(authProvider.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));

      await tester.enterText(fields.at(0), 'user@example.com');
      await tester.enterText(fields.at(1), 'wrongpass123');
      final signInButton = find.widgetWithText(ElevatedButton, 'Kirish');
      await tester.ensureVisible(signInButton);
      await tester.tap(signInButton);
      await tester.pump();

      // AuthGate must stay on AuthScreen while submitting instead of swapping to
      // the full-screen loading scaffold.
      expect(authProvider.isLoading, isFalse);
      expect(find.byType(TextFormField), findsNWidgets(2));

      await tester.pumpAndSettle();

      expect(find.text('user@example.com'), findsOneWidget);
      expect(find.text('wrongpass123'), findsOneWidget);
      expect(find.text('Email yoki parol noto\'g\'ri'), findsWidgets);
    },
  );
}
