/// Riverpod wiring for the reusable account layer.
///
/// [accountGatewayProvider] is null when dotenv has no Supabase config (which
/// is also the case under `flutter test`). [accountControllerProvider] owns the
/// user-facing state and never throws for expected account failures: errors
/// land in [AccountState.error] so the sign-in UI can render them inline.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../db/app_settings_store.dart';
import '../db/database_provider.dart';
import 'account_gateway.dart';
import 'supabase_account_gateway.dart';

const String _notAvailable = 'Remote Connect is not configured in this build.';
const String _confirmEmail =
    'Check your email to confirm your account, then sign in.';

/// The account backend, or null when this build has no Supabase config.
///
/// Creating this provider never touches the network; the gateway only connects
/// when a screen restores or signs in. Tests override it with a fake.
final accountGatewayProvider = Provider<AccountGateway?>((ref) {
  final String url;
  final String anonKey;
  try {
    url = AppConfig.supabaseUrl.trim();
    anonKey = AppConfig.supabaseAnonKey.trim();
  } catch (_) {
    // AppConfig throws when dotenv has not been loaded.
    return null;
  }
  if (url.isEmpty || anonKey.isEmpty || !url.startsWith('http')) return null;

  final gateway = SupabaseAccountGateway(
    supabaseUrl: url,
    anonKey: anonKey,
    store: AppSettingsStore(ref.read(databaseProvider)),
  );
  ref.onDispose(gateway.dispose);
  return gateway;
});

/// Account UI state shared by the Connect screen and both controllers.
class AccountState {
  const AccountState({this.user, this.busy = false, this.error});

  final AccountUser? user;
  final bool busy;
  final String? error;

  bool get isSignedIn => user != null;

  AccountState copyWith({
    AccountUser? user,
    bool? busy,
    String? error,
    bool clearUser = false,
    bool clearError = false,
  }) {
    return AccountState(
      user: clearUser ? null : (user ?? this.user),
      busy: busy ?? this.busy,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Serializes account actions and exposes friendly progress/error state.
class AccountController extends Notifier<AccountState> {
  StreamSubscription<AccountUser?>? _changesSubscription;

  @override
  AccountState build() {
    final gateway = ref.watch(accountGatewayProvider);
    _changesSubscription = gateway?.changes.listen(
      (user) {
        if (!ref.mounted) return;
        // A token refresh or a forced sign-out can happen outside this
        // controller. Mirror it, and clear stale errors once auth succeeds.
        state = state.copyWith(
          user: user,
          clearUser: user == null,
          clearError: true,
        );
      },
      onError: (Object _) {
        // Refresh failures are retried by the gateway. The UI only needs the
        // resulting signedOut event or its own restore error.
      },
    );
    ref.onDispose(() {
      unawaited(_changesSubscription?.cancel());
      _changesSubscription = null;
    });

    return AccountState(user: gateway?.currentUser);
  }

  /// Loads a persisted session once. Safe to call on screen start.
  Future<void> restore() async {
    if (state.busy) return;

    final gateway = ref.read(accountGatewayProvider);
    if (gateway == null) {
      state = const AccountState(error: _notAvailable);
      return;
    }

    state = state.copyWith(busy: true, clearError: true);
    try {
      final user = await gateway.restore();
      if (!ref.mounted) return;
      state = AccountState(user: user);
    } on AccountException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, error: error.message);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        busy: false,
        error: 'Could not restore your session. Try again.',
      );
    }
  }

  /// Signs in and leaves the new user in [AccountState.user].
  Future<void> signIn(String email, String password) async {
    if (state.busy) return;

    final gateway = ref.read(accountGatewayProvider);
    if (gateway == null) {
      state = const AccountState(error: _notAvailable);
      return;
    }

    state = state.copyWith(busy: true, clearError: true);
    try {
      final user = await gateway.signIn(email: email, password: password);
      if (!ref.mounted) return;
      state = AccountState(user: user);
    } on AccountException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, error: error.message);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        busy: false,
        error: 'Could not sign in. Try again.',
      );
    }
  }

  /// Creates an account. A null result means Supabase requires the user to
  /// confirm their email; that is a notice (kept in [AccountState.error] so
  /// the existing form has one message slot), not a signed-in session.
  Future<void> signUp(String email, String password) async {
    if (state.busy) return;

    final gateway = ref.read(accountGatewayProvider);
    if (gateway == null) {
      state = const AccountState(error: _notAvailable);
      return;
    }

    state = state.copyWith(busy: true, clearError: true);
    try {
      final user = await gateway.signUp(email: email, password: password);
      if (!ref.mounted) return;
      if (user == null) {
        state = const AccountState(error: _confirmEmail);
      } else {
        state = AccountState(user: user);
      }
    } on AccountException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, error: error.message);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        busy: false,
        error: 'Could not create your account. Try again.',
      );
    }
  }

  /// Signs out locally even if the remote sign-out call fails.
  Future<void> signOut() async {
    if (state.busy) return;

    final gateway = ref.read(accountGatewayProvider);
    if (gateway == null) {
      state = const AccountState();
      return;
    }

    state = state.copyWith(busy: true, clearError: true);
    String? error;
    try {
      await gateway.signOut();
    } on AccountException catch (failure) {
      error = failure.message;
    } catch (_) {
      error =
          'Could not reach Spotilark, but you are signed out on this device.';
    }

    if (!ref.mounted) return;
    state = AccountState(error: error);
  }

  void clearError() {
    if (state.error == null) return;
    state = state.copyWith(clearError: true);
  }
}

final accountControllerProvider =
    NotifierProvider<AccountController, AccountState>(AccountController.new);
