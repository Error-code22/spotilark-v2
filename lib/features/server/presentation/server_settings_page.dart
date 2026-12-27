/// Settings screen for managing self-hosted music server profiles (Home /
/// School laptops) and connecting to the reachable one.
//
// Profiles are persisted through ServerProfileStore; a profile does not need
// to be reachable to be saved. Connection is tested/established with ping.
library server_settings_page;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_toast.dart';
import '../data/server_api_client.dart';
import '../data/server_providers.dart';
import '../data/server_models.dart';

/// Settings screen for managing self-hosted music server profiles.
class ServerSettingsPage extends ConsumerStatefulWidget {
  const ServerSettingsPage({super.key});

  static const routeName = 'server-settings';

  @override
  ConsumerState<ServerSettingsPage> createState() => _ServerSettingsPageState();
}

class _ServerSettingsPageState extends ConsumerState<ServerSettingsPage> {
  final _nameController = TextEditingController();
  final _urlController = TextEditingController();
  final _tokenController = TextEditingController();
  ServerProfile? _editing;

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(serverControllerProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final colors = Theme.of(context).colorScheme;

    final appBarActions = <Widget>[
      IconButton(
        key: const ValueKey('server-profile-add'),
        tooltip: 'Add server',
        icon: const Icon(Icons.add),
        onPressed: () => _openProfileDialog(null),
      ),
    ];
    if (state.isConnected) {
      appBarActions.add(
        PopupMenuButton<String>(
          tooltip: 'Server actions',
          icon: const Icon(Icons.more_vert),
          onSelected: (value) async {
            switch (value) {
              case 'open-library':
                context.go('/server-library');
                break;
              case 'rescan':
                await _rescanServer();
                break;
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'open-library',
              child: ListTile(
                leading: Icon(Icons.library_music),
                title: Text('Open library'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'rescan',
              child: ListTile(
                leading: Icon(Icons.refresh),
                title: Text('Rescan server'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Music server'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/library'),
        ),
        actions: appBarActions,
      ),
      body: _buildBody(context, state, accent, colors),
    );
  }

  Widget _buildBody(
      BuildContext context,
      ServerControllerState state,
      Color accent,
      ColorScheme colors,
  ) {
    // Connecting — first ever connect or a retry in progress.
    if (state.isConnecting) {
      return const Center(child: CircularProgressIndicator());
    }

    // No profiles configured at all.
    if (state.profiles.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.router_outlined, size: 64, color: accent),
            const SizedBox(height: 16),
            Text(
              'No music servers',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Add your Home or School laptop server to browse its library.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const ValueKey('server-profile-add'),
              icon: const Icon(Icons.add),
              label: const Text('Add server'),
              onPressed: () => _openProfileDialog(null),
            ),
          ],
        ),
      );
    }

    // Profiles exist but none reachable.
    if (state.isOffline && state.activeProfile == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colors.error),
            const SizedBox(height: 16),
            Text(
              'Can\'t reach any server',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              state.error ?? 'Check Tailscale/Wi-Fi.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const ValueKey('server-profile-retry'),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              onPressed: () =>
                  ref.read(serverControllerProvider.notifier).connect(),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => context.go('/server-settings'),
              child: const Text('Add another server'),
            ),
          ],
        ),
      );
    }

    // Connected: list of profiles with the active one first.
    return ListView.builder(
      itemCount: state.profiles.length,
      itemBuilder: (context, index) {
        final profile = state.profiles[index];
        final isActive = state.activeProfile?.id == profile.id;
        return _ProfileRow(
          profile: profile,
          isActive: isActive,
          accent: accent,
          onTap: () => _openProfileDialog(profile),
          onTest: () => _testConnection(profile),
          onConnect: () => _selectProfile(profile),
          onDelete: () => _confirmDelete(profile),
        );
      },
    );
  }

  /// Opens the add / edit profile dialog.
  Future<void> _openProfileDialog(ServerProfile? profile) async {
    _editing = profile;
    _nameController.text = profile?.name ?? '';
    _urlController.text = profile?.baseUrl ?? '';
    _tokenController.text = profile?.token ?? '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(profile == null ? 'Add server' : 'Edit server'),
        content: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'Home',
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Enter a name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'Server URL',
                  hintText: 'https://home.tailnet.ts.net',
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Enter a server URL';
                  if (!ServerApiClient.isValidBaseUrl(v)) {
                    return 'Use http:// or https://';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _tokenController,
                decoration: const InputDecoration(
                  labelText: 'API token',
                  hintText: 'token',
                ),
                obscureText: true,
              ),
            ],
          ),
        ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('server-profile-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          if (profile != null)
            TextButton(
              key: const ValueKey('server-profile-delete-dialog'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _confirmDelete(profile);
              },
              child: const Text('Delete'),
            ),
          FilledButton(
            key: const ValueKey('server-profile-save'),
            onPressed: _saveProfile,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Saves the profile from the form (add or update).
  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final profile = ServerProfile(
      id: _editing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameController.text.trim(),
      baseUrl: _urlController.text.trim().replaceAll(RegExp(r'/+$'), ''),
      token: _tokenController.text.trim(),
    );
    await ref.read(serverControllerProvider.notifier).saveProfile(profile);
    if (!mounted) return;
    Navigator.of(context).pop();
    _editing = null;
    _nameController.clear();
    _urlController.clear();
    _tokenController.clear();
    // Auto-connect when the first profile is saved.
    final state = ref.read(serverControllerProvider);
    if (state.activeProfile == null) {
      await ref.read(serverControllerProvider.notifier).connect();
    }
    if (mounted) {
      showPillToast(context, 'Server "${profile.name}" saved.');
    }
  }

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  /// Pings [profile] and reports serverName/trackCount or the mapped error.
  Future<void> _testConnection(ServerProfile profile) async {
    try {
      final ping = await ref.read(serverApiClientProvider).ping(profile);
      if (!mounted) return;
      showPillToast(
        context,
        'Connected to ${ping.serverName ?? profile.name}'
            ' (${ping.trackCount ?? 0} tracks)',
      );
    } on ServerApiException catch (e) {
      if (!mounted) return;
      showPillToast(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showPillToast(context, 'Unexpected error.');
    }
  }

  /// Selects (activates) [profile].
  Future<void> _selectProfile(ServerProfile profile) async {
    await ref.read(serverControllerProvider.notifier).selectProfile(profile.id);
    if (mounted) {
      showPillToast(context, 'Connected to ${profile.name}.');
    }
  }

  /// Rescans the active server and reports added/updated/removed.
  Future<void> _rescanServer() async {
    final active = ref.read(serverControllerProvider).activeProfile;
    if (active == null) return;
    try {
      final result = await ref.read(serverApiClientProvider).scan(active);
      if (!mounted) return;
      showPillToast(
        context,
        'Rescan complete: ${result.added} added, '
        '${result.updated} updated, ${result.removed} removed, '
        '${result.total} total.',
      );
    } on ServerApiException catch (e) {
      if (!mounted) return;
      showPillToast(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showPillToast(context, 'Rescan failed.');
    }
  }

  /// Confirms deletion of [profile] then removes it.
  Future<void> _confirmDelete(ServerProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete server'),
        content: Text('Remove "${profile.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('server-profile-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await ref.read(serverControllerProvider.notifier).removeProfile(profile.id);
    if (mounted) {
      showPillToast(context, 'Server "${profile.name}" removed.');
    }
  }
}

/// One profile row in the settings list.
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.profile,
    required this.isActive,
    required this.accent,
    required this.onTap,
    required this.onTest,
    required this.onConnect,
    required this.onDelete,
  });

  final ServerProfile profile;
  final bool isActive;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onTest;
  final VoidCallback onConnect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      key: ValueKey('server-profile-row-${profile.id}'),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Center(child: Icon(Icons.router_outlined)),
      ),
      title: Text(
        profile.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: Text(
        '${profile.baseUrl}${isActive ? '  •  active' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('server-profile-test-${profile.id}'),
            tooltip: 'Test connection',
            icon: const Icon(Icons.wifi),
            onPressed: onTest,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
          if (isActive)
            Icon(Icons.check_circle, color: accent, size: 24)
          else
            TextButton(
              key: ValueKey('server-profile-connect-${profile.id}'),
              onPressed: onConnect,
              child: const Text('Connect'),
            ),
          IconButton(
            key: ValueKey('server-profile-delete-${profile.id}'),
            tooltip: 'Delete',
            icon: Icon(Icons.delete_outline, color: colors.error),
            onPressed: onDelete,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
