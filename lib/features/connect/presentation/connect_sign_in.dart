/// Reusable email/password account card for Connect.
///
/// The card is deliberately callback-driven: the Connect screen owns the
/// account gateway, the busy flag and the user-facing error/notice strings.
/// It must not depend on Riverpod, Supabase or a Connect controller so it can
/// be used for both first sign-in and account creation.
library;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

typedef ConnectAuthAction =
    Future<void> Function(String email, String password);

/// Sign-in / create-account card used by the Connect screen.
///
/// In sign-in mode the submit button calls [onSignIn]; in create-account mode
/// it calls [onSignUp]. [onSkip] leaves remote control alone and keeps using
/// LAN-only Connect. [error] and [notice] are owned by the parent and are only
/// rendered here.
class ConnectSignInCard extends StatefulWidget {
  const ConnectSignInCard({
    super.key,
    required this.onSignIn,
    required this.onSignUp,
    required this.onSkip,
    this.busy = false,
    this.error,
    this.notice,
    this.initialEmail = '',
  });

  /// Sign in with an existing account.
  final ConnectAuthAction onSignIn;

  /// Create a new account. Confirmation may be required; the parent reports
  /// that through [notice].
  final ConnectAuthAction onSignUp;

  /// Continue without an account (LAN-only Connect).
  final VoidCallback onSkip;

  /// Disables the form and shows progress inside the submit button.
  final bool busy;

  /// Parent-owned error message, for example a rejected sign-in.
  final String? error;

  /// Parent-owned neutral message, for example "Check your email…".
  final String? notice;

  /// Pre-fills the email field, for example with the last known account.
  final String initialEmail;

  @override
  State<ConnectSignInCard> createState() => _ConnectSignInCardState();
}

class _ConnectSignInCardState extends State<ConnectSignInCard> {
  static const int _minPasswordLength = 6;

  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;
  late final FocusNode _emailFocus;
  late final FocusNode _passwordFocus;

  bool _createAccount = false;
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _emailError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
    _passwordController = TextEditingController();
    _emailFocus = FocusNode();
    _passwordFocus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant ConnectSignInCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow a parent-supplied prefill without clobbering typing.
    if (widget.initialEmail != oldWidget.initialEmail &&
        widget.initialEmail != _emailController.text) {
      _emailController.text = widget.initialEmail;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _toggleMode() {
    setState(() {
      _createAccount = !_createAccount;
      _emailError = null;
      _passwordError = null;
      _obscurePassword = true;
    });
  }

  Future<void> _submit() async {
    if (widget.busy || _submitting) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final emailError = email.contains('@') && email.contains('.')
        ? null
        : 'Enter a valid email address.';
    final passwordError = password.length >= _minPasswordLength
        ? null
        : 'Password must be at least $_minPasswordLength characters.';

    if (emailError != null || passwordError != null) {
      setState(() {
        _emailError = emailError;
        _passwordError = passwordError;
      });
      if (emailError != null) {
        _emailFocus.requestFocus();
      } else {
        _passwordFocus.requestFocus();
      }
      return;
    }

    setState(() {
      _emailError = null;
      _passwordError = null;
      _submitting = true;
    });

    try {
      await (_createAccount ? widget.onSignUp : widget.onSignIn)(
        email,
        password,
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final isBusy = widget.busy || _submitting;
    final submitLabel = _createAccount ? 'Create account' : 'Sign in';
    final notice = widget.notice;
    final error = widget.error;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.account_circle_outlined, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Connect account',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _createAccount
                  ? 'Create an account to control your PC over the internet.'
                  : 'Sign in to control your PC over the internet.',
              style: theme.textTheme.bodySmall,
            ),
            if (error != null && error.isNotEmpty) ...[
              const SizedBox(height: 12),
              _MessageBanner(
                key: const ValueKey('connect-sign-in-error'),
                message: error,
                icon: Icons.error_outline,
                background: colors.errorContainer,
                foreground: colors.onErrorContainer,
              ),
            ],
            if (notice != null && notice.isNotEmpty) ...[
              const SizedBox(height: 12),
              _MessageBanner(
                key: const ValueKey('connect-sign-in-notice'),
                message: notice,
                icon: Icons.info_outline,
                background: colors.secondaryContainer,
                foreground: colors.onSecondaryContainer,
              ),
            ],
            const SizedBox(height: 16),
            AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('connect-sign-in-email'),
                    controller: _emailController,
                    focusNode: _emailFocus,
                    enabled: !isBusy,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    autocorrect: false,
                    textCapitalization: TextCapitalization.none,
                    decoration: InputDecoration(
                      labelText: 'Email',
                      hintText: 'you@example.com',
                      border: const OutlineInputBorder(),
                      errorText: _emailError,
                    ),
                    onChanged: (_) {
                      if (_emailError != null) {
                        setState(() => _emailError = null);
                      }
                    },
                    onSubmitted: (_) => _passwordFocus.requestFocus(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('connect-sign-in-password'),
                    controller: _passwordController,
                    focusNode: _passwordFocus,
                    enabled: !isBusy,
                    obscureText: _obscurePassword,
                    keyboardType: TextInputType.visiblePassword,
                    textInputAction: TextInputAction.done,
                    autofillHints: [
                      _createAccount
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      hintText: _createAccount
                          ? 'At least $_minPasswordLength characters'
                          : null,
                      border: const OutlineInputBorder(),
                      errorText: _passwordError,
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        onPressed: isBusy
                            ? null
                            : () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    onChanged: (_) {
                      if (_passwordError != null) {
                        setState(() => _passwordError = null);
                      }
                    },
                    onSubmitted: (_) {
                      if (!isBusy) _submit();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('connect-sign-in-submit'),
              onPressed: isBusy ? null : _submit,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isBusy) ...[
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        key: const ValueKey('connect-sign-in-progress'),
                        strokeWidth: 2,
                        color: colors.onSurface,
                        semanticsLabel: _createAccount
                            ? 'Creating account'
                            : 'Signing in',
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(submitLabel),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: const ValueKey('connect-sign-in-toggle'),
                  onPressed: isBusy ? null : _toggleMode,
                  child: Text(_createAccount ? 'Sign in' : 'Create account'),
                ),
                TextButton(
                  key: const ValueKey('connect-sign-in-skip'),
                  onPressed: isBusy ? null : widget.onSkip,
                  child: const Text('Use LAN only'),
                ),
              ],
            ),
            Text(
              'LAN Connect works without an account.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    super.key,
    required this.message,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String message;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: foreground, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
