import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vocabify_app/main.dart';
import 'package:vocabify_app/providers/auth_provider.dart';
import 'package:vocabify_app/screens/auth/reset_password_screen.dart';

class _TestAuthProvider extends AuthProvider {
  _TestAuthProvider({bool initialPasswordRecovery = false})
    : _recovery = initialPasswordRecovery,
      super(coreInitialization: Future<void>.error(StateError('test-init')));

  bool _recovery;
  String? resetRequestedEmail;
  String? updatedPassword;

  @override
  bool get isPasswordRecovery => _recovery;

  @override
  Future<String?> signIn(String email, String password) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return 'Email yoki parol noto\'g\'ri';
  }

  @override
  Future<String?> resetPasswordForEmail(String email) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    resetRequestedEmail = email.trim();
    return null;
  }

  @override
  Future<String?> updatePassword(String newPassword) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    updatedPassword = newPassword;
    _recovery = false;
    notifyListeners();
    return null;
  }
}

void main() {
  testWidgets(
    'AuthGate preserves input fields and displays error on failed sign in',
    (tester) async {
      final authProvider = _TestAuthProvider();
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

  testWidgets('Forgot password sheet pre-fills email and sends recovery link', (
    tester,
  ) async {
    final authProvider = _TestAuthProvider();
    addTearDown(authProvider.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).first,
      'forgot@example.com',
    );
    final forgotBtn = find.text('Parolni unutdingizmi?');
    await tester.ensureVisible(forgotBtn);
    await tester.tap(forgotBtn);
    await tester.pumpAndSettle();

    expect(find.text('Parolni tiklash'), findsOneWidget);
    expect(find.text('forgot@example.com'), findsWidgets);

    await tester.tap(
      find.widgetWithText(ElevatedButton, 'Tiklash havolasini yuborish'),
    );
    await tester.pumpAndSettle();

    expect(authProvider.resetRequestedEmail, equals('forgot@example.com'));
    expect(find.text('Tiklash havolasi yuborildi'), findsOneWidget);
  });

  testWidgets(
    'AuthGate shows ResetPasswordScreen when password recovery is active',
    (tester) async {
      final authProvider = _TestAuthProvider(initialPasswordRecovery: true);
      addTearDown(authProvider.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: const MaterialApp(home: AuthGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ResetPasswordScreen), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'newpassword123');
      await tester.enterText(fields.at(1), 'newpassword123');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Parolni saqlash'));
      await tester.pumpAndSettle();

      expect(authProvider.updatedPassword, equals('newpassword123'));
      expect(authProvider.isPasswordRecovery, isFalse);
    },
  );
}
