/// Connect v1 screen: host a library (PC or phone) or control a remote host.
///
/// One screen, two panels. The mode is automatic (desktop hosts, Android is a
/// client) but either device can take the other role. Explicit modes remain
/// available for tests, deep links, and the desktop-as-client entry.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/account_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/utils/format.dart';
import '../data/connect_providers.dart';
import '../../identify/data/identify_settings.dart';
import '../domain/connect_client_controller.dart';
import '../domain/connect_host_controller.dart';
import '../domain/connect_models.dart';
import '../domain/connect_protocol.dart';
import '../domain/connect_qr.dart';
import 'connect_qr_image.dart';
import 'connect_qr_scanner.dart';
import 'connect_sign_in.dart';
import 'remote_library_page.dart';
import '../../identify/presentation/identify_page.dart';

enum ConnectMode { auto, host, client }

/// Whether Connect should open in host mode for [mode] on the current platform.
///
/// Auto hosts on desktop and acts as a client on Android, so both kinds of
/// device can be the remote or the host.
bool connectHostsByDefault({
  required bool isAndroid,
  required ConnectMode mode,
}) {
  return switch (mode) {
    ConnectMode.host => true,
    ConnectMode.client => false,
    ConnectMode.auto => !isAndroid,
  };
}

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key, this.mode = ConnectMode.auto});

  final ConnectMode mode;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  /// Set only in auto mode when the user flips the "Control a PC" /
  /// "Host this phone" switch. Explicit modes never show the switch.
  bool? _hostOverride;

  @override
  Widget build(BuildContext context) {
    final isAndroid = ref.watch(connectIsAndroidProvider);
    final defaultHost = connectHostsByDefault(
      isAndroid: isAndroid,
      mode: widget.mode,
    );
    final hostMode = widget.mode == ConnectMode.auto
        ? (_hostOverride ?? defaultHost)
        : defaultHost;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          hostMode
              ? (isAndroid ? 'Phone host' : 'Phone remote')
              : 'Connect to device',
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          if (widget.mode == ConnectMode.auto) ...[
            _ModeSwitch(
              hostMode: hostMode,
              isAndroid: isAndroid,
              onChanged: (host) => setState(() => _hostOverride = host),
            ),
            const SizedBox(height: 12),
          ],
          _Intro(hostMode: hostMode, isAndroid: isAndroid),
          const SizedBox(height: 12),
          const _SecurityNote(),
          const SizedBox(height: 16),
          _AccountStrip(hostMode: hostMode),
          const SizedBox(height: 16),
          if (hostMode) const _HostPanel() else const _ClientPanel(),
          if (hostMode && !isAndroid) ...[
            const SizedBox(height: 8),
            const _ConnectToPhoneEntry(),
          ],
        ],
      ),
    );
  }
}

/// Compact role switch shown only in [ConnectMode.auto].
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.hostMode,
    required this.isAndroid,
    required this.onChanged,
  });

  final bool hostMode;
  final bool isAndroid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const ValueKey('connect-mode-switch'),
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          key: const ValueKey('connect-mode-client'),
          avatar: const Icon(Icons.computer, size: 18),
          label: const Text('Control a device'),
          selected: !hostMode,
          onSelected: (_) => onChanged(false),
        ),
        ChoiceChip(
          key: const ValueKey('connect-mode-host'),
          avatar: const Icon(Icons.phone_android, size: 18),
          label: Text(isAndroid ? 'Host this phone' : 'Host this PC'),
          selected: hostMode,
          onSelected: (_) => onChanged(true),
        ),
      ],
    );
  }
}

/// Desktop-only shortcut into the client panel for pairing with a phone host.
class _ConnectToPhoneEntry extends StatelessWidget {
  const _ConnectToPhoneEntry();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton.icon(
        key: const ValueKey('connect-to-phone'),
        icon: const Icon(Icons.phone_android),
        label: const Text('Connect to a phone'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const ConnectScreen(mode: ConnectMode.client),
          ),
        ),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.hostMode, required this.isAndroid});

  final bool hostMode;
  final bool isAndroid;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          hostMode
              ? (isAndroid ? Icons.phone_android : Icons.phonelink_ring)
              : Icons.computer,
          color: accent,
          size: 36,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            hostMode
                ? (isAndroid
                      ? 'Let another device control this phone and stream its '
                            'library over the same Wi-Fi. Scan this phone\'s QR '
                            'code on the other device, or enter the address and '
                            'code there.'
                      : 'Control this PC from Spotilark on your phone. Scan the '
                            'QR code on the same Wi-Fi, or sign in to both '
                            'devices to use the internet relay when you are '
                            'away.')
                : 'Use this device as a remote for Spotilark on the other one, '
                      'or send a YouTube track there to play. Scan the QR code '
                      'on the host, or enter its address.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

// ── Account ─────────────────────────────────────────────────────────────────

/// Account strip shared by both panels.
///
/// LAN Connect never needs this. The relay does, so this is where the PC and
/// the phone sign in to the same account before pairing remotely.
class _AccountStrip extends ConsumerStatefulWidget {
  const _AccountStrip({required this.hostMode});

  final bool hostMode;

  @override
  ConsumerState<_AccountStrip> createState() => _AccountStripState();
}

class _AccountStripState extends ConsumerState<_AccountStrip> {
  bool _formOpen = false;

  @override
  void initState() {
    super.initState();
    // The account layer does not auto-restore; do it once when Connect opens.
    Future<void>.microtask(
      () => ref.read(accountControllerProvider.notifier).restore(),
    );
  }

  Future<void> _signIn(String email, String password) async {
    await ref.read(accountControllerProvider.notifier).signIn(email, password);
    await _afterAuth();
  }

  Future<void> _signUp(String email, String password) async {
    await ref.read(accountControllerProvider.notifier).signUp(email, password);
    await _afterAuth();
  }

  Future<void> _afterAuth() async {
    if (!mounted) return;
    final account = ref.read(accountControllerProvider);
    if (!account.isSignedIn) return;
    setState(() => _formOpen = false);
    if (!widget.hostMode) {
      await ref.read(connectClientProvider.notifier).resumeAfterSignIn();
    }
  }

  Future<void> _signOut() async {
    setState(() => _formOpen = false);
    await ref.read(accountControllerProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountControllerProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final signedIn = account.isSignedIn;
    final error = account.error;
    final notice = error != null && error.startsWith('Check your email')
        ? error
        : null;

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              signedIn ? Icons.verified_user_outlined : Icons.person_outline,
              color: accent,
            ),
            title: Text(
              signedIn ? account.user!.email : 'Not signed in',
              key: const ValueKey('connect-account-email'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              signedIn
                  ? 'Remote Connect uses this account. Use the same account on '
                        'both devices.'
                  : 'LAN Connect works without an account. Sign in for remote '
                        'control over the internet.',
            ),
            trailing: account.busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : signedIn
                ? TextButton(
                    key: const ValueKey('connect-account-sign-out'),
                    onPressed: _signOut,
                    child: const Text('Sign out'),
                  )
                : TextButton(
                    key: const ValueKey('connect-account-sign-in'),
                    onPressed: () => setState(() => _formOpen = !_formOpen),
                    child: Text(_formOpen ? 'Close' : 'Sign in'),
                  ),
          ),
          if (!signedIn && _formOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: ConnectSignInCard(
                busy: account.busy,
                error: notice == null ? error : null,
                notice: notice,
                initialEmail: account.user?.email ?? '',
                onSignIn: _signIn,
                onSignUp: _signUp,
                onSkip: () => setState(() => _formOpen = false),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Host ───────────────────────────────────────────────────────────────────

class _HostPanel extends ConsumerStatefulWidget {
  const _HostPanel();

  @override
  ConsumerState<_HostPanel> createState() => _HostPanelState();
}

class _HostPanelState extends ConsumerState<_HostPanel> {
  bool _shareLibrary = true;
  bool _allowOfflineSaves = false;
  bool _allowIdentify = false;
  bool _saveIdentifyHistory = true;
  bool _settingsLoaded = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(connectHostProvider.notifier).loadPairings(),
    );
    Future<void>.microtask(_loadSettings);
  }

  Future<void> _loadSettings() async {
    if (_settingsLoaded) return;
    final store = ref.read(connectStoreProvider);
    _shareLibrary = await store.loadShareLibrary();
    _allowOfflineSaves = await store.loadAllowOfflineSaves();
    final identify = IdentifySettings(store.settingsStore);
    _allowIdentify = await identify.allowPairedDevices();
    _saveIdentifyHistory = await identify.saveHistory();
    _settingsLoaded = true;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectHostProvider);
    final controller = ref.read(connectHostProvider.notifier);
    final account = ref.watch(accountControllerProvider);
    final accountConfigured = ref.watch(accountGatewayProvider) != null;
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final qrHost = preferredConnectHost(state.addresses);
    // Identify needs a PC-side shazamio install; Android hosts cannot run it.
    final isAndroid = ref.watch(connectIsAndroidProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: SwitchListTile(
            key: const ValueKey('connect-enable'),
            secondary: Icon(Icons.wifi_tethering, color: accent),
            title: const Text('Enable Connect'),
            subtitle: Text(switch (state.status) {
              ConnectHostStatus.stopped => 'Not listening',
              ConnectHostStatus.starting => 'Starting…',
              ConnectHostStatus.listening => 'Listening on port ${state.port}',
              ConnectHostStatus.error => 'Could not start',
            }),
            value: state.isListening || state.isStarting,
            onChanged: state.isStarting
                ? null
                : (on) => on ? controller.start() : controller.stop(),
          ),
        ),
        if (state.error != null) ...[
          const SizedBox(height: 12),
          _ErrorCard(message: state.error!),
        ],
        if (state.isListening) ...[
          const SizedBox(height: 16),
          _RelayCard(
            state: state,
            isAndroid: isAndroid,
            accountEmail: account.user?.email,
            accountConfigured: accountConfigured,
            onApprove: controller.approveRelayDevice,
            onDeny: controller.denyRelayDevice,
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Pairing code',
            trailing: IconButton(
              tooltip: 'New code',
              icon: const Icon(Icons.refresh),
              onPressed: controller.refreshPairingCode,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (qrHost != null && state.pairingCode != null) ...[
                  Center(
                    child: ConnectQrImage(
                      key: const ValueKey('connect-qr'),
                      payload: ConnectQrPayload(
                        host: qrHost,
                        port: state.port,
                        code: state.pairingCode!,
                        expiresAt: state.pairingCodeExpiresAt,
                        relay: state.relay,
                        relayToken: state.relayToken,
                        hostId: state.hostId,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    state.hasRelay
                        ? 'Scan this on your other device. It tries '
                              '$qrHost:${state.port} on Wi-Fi first, then the '
                              'remote relay. Same Wi-Fi works without approval.'
                        : 'Scan this on your other device. The QR uses '
                              '$qrHost:${state.port}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        state.pairingCode ?? '------',
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(
                              letterSpacing: 8,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy code',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: state.pairingCode == null
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: state.pairingCode!),
                              );
                              if (context.mounted) {
                                showPillToast(context, 'Pairing code copied');
                              }
                            },
                    ),
                  ],
                ),
                if (state.pairingCodeExpiresAt != null)
                  _ExpiryText(expiresAt: state.pairingCodeExpiresAt!),
                const SizedBox(height: 4),
                Text(
                  'Or type this code on the other device. It works once and '
                  'is replaced after pairing.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: isAndroid ? 'This phone' : 'This PC',
            trailing: TextButton(
              onPressed: () => _editPort(context, state.port),
              child: const Text('Change port'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final address in state.addresses)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lan_outlined, color: accent),
                    title: SelectableText('$address:${state.port}'),
                    trailing: IconButton(
                      tooltip: 'Copy address',
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: '$address:${state.port}'),
                        );
                        if (context.mounted) {
                          showPillToast(context, 'Address copied');
                        }
                      },
                    ),
                  ),
                if (state.addresses.isEmpty)
                  const Text('No LAN address found. Check Wi-Fi/Ethernet.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Remote library',
            child: Column(
              children: [
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(Icons.library_music_outlined, color: accent),
                  title: const Text('Share my library'),
                  subtitle: const Text(
                    'Paired devices can browse and stream it on the same Wi-Fi.',
                  ),
                  value: _shareLibrary,
                  onChanged: (value) async {
                    await ref.read(connectStoreProvider).setShareLibrary(value);
                    await controller.reloadHostSettings();
                    if (context.mounted) setState(() => _shareLibrary = value);
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(Icons.download_outlined, color: accent),
                  title: const Text('Allow saving files offline'),
                  subtitle: const Text(
                    'Lets a paired device download files. Off is safer.',
                  ),
                  value: _allowOfflineSaves,
                  onChanged: (value) async {
                    await ref
                        .read(connectStoreProvider)
                        .setAllowOfflineSaves(value);
                    await controller.reloadHostSettings();
                    if (context.mounted) {
                      setState(() => _allowOfflineSaves = value);
                    }
                  },
                ),
              ],
            ),
          ),
          if (!isAndroid) ...[
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Identify',
              child: Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('connect-identify'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.graphic_eq, color: accent),
                    title: const Text('Let paired devices identify music'),
                    subtitle: const Text(
                      'The phone records a short clip; this PC runs your own '
                      'shazamio install on it. Off is safer.',
                    ),
                    value: _allowIdentify,
                    onChanged: (value) async {
                      final store = ref.read(connectStoreProvider);
                      await IdentifySettings(
                        store.settingsStore,
                      ).setAllowPairedDevices(value);
                      // Re-send welcome so a connected phone sees the new
                      // capability without reconnecting.
                      await controller.reloadHostSettings();
                      if (context.mounted) {
                        setState(() => _allowIdentify = value);
                      }
                    },
                  ),
                  SwitchListTile(
                    key: const ValueKey('connect-identify-history'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.history, color: accent),
                    title: const Text('Keep recognition history'),
                    subtitle: const Text(
                      'Stored in this PC\'s local database only. Audio is never saved.',
                    ),
                    value: _saveIdentifyHistory,
                    onChanged: (value) async {
                      final store = ref.read(connectStoreProvider);
                      await IdentifySettings(
                        store.settingsStore,
                      ).setSaveHistory(value);
                      if (context.mounted) {
                        setState(() => _saveIdentifyHistory = value);
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Connected now',
            child: state.connectedPeers.isEmpty
                ? const Text('No device is connected.')
                : Column(
                    children: [
                      for (final peer in state.connectedPeers)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.smartphone, color: accent),
                          title: Text(peer.deviceName),
                          subtitle: Text(peer.label),
                        ),
                    ],
                  ),
          ),
        ],
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Paired devices',
          child: state.pairedDevices.isEmpty
              ? const Text('No devices paired yet.')
              : Column(
                  children: [
                    for (final device in state.pairedDevices)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.phone_android, color: accent),
                        title: Text(device.deviceName),
                        subtitle: Text('Paired ${_shortDate(device.pairedAt)}'),
                        trailing: IconButton(
                          tooltip: 'Unpair',
                          icon: const Icon(Icons.link_off),
                          onPressed: () =>
                              controller.unpairDevice(device.deviceId),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _editPort(BuildContext context, int current) async {
    final port = await showDialog<int>(
      context: context,
      builder: (dialogContext) => _PortDialog(current: current),
    );
    if (port != null) {
      await ref.read(connectHostProvider.notifier).setPort(port);
    }
  }
}

class _PortDialog extends StatefulWidget {
  const _PortDialog({required this.current});

  final int current;

  @override
  State<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends State<_PortDialog> {
  late final _controller = TextEditingController(text: '${widget.current}');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() =>
      Navigator.of(context).pop(int.tryParse(_controller.text.trim()));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Connect port'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(
          labelText: 'Port',
          helperText: '1024–65535. Both devices must use the same port.',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

class _RelayCard extends StatelessWidget {
  const _RelayCard({
    required this.state,
    required this.isAndroid,
    required this.accountEmail,
    required this.accountConfigured,
    required this.onApprove,
    required this.onDeny,
  });

  final ConnectHostState state;
  final bool isAndroid;
  final String? accountEmail;
  final bool accountConfigured;
  final Future<void> Function(String deviceId) onApprove;
  final Future<void> Function(String deviceId) onDeny;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    final Widget body;
    if (state.relayStarting) {
      body = const Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Expanded(child: Text('Enabling remote access… LAN is already up.')),
        ],
      );
    } else if (state.relayError != null) {
      // A signed-out PC reports "Sign in to use remote control." as the relay
      // error. That is a prompt, not a failure: keep the account strip as the
      // single place where the user signs in.
      final needsSignIn =
          accountEmail == null && state.relayError!.contains('Sign in');
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            needsSignIn ? Icons.person_outline : Icons.cloud_off_outlined,
            color: needsSignIn ? accent : colors.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              needsSignIn
                  ? 'Sign in above to let other devices reach '
                        '${isAndroid ? 'this phone' : 'this PC'} over the '
                        'internet. LAN Connect works without an account.'
                  : 'Remote access is unavailable: ${state.relayError}\n'
                        'LAN Connect still works.',
            ),
          ),
        ],
      );
    } else if (state.hasRelay) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_done_outlined, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  accountEmail == null
                      ? 'Remote access is on.'
                      : 'Remote access is on for $accountEmail.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Other devices can reach ${isAndroid ? 'this phone' : 'this PC'} '
            'over the internet when Wi-Fi is unavailable. The QR token is '
            'short-lived and works once. Every new device needs approval for '
            'remote access.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (state.relayPending.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Waiting for approval',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Control on the same Wi-Fi already works. Tap Allow only if '
              'this device should also connect over the internet.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final member in state.relayPending)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.smartphone, color: accent),
                title: Text(
                  member.displayName.trim().isEmpty
                      ? member.deviceId
                      : member.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  member.platform.isEmpty
                      ? 'New device'
                      : 'New device · ${member.platform}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      key: ValueKey('connect-relay-deny-${member.deviceId}'),
                      onPressed: () => onDeny(member.deviceId),
                      child: const Text('Deny'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      key: ValueKey('connect-relay-allow-${member.deviceId}'),
                      onPressed: () => onApprove(member.deviceId),
                      child: const Text('Allow'),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    } else if (!accountConfigured) {
      body = const Text(
        'Remote access is not configured in this build. LAN Connect works '
        'without an account.',
      );
    } else if (accountEmail == null) {
      body = Text(
        'Sign in above to let other devices reach '
        '${isAndroid ? 'this phone' : 'this PC'} over the internet. '
        'LAN Connect works without an account.',
      );
    } else {
      body = const Text('Remote access has not started yet.');
    }

    return _SectionCard(title: 'Remote access', child: body);
  }
}

class _ExpiryText extends ConsumerStatefulWidget {
  const _ExpiryText({required this.expiresAt});

  final DateTime expiresAt;

  @override
  ConsumerState<_ExpiryText> createState() => _ExpiryTextState();
}

class _ExpiryTextState extends ConsumerState<_ExpiryText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Same clock the host uses to expire the code; tests inject a fixed one.
    final remaining = widget.expiresAt.difference(
      ref.read(connectClockProvider)(),
    );
    final seconds = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
    final label = seconds == 0
        ? 'Expired — generating a new code…'
        : 'Expires in ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Text(
      label,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

// ── Client ─────────────────────────────────────────────────────────────────

class _ClientPanel extends ConsumerStatefulWidget {
  const _ClientPanel();

  @override
  ConsumerState<_ClientPanel> createState() => _ClientPanelState();
}

class _ClientPanelState extends ConsumerState<_ClientPanel> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '$connectDefaultPort');
  final _code = TextEditingController();
  ProviderSubscription<ConnectClientState>? _subscription;
  String? _prefilledToken;

  @override
  void initState() {
    super.initState();
    _applyPairing(ref.read(connectClientProvider).pairing);
    _subscription = ref.listenManual<ConnectClientState>(
      connectClientProvider,
      (previous, next) => _applyPairing(next.pairing),
    );
  }

  @override
  void dispose() {
    _subscription?.close();
    _host.dispose();
    _port.dispose();
    _code.dispose();
    super.dispose();
  }

  void _applyPairing(ConnectClientPairing? pairing) {
    if (pairing == null || pairing.token == _prefilledToken) return;
    _prefilledToken = pairing.token;
    _host.text = pairing.hostAddress;
    _port.text = '${pairing.port}';
  }

  Future<void> _scanQr() async {
    final raw = await ref.read(connectQrScanLauncherProvider)(context);
    if (!mounted || raw == null) return;

    final payload = ConnectQrPayload.tryParse(raw);
    if (payload == null) {
      showPillToast(context, 'That QR code is not a Spotilark Connect code.');
      return;
    }

    if (payload.host.isNotEmpty) _host.text = payload.host;
    _port.text = '${payload.port}';
    _code.text = payload.code;

    if (payload.isExpired(ref.read(connectClockProvider)())) {
      _code.clear();
      showPillToast(context, 'That QR code expired. Get a fresh code on the host.');
      return;
    }

    showPillToast(
      context,
      payload.relay != null
          ? 'Pairing with ${payload.host}:${payload.port}, then the relay…'
          : 'Connecting to ${payload.host}:${payload.port}…',
    );
    await ref.read(connectClientProvider.notifier).connectQr(payload);
  }

  Future<void> _signIn(String email, String password) async {
    await ref.read(accountControllerProvider.notifier).signIn(email, password);
    await _resumeAfterAuth();
  }

  Future<void> _signUp(String email, String password) async {
    await ref.read(accountControllerProvider.notifier).signUp(email, password);
    await _resumeAfterAuth();
  }

  Future<void> _resumeAfterAuth() async {
    if (!mounted) return;
    if (!ref.read(accountControllerProvider).isSignedIn) return;
    await ref.read(connectClientProvider.notifier).resumeAfterSignIn();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectClientProvider);
    final controller = ref.read(connectClientProvider.notifier);
    final account = ref.watch(accountControllerProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final canScanQr = ref.watch(connectQrScanSupportedProvider);
    final accountError = account.error;
    final accountNotice =
        accountError != null && accountError.startsWith('Check your email')
        ? accountError
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.error != null) ...[
          _ErrorCard(message: state.error!),
          const SizedBox(height: 12),
        ],
        if (state.isConnected)
          _ConnectedCard(
            state: state,
            onDisconnect: controller.disconnect,
            onUnpair: controller.unpair,
          )
        else if (state.needsSignIn)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${state.hostName ?? state.targetHost ?? 'The host'} is not '
                'reachable on Wi-Fi. Sign in with the same account used on the '
                'host to use the internet relay.',
              ),
              const SizedBox(height: 12),
              ConnectSignInCard(
                busy: account.busy,
                error: accountNotice == null ? accountError : null,
                notice: accountNotice,
                initialEmail: account.user?.email ?? '',
                onSignIn: _signIn,
                onSignUp: _signUp,
                onSkip: controller.disconnect,
              ),
            ],
          )
        else if (state.isWaitingForApproval)
          _SectionCard(
            title: 'Waiting for approval',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Approve this phone on '
                  '${state.hostName ?? state.targetHost ?? 'the host'}. '
                  'Remote control starts as soon as the host allows it.',
                ),
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(
                  'Keep the host’s Connect screen open. The request expires if '
                  'the host does not answer.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: controller.disconnect,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          )
        else if (state.isWaitingForCode)
          _SectionCard(
            title: 'Pairing code',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enter the $connectPairingCodeLength-digit code shown in '
                  'Spotilark on ${state.hostName ?? state.targetHost ?? 'the host'}.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('connect-code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: connectPairingCodeLength,
                  decoration: const InputDecoration(
                    labelText: 'Pairing code',
                    counterText: '',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: controller.submitPairingCode,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => controller.submitPairingCode(_code.text),
                  icon: const Icon(Icons.link),
                  label: const Text('Pair'),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '${state.attemptsRemaining} attempts left',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: controller.disconnect,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (state.status == ConnectClientStatus.connecting)
          _SectionCard(
            title: 'Connecting',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reaching ${state.targetHost ?? ''}:'
                  '${state.targetPort ?? connectDefaultPort}…',
                ),
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: controller.disconnect,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          )
        else
          _SectionCard(
            title: 'Connect to a host',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canScanQr) ...[
                  FilledButton.tonalIcon(
                    key: const ValueKey('connect-scan-qr'),
                    onPressed: _scanQr,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan QR code'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scan the code on the host, or enter its details below.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  key: const ValueKey('connect-host'),
                  controller: _host,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Host address',
                    hintText: '192.168.1.20',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('connect-port'),
                  controller: _port,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('connect-code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: connectPairingCodeLength,
                  decoration: const InputDecoration(
                    labelText: 'Pairing code (first time only)',
                    counterText: '',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('connect-connect'),
                  onPressed: () => controller.connect(
                    host: _host.text,
                    port: int.tryParse(_port.text) ?? connectDefaultPort,
                    code: _code.text,
                  ),
                  icon: Icon(Icons.link, color: accent),
                  label: const Text('Connect'),
                ),
                if (state.pairing != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Saved: ${state.pairing!.hostName}'
                          '${state.pairing!.relay != null ? ' · remote' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: controller.unpair,
                        child: const Text('Forget host'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _ConnectedCard extends ConsumerWidget {
  const _ConnectedCard({
    required this.state,
    required this.onDisconnect,
    required this.onUnpair,
  });

  final ConnectClientState state;
  final Future<void> Function() onDisconnect;
  final Future<void> Function() onUnpair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final playback = state.playback;
    final controller = ref.read(connectClientProvider.notifier);
    final canBrowse = state.canBrowseRemoteLibrary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.computer, color: accent, size: 32),
            title: Text(state.hostName ?? 'Host'),
            subtitle: Text(
              state.isRelay
                  ? 'Remote · connected through the internet'
                  : 'Local · ${state.targetHost ?? state.pairing?.hostAddress ?? ''}'
                        ':${state.targetPort ?? state.pairing?.port ?? connectDefaultPort}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, color: accent, size: 12),
                const SizedBox(width: 6),
                Text(
                  state.isRelay ? 'Relay' : 'Local',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Now playing',
          child: playback.hasMedia
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      playback.title ?? 'Unknown track',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (playback.artist != null && playback.artist!.isNotEmpty)
                      Text(
                        playback.artist!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    const SizedBox(height: 8),
                    _RemoteSeekBar(
                      playback: playback,
                      onSeek: (position) => controller.sendCommand(
                        ConnectCommandAction.seek,
                        position: position,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          iconSize: 32,
                          onPressed: playback.canPrevious
                              ? () => controller.sendCommand(
                                  ConnectCommandAction.previous,
                                )
                              : null,
                          icon: const Icon(Icons.skip_previous),
                        ),
                        IconButton(
                          tooltip: playback.playing ? 'Pause' : 'Play',
                          iconSize: 48,
                          onPressed: () => controller.sendCommand(
                            playback.playing
                                ? ConnectCommandAction.pause
                                : ConnectCommandAction.play,
                          ),
                          icon: Icon(
                            playback.playing
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_filled,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next',
                          iconSize: 32,
                          onPressed: playback.canNext
                              ? () => controller.sendCommand(
                                  ConnectCommandAction.next,
                                )
                              : null,
                          icon: const Icon(Icons.skip_next),
                        ),
                      ],
                    ),
                  ],
                )
              : const Text('Nothing is playing on the host.'),
        ),
        if (canBrowse) ...[
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Remote library',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WideActionButton(
                  icon: Icons.library_music_outlined,
                  label: 'Browse host library',
                  onPressed: () =>
                      context.pushNamed(RemoteLibraryPage.routeName),
                ),
                if (state.isRelay) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Browsing uses the internet relay. Playing songs stored on '
                    'the host needs both devices on the same Wi-Fi.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _IdentifyEntry(),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: onDisconnect,
              icon: const Icon(Icons.link_off),
              label: const Text('Disconnect'),
            ),
            TextButton(
              onPressed: onUnpair,
              child: const Text('Forget host'),
            ),
          ],
        ),
      ],
    );
  }
}

class _RemoteSeekBar extends StatefulWidget {
  const _RemoteSeekBar({required this.playback, required this.onSeek});

  final ConnectPlaybackSnapshot playback;
  final ValueChanged<Duration> onSeek;

  @override
  State<_RemoteSeekBar> createState() => _RemoteSeekBarState();
}

class _RemoteSeekBarState extends State<_RemoteSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.playback.durationMs;
    final max = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final position = (_dragValue ?? widget.playback.positionMs.toDouble())
        .clamp(0.0, max);

    return Column(
      children: [
        Slider(
          value: position,
          max: max,
          onChanged: durationMs <= 0
              ? null
              : (value) => setState(() => _dragValue = value),
          onChangeEnd: durationMs <= 0
              ? null
              : (value) {
                  setState(() => _dragValue = null);
                  widget.onSeek(Duration(milliseconds: value.round()));
                },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDuration(Duration(milliseconds: position.round())),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                formatDuration(Duration(milliseconds: durationMs)),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Shared bits ─────────────────────────────────────────────────────────────

/// Full-width pill button that wraps its label instead of clipping it.
///
/// The old `FilledButton.icon` shrank to its content and overflowed at large
/// system font scales. This keeps the icon and text on one line when they fit
/// and lets the label wrap to a second line when they do not.
class _WideActionButton extends StatelessWidget {
  const _WideActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label, textAlign: TextAlign.center, softWrap: true),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: colors.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Identify entry card — shown only when the connected host supports recognition.
class _IdentifyEntry extends ConsumerWidget {
  const _IdentifyEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(connectClientProvider);
    if (!state.canRecognize) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Identify',
          child: _WideActionButton(
            icon: Icons.graphic_eq,
            label: 'Identify a song',
            onPressed: () => context.pushNamed(IdentifyPage.routeName),
          ),
        ),
      ],
    );
  }
}

class _SecurityNote extends StatelessWidget {
  const _SecurityNote();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'LAN mode works on your own Wi-Fi with no account. Any device can '
        'host: share its library with another device. Internet mode (away '
        'from home) goes through a hosted Supabase relay: it needs the same '
        'Spotilark account on both devices, and it carries control messages '
        'only — music still streams over LAN. The host must approve a device '
        'before it can connect over the internet; same-Wi-Fi Connect works '
        'without approval. QR codes carry a short-lived, single-use pairing '
        'token. Access stops as soon as the host unpairs it.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

// Toasts now go through showPillToast / toastProvider (see app_toast.dart).

String _shortDate(DateTime value) {
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}
