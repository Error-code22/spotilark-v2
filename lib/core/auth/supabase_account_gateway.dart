/// Pure-Dart Supabase implementation of [AccountGateway].
///
/// A single [SupabaseClient] owns the GoTrue session. Refresh tokens are
/// persisted in the app settings table so a restart can restore the account;
/// access tokens never leave memory. Nothing here logs tokens or passwords.
library;

import 'dart:async';

import 'package:supabase/supabase.dart';

import '../db/app_settings_store.dart';
import 'account_gateway.dart';

/// Keys used in the app_settings table.
const String _refreshTokenKey = 'auth.refresh';
const String _userIdKey = 'auth.user.id';
const String _emailKey = 'auth.user.email';

const String _couldNotReach =
    'Could not reach Spotilark. Check your connection and try again.';
const String _notConfigured = 'Remote Connect is not configured in this build.';

/// [AccountGateway] backed by the Supabase Auth API.
class SupabaseAccountGateway implements AccountGateway {
  SupabaseAccountGateway({
    required String supabaseUrl,
    required String anonKey,
    required AppSettingsStore store,
    SupabaseClient? client,
  }) : _supabaseUrl = supabaseUrl.trim(),
       _anonKey = anonKey.trim() {
    _store = store;
    _client =
        client ??
        SupabaseClient(
          _supabaseUrl,
          _anonKey,
          // GoTrue defaults to the PKCE flow, and its email signUp asserts
          // that a code-verifier store exists. This app never completes the
          // PKCE exchange (confirmation happens in the browser), so a small
          // in-memory store is enough and avoids native secure storage.
          authOptions: AuthClientOptions(
            autoRefreshToken: true,
            pkceAsyncStorage: _MemoryPkceStorage(),
          ),
        );
    _authSubscription = _client.auth.onAuthStateChange.listen(
      _onAuthStateChanged,
      onError: _onAuthError,
    );
  }

  final String _supabaseUrl;
  final String _anonKey;
  late final AppSettingsStore _store;

  late final SupabaseClient _client;
  StreamSubscription<AuthState>? _authSubscription;

  final StreamController<AccountUser?> _changes =
      StreamController<AccountUser?>.broadcast();

  AccountUser? _currentUser;
  Future<AccountUser?>? _restoreFuture;
  bool _disposed = false;

  @override
  bool get isConfigured =>
      _supabaseUrl.isNotEmpty &&
      _anonKey.isNotEmpty &&
      _supabaseUrl.startsWith('http');

  @override
  AccountUser? get currentUser => _currentUser;

  @override
  Stream<AccountUser?> get changes => _changes.stream;

  @override
  Future<AccountUser?> restore() {
    if (_disposed) return Future<AccountUser?>.value(_currentUser);

    final current = _currentUser;
    if (current != null) return Future<AccountUser?>.value(current);

    final inFlight = _restoreFuture;
    if (inFlight != null) return inFlight;

    late final Future<AccountUser?> future;
    future = _restoreUncached();
    _restoreFuture = future;
    return future.whenComplete(() {
      if (identical(_restoreFuture, future)) _restoreFuture = null;
    });
  }

  Future<AccountUser?> _restoreUncached() async {
    final refreshToken = await _store.get(_refreshTokenKey);
    if (refreshToken == null || refreshToken.isEmpty) return null;

    try {
      final response = await _client.auth.setSession(refreshToken);
      final session = response.session;
      final user = session?.user;
      if (session == null || user == null) {
        await _clearStoredSession();
        _setCurrentUser(null);
        return null;
      }

      final accountUser = _toAccountUser(user);
      await _persistSession(session, accountUser);
      _setCurrentUser(accountUser);
      return accountUser;
    } on AuthException catch (error) {
      if (_isRejectedSession(error)) {
        // The token is dead (expired, revoked, malformed). Drop it so the
        // next launch does not repeat the same failing request.
        await _clearStoredSession();
        _setCurrentUser(null);
        return null;
      }

      // Network or server trouble: keep the refresh token so a later retry
      // can restore the account once connectivity returns.
      throw const AccountException(_couldNotReach);
    } catch (_) {
      throw const AccountException(_couldNotReach);
    }
  }

  @override
  Future<AccountUser> signIn({
    required String email,
    required String password,
  }) async {
    _ensureConfigured();
    final normalizedEmail = _validateCredentials(email, password);

    try {
      final response = await _client.auth.signInWithPassword(
        email: normalizedEmail,
        password: password,
      );
      final session = response.session;
      final user = session?.user ?? response.user;
      if (session == null || user == null) {
        throw const AccountException(
          'Could not sign in. Check your email and password and try again.',
        );
      }

      final accountUser = _toAccountUser(user);
      await _persistSession(session, accountUser);
      _setCurrentUser(accountUser);
      return accountUser;
    } on AccountException {
      rethrow;
    } on AuthException catch (error) {
      throw AccountException(_signInMessage(error));
    } catch (_) {
      throw const AccountException(_couldNotReach);
    }
  }

  @override
  Future<AccountUser?> signUp({
    required String email,
    required String password,
  }) async {
    _ensureConfigured();
    final normalizedEmail = _validateCredentials(email, password);

    try {
      final response = await _client.auth.signUp(
        email: normalizedEmail,
        password: password,
      );

      final session = response.session;
      if (session == null) {
        // Email confirmation is required. Supabase intentionally returns an
        // ambiguous user (or none) until the address is confirmed, so the UI
        // must show the generic "check your email" state.
        return null;
      }

      final accountUser = _toAccountUser(session.user);
      await _persistSession(session, accountUser);
      _setCurrentUser(accountUser);
      return accountUser;
    } on AccountException {
      rethrow;
    } on AuthException catch (error) {
      throw AccountException(_signUpMessage(error));
    } catch (_) {
      throw const AccountException(_couldNotReach);
    }
  }

  @override
  Future<void> signOut() async {
    if (_disposed) return;

    try {
      await _client.auth.signOut();
    } catch (_) {
      // Best effort: clearing local credentials is what actually signs this
      // device out when the network is unavailable.
    }

    await _clearStoredSession();
    _restoreFuture = null;
    _setCurrentUser(null);
  }

  @override
  Future<SupabaseClient> client() async {
    if (_currentUser == null) {
      await restore();
    }
    if (_currentUser == null) {
      throw const AccountException('Sign in to use remote control.');
    }
    return _client;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_authSubscription?.cancel());
    _authSubscription = null;
    unawaited(_changes.close());
    unawaited(_client.dispose());
  }

  void _onAuthStateChanged(AuthState state) {
    if (_disposed) return;

    if (state.event == AuthChangeEvent.signedOut) {
      unawaited(_clearStoredSession());
      _setCurrentUser(null);
      return;
    }

    final session = state.session;
    final user = session?.user;
    if (session == null || user == null) return;

    final accountUser = _toAccountUser(user);
    // Token refreshes rotate the refresh token; persist every session event
    // so a restart uses the newest one.
    unawaited(_persistSession(session, accountUser));
    _setCurrentUser(accountUser);
  }

  void _onAuthError(Object error, StackTrace stackTrace) {
    // GoTrue emits refresh failures here. The signedOut event (when the token
    // is dead) is handled above; retryable errors keep the stored token so a
    // later restore can try again. Never log the error body: it can contain a
    // token in a URL or response.
  }

  String _validateCredentials(String email, String password) {
    final normalizedEmail = AccountGateway.normalizeEmail(email);
    final emailError = AccountGateway.emailError(normalizedEmail);
    if (emailError != null) throw AccountException(emailError);
    if (password.isEmpty) throw const AccountException('Enter your password.');
    return normalizedEmail;
  }

  void _ensureConfigured() {
    if (!isConfigured) throw const AccountException(_notConfigured);
  }

  Future<void> _persistSession(Session session, AccountUser user) async {
    final refreshToken = session.refreshToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _store.set(_refreshTokenKey, refreshToken);
    }
    await _store.set(_userIdKey, user.id);
    if (user.email.isEmpty) {
      await _store.delete(_emailKey);
    } else {
      await _store.set(_emailKey, user.email);
    }
  }

  Future<void> _clearStoredSession() async {
    await _store.delete(_refreshTokenKey);
    await _store.delete(_userIdKey);
    await _store.delete(_emailKey);
  }

  void _setCurrentUser(AccountUser? user) {
    if (_disposed) return;
    if (_currentUser == user) return;
    _currentUser = user;
    if (!_changes.isClosed) _changes.add(user);
  }

  AccountUser _toAccountUser(User user) {
    return AccountUser(
      id: user.id,
      email: AccountGateway.normalizeEmail(user.email ?? ''),
    );
  }

  bool _isRejectedSession(AuthException error) {
    if (error is AuthRetryableFetchException) return false;
    return const <String>{'400', '401', '403'}.contains(error.statusCode);
  }

  String _signInMessage(AuthException error) {
    final code = error.code;
    final message = error.message.toLowerCase();

    if (_isRateLimited(error)) {
      return 'Too many attempts. Wait a minute and try again.';
    }
    if (code == 'invalid_credentials' ||
        message.contains('invalid login credentials')) {
      return 'Email or password is incorrect.';
    }
    if (code == 'email_not_confirmed' ||
        message.contains('email not confirmed')) {
      return 'Confirm your email first. Check your inbox for the link.';
    }
    if (code == 'user_banned') {
      return 'This account has been blocked.';
    }
    if (code == 'email_provider_disabled') {
      return 'Email sign-in is not enabled right now.';
    }
    if (_isNetworkFailure(error)) return _couldNotReach;

    return 'Could not sign in. Try again.';
  }

  String _signUpMessage(AuthException error) {
    final code = error.code;
    final message = error.message.toLowerCase();

    if (_isRateLimited(error)) {
      return 'Too many attempts. Wait a minute and try again.';
    }
    if (code == 'weak_password' || error is AuthWeakPasswordException) {
      return 'Choose a stronger password (at least 6 characters).';
    }
    if (code == 'user_already_exists' ||
        code == 'email_exists' ||
        message.contains('already registered') ||
        message.contains('already been registered')) {
      return 'An account with that email already exists. Sign in instead.';
    }
    if (code == 'signup_disabled') {
      return 'New accounts are disabled right now.';
    }
    if (code == 'email_provider_disabled') {
      return 'Email accounts are not enabled right now.';
    }
    if (_isNetworkFailure(error)) return _couldNotReach;

    return 'Could not create your account. Try again.';
  }

  bool _isRateLimited(AuthException error) {
    return error.statusCode == '429' ||
        error.code == 'over_request_rate_limit' ||
        error.code == 'over_email_send_rate_limit' ||
        error.code == 'over_sms_send_rate_limit';
  }

  bool _isNetworkFailure(AuthException error) {
    if (error is AuthRetryableFetchException) return true;
    const serverErrors = <String>{'500', '502', '503', '504'};
    return serverErrors.contains(error.statusCode);
  }
}

/// In-memory PKCE verifier storage required by GoTrue's default flow.
///
/// The verifier only matters for the in-app confirmation callback, which this
/// slice does not implement. It must never contain a token or password.
class _MemoryPkceStorage extends GotrueAsyncStorage {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _values.remove(key);
  }
}
