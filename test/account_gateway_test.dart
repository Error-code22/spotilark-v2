import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

import 'package:spotilark/core/auth/account_gateway.dart';
import 'package:spotilark/core/auth/account_providers.dart';

void main() {
  const alice = AccountUser(id: 'user-1', email: 'alice@example.com');

  group('AccountGateway value helpers', () {
    test('email is trimmed and lowercased', () {
      expect(
        AccountGateway.normalizeEmail('  Alice@Example.COM '),
        'alice@example.com',
      );
    });

    test('email validation rejects empty and malformed input', () {
      expect(AccountGateway.emailError('   '), 'Enter your email address.');
      expect(AccountGateway.emailError('not-an-email'), isNotNull);
      expect(AccountGateway.emailError('alice@example'), isNotNull);
      expect(AccountGateway.emailError(' alice@example.com '), isNull);
    });

    test('AccountException toString includes the friendly message', () {
      expect(
        const AccountException('Sign in to use remote control.').toString(),
        contains('Sign in to use remote control.'),
      );
    });
  });

  group('AccountController', () {
    test('restore publishes the stored account', () async {
      final harness = _Harness(restoreUser: alice);
      addTearDown(harness.dispose);

      await harness.controller.restore();

      expect(harness.state.user, alice);
      expect(harness.state.isSignedIn, isTrue);
      expect(harness.state.busy, isFalse);
      expect(harness.state.error, isNull);
      expect(harness.gateway.restoreCalls, 1);
    });

    test('restore exposes a busy state until the gateway finishes', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      final gate = Completer<AccountUser?>();
      harness.gateway.restoreGate = gate;

      final pending = harness.controller.restore();
      expect(harness.state.busy, isTrue);
      expect(harness.state.user, isNull);

      gate.complete(alice);
      await pending;

      expect(harness.state.busy, isFalse);
      expect(harness.state.user, alice);
    });

    test('sign-in success publishes the user and clears busy', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.gateway.signInResult = alice;

      await harness.controller.signIn('  Alice@Example.COM ', 'secret');

      expect(harness.gateway.signInCalls, 1);
      expect(harness.gateway.lastEmail, '  Alice@Example.COM ');
      expect(harness.gateway.lastPassword, 'secret');
      expect(harness.state.user, alice);
      expect(harness.state.isSignedIn, isTrue);
      expect(harness.state.busy, isFalse);
      expect(harness.state.error, isNull);
    });

    test('sign-in exposes a busy state while the gateway is working', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      final gate = Completer<AccountUser>();
      harness.gateway.signInGate = gate;

      final pending = harness.controller.signIn('alice@example.com', 'secret');
      expect(harness.state.busy, isTrue);

      gate.complete(alice);
      await pending;

      expect(harness.state.busy, isFalse);
      expect(harness.state.user, alice);
    });

    test('sign-in failure keeps the user signed out with a message', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.gateway.signInError = const AccountException(
        'Email or password is incorrect.',
      );

      await harness.controller.signIn('alice@example.com', 'wrong');

      expect(harness.state.user, isNull);
      expect(harness.state.isSignedIn, isFalse);
      expect(harness.state.busy, isFalse);
      expect(harness.state.error, 'Email or password is incorrect.');
    });

    test('sign-up confirmation is a notice, not a session', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.gateway.signUpResult = null;

      await harness.controller.signUp('new@example.com', 'secret');

      expect(harness.state.user, isNull);
      expect(harness.state.isSignedIn, isFalse);
      expect(harness.state.busy, isFalse);
      expect(harness.state.error, contains('Check your email'));
    });

    test('sign-up success publishes the new user', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.gateway.signUpResult = alice;

      await harness.controller.signUp(' Alice@Example.COM ', 'secret');

      expect(harness.state.user, alice);
      expect(harness.state.busy, isFalse);
      expect(harness.state.error, isNull);
    });

    test('sign-out clears the user and calls the gateway', () async {
      final harness = _Harness(restoreUser: alice);
      addTearDown(harness.dispose);
      await harness.controller.restore();
      expect(harness.state.isSignedIn, isTrue);

      await harness.controller.signOut();

      expect(harness.gateway.signOutCalls, 1);
      expect(harness.state.user, isNull);
      expect(harness.state.isSignedIn, isFalse);
      expect(harness.state.busy, isFalse);
    });

    test('sign-out exposes a busy state until the gateway finishes', () async {
      final harness = _Harness(restoreUser: alice);
      addTearDown(harness.dispose);
      await harness.controller.restore();
      final gate = Completer<void>();
      harness.gateway.signOutGate = gate;

      final pending = harness.controller.signOut();
      expect(harness.state.busy, isTrue);

      gate.complete();
      await pending;

      expect(harness.state.busy, isFalse);
      expect(harness.state.user, isNull);
    });

    test(
      'auth change events outside the controller update the state',
      () async {
        final harness = _Harness(restoreUser: alice);
        addTearDown(harness.dispose);
        await harness.controller.restore();
        expect(harness.state.user, alice);

        harness.gateway.emit(null);

        expect(harness.state.user, isNull);
        expect(harness.state.isSignedIn, isFalse);
      },
    );

    test('clearError removes the current message', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.gateway.signInError = const AccountException('Try again.');
      await harness.controller.signIn('alice@example.com', 'wrong');
      expect(harness.state.error, 'Try again.');

      harness.controller.clearError();

      expect(harness.state.error, isNull);
    });

    test(
      'missing Supabase config reports an unavailable account layer',
      () async {
        // No override: dotenv is not loaded under flutter test, so the provider
        // must return null instead of constructing a client.
        final container = ProviderContainer();
        addTearDown(container.dispose);
        expect(container.read(accountGatewayProvider), isNull);
        final controller = container.read(accountControllerProvider.notifier);

        await controller.restore();

        final state = container.read(accountControllerProvider);
        expect(state.error, contains('not configured'));
        expect(state.isSignedIn, isFalse);
        expect(state.busy, isFalse);
      },
    );
  });
}

class _Harness {
  _Harness({AccountUser? restoreUser}) {
    gateway = _FakeAccountGateway()..restoreResult = restoreUser;
    container = ProviderContainer(
      overrides: [accountGatewayProvider.overrideWithValue(gateway)],
    );
    controller = container.read(accountControllerProvider.notifier);
  }

  late final _FakeAccountGateway gateway;
  late final ProviderContainer container;
  late final AccountController controller;

  AccountState get state => container.read(accountControllerProvider);

  void dispose() {
    container.dispose();
    gateway.dispose();
  }
}

class _FakeAccountGateway implements AccountGateway {
  final StreamController<AccountUser?> _changes =
      StreamController<AccountUser?>.broadcast(sync: true);

  AccountUser? _currentUser;

  AccountUser? restoreResult;
  AccountUser? signInResult;
  AccountUser? signUpResult;

  Object? restoreError;
  Object? signInError;
  Object? signUpError;
  Object? signOutError;

  Completer<AccountUser?>? restoreGate;
  Completer<AccountUser>? signInGate;
  Completer<AccountUser?>? signUpGate;
  Completer<void>? signOutGate;

  int restoreCalls = 0;
  int signInCalls = 0;
  int signOutCalls = 0;
  String? lastEmail;
  String? lastPassword;
  bool disposed = false;

  void emit(AccountUser? user) => _setUser(user);

  @override
  bool get isConfigured => true;

  @override
  AccountUser? get currentUser => _currentUser;

  @override
  Stream<AccountUser?> get changes => _changes.stream;

  @override
  Future<AccountUser?> restore() async {
    restoreCalls++;
    final gate = restoreGate;
    if (gate != null) return gate.future;
    if (restoreError != null) throw restoreError!;
    _setUser(restoreResult);
    return restoreResult;
  }

  @override
  Future<AccountUser> signIn({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    lastEmail = email;
    lastPassword = password;
    final gate = signInGate;
    if (gate != null) return gate.future;
    if (signInError != null) throw signInError!;
    final user = signInResult;
    if (user == null) throw StateError('Fake signInResult was not set.');
    _setUser(user);
    return user;
  }

  @override
  Future<AccountUser?> signUp({
    required String email,
    required String password,
  }) async {
    lastEmail = email;
    lastPassword = password;
    final gate = signUpGate;
    if (gate != null) return gate.future;
    if (signUpError != null) throw signUpError!;
    final user = signUpResult;
    if (user != null) _setUser(user);
    return user;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    final gate = signOutGate;
    if (gate != null) {
      await gate.future;
      _setUser(null);
      return;
    }
    if (signOutError != null) throw signOutError!;
    _setUser(null);
  }

  @override
  Future<SupabaseClient> client() async {
    throw const AccountException('Sign in to use remote control.');
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    unawaited(_changes.close());
  }

  void _setUser(AccountUser? user) {
    if (_currentUser == user) return;
    _currentUser = user;
    if (!_changes.isClosed) _changes.add(user);
  }
}
