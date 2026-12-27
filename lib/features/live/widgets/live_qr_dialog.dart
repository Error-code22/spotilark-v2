/// QR code dialog/sheet for sharing a live room invite.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/platform/file_channel.dart';
import '../live_invite.dart';

/// Shows a bottom sheet with QR code(s) and share/copy actions for the live room.
///
/// Displays one or two QR cards:
/// - LAN invite QR (code + host IP + port)
/// - Online invite QR (if online code is available and remote is enabled)
Future<void> showLiveQrSheet({
  required BuildContext context,
  required String lanCode,
  required String? lanHost,
  required int? lanPort,
  required String? onlineCode,
  required bool allowRemote,
  required FileChannel fileChannel,
}) async {
  final hasLanHost = lanHost != null && lanHost.isNotEmpty;
  final hasOnline = onlineCode != null && onlineCode.isNotEmpty && allowRemote;

  final lanInvite = LiveInvite.lan(
    code: lanCode,
    host: hasLanHost ? lanHost : '',
    port: lanPort ?? 8787,
  );
  final lanLink = lanInvite.buildLink();
  final lanShareMsg = lanInvite.buildShareMessage();

  final onlineInvite = hasOnline ? LiveInvite.online(code: onlineCode) : null;
  final onlineLink = onlineInvite?.buildLink() ?? '';
  final onlineShareMsg = onlineInvite?.buildShareMessage();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _LiveQrSheetContent(
      lanCode: lanCode,
      lanLink: lanLink,
      lanShareMsg: lanShareMsg,
      onlineCode: onlineCode,
      onlineLink: onlineLink,
      onlineShareMsg: onlineShareMsg,
      hasOnline: hasOnline,
      fileChannel: fileChannel,
    ),
  );
}

class _LiveQrSheetContent extends StatelessWidget {
  const _LiveQrSheetContent({
    required this.lanCode,
    required this.lanLink,
    required this.lanShareMsg,
    required this.onlineCode,
    required this.onlineLink,
    required this.onlineShareMsg,
    required this.hasOnline,
    required this.fileChannel,
  });

  final String lanCode;
  final String lanLink;
  final ShareMessage lanShareMsg;
  final String? onlineCode;
  final String onlineLink;
  final ShareMessage? onlineShareMsg;
  final bool hasOnline;
  final FileChannel fileChannel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final displayCode = _groupCode(lanCode);

    // LAN + online cards are taller than a phone once both invite codes are
    // present; let the sheet scroll so Copy/Share and the close button are
    // always reachable on short screens and in landscape.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Handle bar
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Share your room',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasOnline
                ? 'Two ways to invite friends:'
                : 'Share this code or link:',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          // LAN QR card
          _QrCard(
            title: 'LAN (same Wi-Fi)',
            subtitle: 'Code: $displayCode',
            qrData: lanLink,
            codeText: displayCode,
            linkText: lanLink,
            onCopyCode: () => _copy(context, lanCode, 'LAN code'),
            onCopyLink: () => _copy(context, lanLink, 'LAN link'),
            onShare: () => _share(context, lanShareMsg),
          ),
          if (hasOnline) ...[
            const SizedBox(height: 12),
            // Online QR card
            _QrCard(
              title: 'Online (anywhere)',
              subtitle: 'Invite code: ${onlineCode!.length > 16 ? onlineCode!.substring(0, 16) : onlineCode}…',
              qrData: onlineLink,
              codeText: onlineCode!,
              linkText: onlineLink,
              onCopyCode: () => _copy(context, onlineCode!, 'Online invite code'),
              onCopyLink: () => _copy(context, onlineLink, 'Online link'),
              onShare: () => _share(context, onlineShareMsg!),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  void _copy(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied $label')),
    );
  }

  void _share(BuildContext context, ShareMessage msg) {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    unawaited(fileChannel.shareText(subject: msg.title, text: msg.text));
    navigator.pop();
    messenger.showSnackBar(
      const SnackBar(content: Text('Opening share sheet…')),
    );
  }

  String _groupCode(String code) {
    if (code.length != 6) return code;
    return '${code.substring(0, 3)} ${code.substring(3, 6)}';
  }
}

class _QrCard extends StatelessWidget {
  const _QrCard({
    required this.title,
    required this.subtitle,
    required this.qrData,
    required this.codeText,
    required this.linkText,
    required this.onCopyCode,
    required this.onCopyLink,
    required this.onShare,
  });

  final String title;
  final String subtitle;
  final String qrData;
  final String codeText;
  final String linkText;
  final VoidCallback onCopyCode;
  final VoidCallback onCopyLink;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.qr_code, size: 20, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // QR code
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                data: qrData,
                size: 180,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
                semanticsLabel: '$title QR code',
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Code display
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              codeText,
              style: TextStyle(
                fontSize: 14,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Link display (truncated)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              linkText,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: cs.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 12),
          // Action buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('Copy code', overflow: TextOverflow.ellipsis),
                  onPressed: onCopyCode,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('Copy link', overflow: TextOverflow.ellipsis),
                  onPressed: onCopyLink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.share, size: 18),
              label: const Text('Share'),
              onPressed: onShare,
            ),
          ),
        ],
      ),
    );
  }
}
