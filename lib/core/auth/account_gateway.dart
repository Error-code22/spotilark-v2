/// Reusable email/password account layer for Connect.
///
/// This is pure Dart on top of the `supabase` package. It deliberately does
/// not use `supabase_flutter`: that package brings native plugins, while the
/// relay only needs GoTrue, PostgREST and Realtime over Dart HTTP/WebSocket.
///
/// Tokens and passwords must never be logged. The concrete gateway stores the
/// refresh token through the app settings store and keeps the access token in
/// memory only.
library;

import 'package:supabase/supabase.dart';

/// A signed-in Spotilark account.
class AccountUser {
  const AccountUser({required this.id, required this.email});

  /// Supabase auth user id (the `auth.uid()` used by RLS).
  final String id;

  /// Normalized email address, or an empty string if Supabase omitted it.
  final String email;

  @override
  bool operator ==(Object other) =>
      other is AccountUser && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);

  @override
  String toString() => 'AccountUser($email)';
}

/// A user-facing account failure.
class AccountException implements Exception {
  const AccountException(this.message);

  /// Short, friendly text safe to show in the Connect UI.
  final String message;

  @override
  String toString() => 'AccountException: $message';
}

/// The account operations Connect depends on.
///
/// Other workstreams should accept this interface instead of the concrete
/// Supabase implementation so offline/LAN paths and tests can stay account-free.
abstract interface class AccountGateway {
  /// Trims surrounding whitespace and lowercases [email].
  ///
  /// Emails are compared case-insensitively by Supabase, so the UI and the
  /// stored value should agree on one canonical form.
  static String normalizeEmail(String email) => email.trim().toLowerCase();

  /// Returns a user-facing error for an invalid email, or null when it looks
  /// usable. This is deliberately permissive: the server remains the
  /// authority, and we only catch obvious typos before opening the network.
  static String? emailError(String email) {
    final value = normalizeEmail(email);
    if (value.isEmpty) return 'Enter your email address.';
    if (!_emailPattern.hasMatch(value)) return 'Enter a valid email address.';
    return null;
  }

  /// Whether this build has a Supabase URL and anon key.
  bool get isConfigured;

  /// The currently signed-in user, if a session has been restored or created.
  AccountUser? get currentUser;

  /// Emits the user on sign-in/token refresh and null after sign-out. Never
  /// closes until [dispose].
  Stream<AccountUser?> get changes;

  /// Restores a cached session. Returns null when there is nothing to restore
  /// or when the cached refresh token was rejected.
  Future<AccountUser?> restore();

  /// Signs in with email/password and returns the signed-in user.
  Future<AccountUser> signIn({required String email, required String password});

  /// Creates an account. Returns null when Supabase requires email
  /// confirmation before a session exists.
  Future<AccountUser?> signUp({
    required String email,
    required String password,
  });

  /// Signs out and clears the cached session. Best effort: local state is
  /// cleared even when the remote call fails.
  Future<void> signOut();

  /// The Supabase client for relay REST/RPC/Realtime calls.
  ///
  /// Throws [AccountException] when there is no restored session.
  Future<SupabaseClient> client();

  /// Releases the client and the auth subscription. Idempotent.
  void dispose();
}

final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
