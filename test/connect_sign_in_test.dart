import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/theme/app_theme.dart';
import 'package:spotilark/features/connect/presentation/connect_sign_in.dart';

const _emailKey = ValueKey('connect-sign-in-email');
const _passwordKey = ValueKey('connect-sign-in-password');
const _submitKey = ValueKey('connect-sign-in-submit');
const _toggleKey = ValueKey('connect-sign-in-toggle');
const _skipKey = ValueKey('connect-sign-in-skip');

Future<void> _noopAuth(String email, String password) async {}

void _noopSkip() {}

Future<void> _pumpCard(
  WidgetTester tester, {
  ConnectAuthAction? onSignIn,
  ConnectAuthAction? onSignUp,
  VoidCallback? onSkip,
  bool busy = false,
  String? error,
  String? notice,
  String initialEmail = '',
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ConnectSignInCard(
              onSignIn: onSignIn ?? _noopAuth,
              onSignUp: onSignUp ?? _noopAuth,
              onSkip: onSkip ?? _noopSkip,
              busy: busy,
              error: error,
              notice: notice,
              initialEmail: initialEmail,
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('renders fields, submit and LAN-only skip', (tester) async {
    await _pumpCard(tester);

    expect(find.byKey(_emailKey), findsOneWidget);
    expect(find.byKey(_passwordKey), findsOneWidget);
    expect(find.byKey(_submitKey), findsOneWidget);
    expect(find.byKey(_toggleKey), findsOneWidget);
    expect(find.byKey(_skipKey), findsOneWidget);
    expect(find.text('Use LAN only'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);

    final email = tester.widget<TextField>(find.byKey(_emailKey));
    expect(email.keyboardType, TextInputType.emailAddress);
    expect(email.textInputAction, TextInputAction.next);
    expect(email.autofillHints, contains(AutofillHints.email));

    final password = tester.widget<TextField>(find.byKey(_passwordKey));
    expect(password.obscureText, isTrue);
    expect(password.keyboardType, TextInputType.visiblePassword);
    expect(password.textInputAction, TextInputAction.done);
    expect(password.autofillHints, contains(AutofillHints.password));

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byKey(_passwordKey)).obscureText,
      isFalse,
    );
    expect(find.byTooltip('Hide password'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('invalid email and short password block the callback', (
    tester,
  ) async {
    var signInCalls = 0;
    await _pumpCard(tester, onSignIn: (email, password) async => signInCalls++);

    await tester.enterText(find.byKey(_emailKey), 'not-an-email');
    await tester.enterText(find.byKey(_passwordKey), 'secret1');
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();

    expect(signInCalls, 0);
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Password must be at least 6 characters.'), findsNothing);

    await tester.enterText(find.byKey(_emailKey), 'listener@example.com');
    await tester.enterText(find.byKey(_passwordKey), '123');
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();

    expect(signInCalls, 0);
    expect(find.text('Enter a valid email address.'), findsNothing);
    expect(
      find.text('Password must be at least 6 characters.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('valid credentials call onSignIn with a trimmed email', (
    tester,
  ) async {
    var signInCalls = 0;
    String? submittedEmail;
    String? submittedPassword;
    await _pumpCard(
      tester,
      initialEmail: '  listener@example.com  ',
      onSignIn: (email, password) async {
        signInCalls++;
        submittedEmail = email;
        submittedPassword = password;
      },
    );

    expect(
      tester.widget<TextField>(find.byKey(_emailKey)).controller?.text,
      '  listener@example.com  ',
    );

    await tester.enterText(find.byKey(_passwordKey), 'secret1');
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();

    expect(signInCalls, 1);
    expect(submittedEmail, 'listener@example.com');
    expect(submittedPassword, 'secret1');
    expect(find.text('Enter a valid email address.'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('create-account mode calls onSignUp and clears validation', (
    tester,
  ) async {
    var signInCalls = 0;
    var signUpCalls = 0;
    String? submittedEmail;
    await _pumpCard(
      tester,
      onSignIn: (email, password) async => signInCalls++,
      onSignUp: (email, password) async {
        signUpCalls++;
        submittedEmail = email;
      },
    );

    await tester.enterText(find.byKey(_emailKey), 'bad');
    await tester.enterText(find.byKey(_passwordKey), '123');
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);

    await tester.tap(find.byKey(_toggleKey));
    await tester.pump();

    expect(find.text('Enter a valid email address.'), findsNothing);
    expect(find.text('Password must be at least 6 characters.'), findsNothing);
    expect(
      tester.widget<TextField>(find.byKey(_passwordKey)).autofillHints,
      contains(AutofillHints.newPassword),
    );

    await tester.enterText(find.byKey(_emailKey), 'new@example.com');
    await tester.enterText(find.byKey(_passwordKey), 'longenough');
    await tester.tap(find.byKey(_submitKey));
    await tester.pump();

    expect(signUpCalls, 1);
    expect(signInCalls, 0);
    expect(submittedEmail, 'new@example.com');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('busy disables controls and shows progress in the submit', (
    tester,
  ) async {
    await _pumpCard(tester, busy: true);

    expect(
      tester.widget<FilledButton>(find.byKey(_submitKey)).onPressed,
      isNull,
    );
    expect(tester.widget<TextField>(find.byKey(_emailKey)).enabled, isFalse);
    expect(tester.widget<TextField>(find.byKey(_passwordKey)).enabled, isFalse);
    expect(tester.widget<TextButton>(find.byKey(_toggleKey)).onPressed, isNull);
    expect(tester.widget<TextButton>(find.byKey(_skipKey)).onPressed, isNull);

    expect(
      find.descendant(
        of: find.byKey(_submitKey),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('renders parent-owned error and notice messages', (tester) async {
    const error = 'Wrong email or password.';
    const notice = 'Check your email to confirm your account.';
    await _pumpCard(tester, error: error, notice: notice);

    expect(find.text(error), findsOneWidget);
    expect(find.text(notice), findsOneWidget);

    final colors = Theme.of(tester.element(find.text(error))).colorScheme;
    final errorText = tester.widget<Text>(find.text(error));
    expect(errorText.style?.color, colors.onErrorContainer);
    final noticeText = tester.widget<Text>(find.text(notice));
    expect(noticeText.style?.color, colors.onSecondaryContainer);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('skip fires without submitting credentials', (tester) async {
    var skips = 0;
    var authCalls = 0;
    await _pumpCard(
      tester,
      onSkip: () => skips++,
      onSignIn: (email, password) async => authCalls++,
      onSignUp: (email, password) async => authCalls++,
    );

    await tester.tap(find.byKey(_skipKey));
    await tester.pump();

    expect(skips, 1);
    expect(authCalls, 0);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fits a narrow phone width with messages shown', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpCard(
      tester,
      error:
          'That account could not be signed in. Check the email and password '
          'and try again.',
      notice: 'Check your email to confirm your account before signing in.',
      initialEmail: 'a-very-long-address@example.com',
    );
    await tester.pump();

    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(_toggleKey));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('removing the card disposes controllers and focus nodes', (
    tester,
  ) async {
    await _pumpCard(tester);
    await tester.enterText(find.byKey(_emailKey), 'listener@example.com');
    await tester.enterText(find.byKey(_passwordKey), 'secret1');

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
