/// Connect v1 screen: host a phone remote (desktop) or control a PC (phone).
///
/// One screen, two panels. The mode is automatic (desktop hosts, Android is a
/// client) but can be forced for tests and desktop-as-client experiments.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../data/connect_providers.dart';
import '../domain/connect_client_controller.dart';
import '../domain/connect_host_controller.dart';
import '../domain/connect_models.dart';
import '../domain/connect_protocol.dart';
import '../domain/connect_qr.dart';
import 'connect_qr_image.dart';
import 'connect_qr_scanner.dart';

enum ConnectMode { auto, host, client }

class ConnectScreen extends ConsumerWidget {
  const ConnectScreen({super.key, this.mode = ConnectMode.auto});

  final ConnectMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hostMode = switch (mode) {
      ConnectMode.host => true,
      ConnectMode.client => false,
      ConnectMode.auto => !Platform.isAndroid,
    };

    return Scaffold(
      appBar: AppBar(title: Text(hostMode ? 'Phone remote' : 'Connect to PC')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          _Intro(hostMode: hostMode),
          const SizedBox(height: 16),
          if (hostMode) const _HostPanel() else const _ClientPanel(),
          const SizedBox(height: 24),
          const _SecurityNote(),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.hostMode});

  final bool hostMode;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          hostMode ? Icons.phonelink_ring : Icons.computer,
          color: accent,
          size: 36,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            hostMode
                ? 'Control this PC from Spotilark on your phone. Scan the QR '
                      'code, or type the code. Both devices must be on the '
                      'same Wi-Fi network.'
                : 'Use this phone as a remote for Spotilark on your computer, '
                      'or send a YouTube track there to play. Scan the QR code '
                      'on the PC, or enter its address.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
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
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(connectHostProvider.notifier).loadPairings(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectHostProvider);
    final controller = ref.read(connectHostProvider.notifier);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final qrHost = preferredConnectHost(state.addresses);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: SwitchListTile(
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
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Scan this with Spotilark on your phone. The QR uses '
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
                                _snack(context, 'Pairing code copied');
                              }
                            },
                    ),
                  ],
                ),
                if (state.pairingCodeExpiresAt != null)
                  _ExpiryText(expiresAt: state.pairingCodeExpiresAt!),
                const SizedBox(height: 4),
                Text(
                  'Or type this code on the phone. It works once and is '
                  'replaced after pairing.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'This PC',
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
                          _snack(context, 'Address copied');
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
            title: 'Connected now',
            child: state.connectedPeers.isEmpty
                ? const Text('No phone is connected.')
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
          title: 'Paired phones',
          child: state.pairedDevices.isEmpty
              ? const Text('No phones paired yet.')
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
    final controller = TextEditingController(text: '$current');
    final port = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Connect port'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Port',
            helperText: '1024–65535. Both devices must use the same port.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(int.tryParse(controller.text)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (port != null) {
      await ref.read(connectHostProvider.notifier).setPort(port);
    }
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
      _snack(context, 'That QR code is not a Spotilark Connect code.');
      return;
    }

    _host.text = payload.host;
    _port.text = '${payload.port}';
    _code.text = payload.code;

    if (payload.isExpired(ref.read(connectClockProvider)())) {
      _code.clear();
      _snack(context, 'That QR code expired. Get a fresh code on the PC.');
      return;
    }

    _snack(context, 'Connecting to ${payload.host}:${payload.port}…');
    await ref
        .read(connectClientProvider.notifier)
        .connect(host: payload.host, port: payload.port, code: payload.code);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectClientProvider);
    final controller = ref.read(connectClientProvider.notifier);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final canScanQr = ref.watch(connectQrScanSupportedProvider);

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
        else if (state.isWaitingForCode)
          _SectionCard(
            title: 'Pairing code',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enter the $connectPairingCodeLength-digit code shown in '
                  'Spotilark on ${state.hostName ?? state.targetHost ?? 'your PC'}.',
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
            title: 'Your PC',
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
                    'Scan the code on the PC, or enter its details below.',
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
                    labelText: 'PC address',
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
                          'Saved: ${state.pairing!.hostName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: controller.unpair,
                        child: const Text('Forget this PC'),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.computer, color: accent, size: 32),
            title: Text(state.hostName ?? 'PC'),
            subtitle: Text(
              'Connected · ${state.targetHost ?? state.pairing?.hostAddress ?? ''}'
              ':${state.targetPort ?? state.pairing?.port ?? connectDefaultPort}',
            ),
            trailing: Icon(Icons.circle, color: accent, size: 12),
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
              : const Text('Nothing is playing on the PC.'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onDisconnect,
                icon: const Icon(Icons.link_off),
                label: const Text('Disconnect'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextButton(
                onPressed: onUnpair,
                child: const Text('Forget this PC'),
              ),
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

class _SecurityNote extends StatelessWidget {
  const _SecurityNote();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Connect works only on your local network. v1 traffic is not encrypted '
      '— use it on a trusted Wi-Fi. QR codes contain the same short-lived '
      'pairing code and do not work over the internet. Codes expire after '
      '${connectPairingCodeTtl.inMinutes} minutes and stop working after '
      '$connectMaxPairingAttempts wrong attempts.',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)),
    );
}

String _shortDate(DateTime value) {
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}
