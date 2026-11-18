import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../data/library_providers.dart';
import 'widgets/album_art.dart';

/// Media information (Lark's file-details panel).
///
/// The read-only rows show exactly what MediaStore reported, including path,
/// bitrate and dates the library never displays. "Edit library tags" writes
/// the same MediaStore columns the scanner reads back, so the edit survives a
/// rescan. On Android 10+ the OS can reject edits to files Spotilark does not
/// own; that failure is shown instead of pretending it worked.
class MediaInfoScreen extends ConsumerWidget {
  const MediaInfoScreen({super.key, required this.trackId});

  final int trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackAsync = ref.watch(trackByIdProvider(trackId));
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(title: const Text('Media info')),
      body: trackAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (track) {
          if (track == null) {
            return const Center(child: Text('Track not found'));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Center(
                child: AlbumArt(
                  albumId: track.albumId,
                  size: 132,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                track.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (track.artist.isNotEmpty)
                Text(
                  track.artist,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              const SizedBox(height: 20),
              _InfoRow(label: 'Album', value: track.album),
              _InfoRow(label: 'Album artist', value: track.albumArtist),
              _InfoRow(label: 'Track', value: track.trackNumber?.toString()),
              _InfoRow(label: 'Year', value: track.year?.toString()),
              _InfoRow(label: 'Genre', value: track.genre),
              _InfoRow(
                label: 'Duration',
                value: formatDurationMs(track.durationMs),
              ),
              _InfoRow(label: 'Format', value: track.mimeType),
              _InfoRow(
                label: 'Bitrate',
                value: track.bitrate == null ? null : '${track.bitrate} kbps',
              ),
              _InfoRow(label: 'Size', value: _formatBytes(track.sizeBytes)),
              _InfoRow(label: 'Folder', value: track.folderPath),
              _InfoRow(label: 'File name', value: track.fileName),
              _InfoRow(label: 'Added', value: _formatDate(track.dateAddedSec)),
              _InfoRow(
                label: 'Modified',
                value: _formatDate(track.dateModifiedSec),
              ),
              _InfoRow(label: 'Play count', value: '${track.playCount}'),
              _InfoRow(
                label: 'Listened',
                value: formatTotalDurationMs(track.listenedMs),
              ),
              const SizedBox(height: 20),
              if (track.isVideo)
                const SizedBox.shrink()
              else
                FilledButton.icon(
                  onPressed: () => _editTags(context, ref, track),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit library tags'),
                ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'These values come from Android MediaStore. '
                        'Tag edits update the library index, not the '
                        'audio file itself; the next scan keeps them.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static String? _formatBytes(int bytes) {
    if (bytes <= 0) return null;
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 10 || unit == 0 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }

  static String? _formatDate(int epochSeconds) {
    if (epochSeconds <= 0) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    final local = date.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

Future<void> _editTags(BuildContext context, WidgetRef ref, Track track) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TagEditorSheet(track: track),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Library tags updated'),
        ),
      );
  }
}

class _TagEditorSheet extends ConsumerStatefulWidget {
  const _TagEditorSheet({required this.track});

  final Track track;

  @override
  ConsumerState<_TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends ConsumerState<_TagEditorSheet> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.track.title);
  late final _artist = TextEditingController(text: widget.track.artist);
  late final _album = TextEditingController(text: widget.track.album);
  late final _year = TextEditingController(
    text: widget.track.year?.toString() ?? '',
  );
  late final _trackNumber = TextEditingController(
    text: widget.track.trackNumber?.toString() ?? '',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _album.dispose();
    _year.dispose();
    _trackNumber.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final yearText = _year.text.trim();
    final trackText = _trackNumber.text.trim();
    try {
      await ref
          .read(libraryRepositoryProvider)
          .updateTrackTags(
            widget.track.id,
            title: _title.text.trim(),
            artist: _artist.text.trim(),
            album: _album.text.trim(),
            year: yearText.isEmpty ? null : int.parse(yearText),
            trackNumber: trackText.isEmpty ? null : int.parse(trackText),
            clearYear: yearText.isEmpty,
            clearTrackNumber: trackText.isEmpty,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code == 'SECURITY'
            ? 'Android does not allow editing this file. Files created by '
                  'other apps can only be changed by their owner.'
            : (e.message ?? 'Android rejected the edit.');
      });
    } on UnsupportedError catch (e) {
      // Desktop: there is no MediaStore to write back to, and the files on
      // disk are the user's — Spotilark says so instead of faking an edit.
      if (!mounted) return;
      setState(() => _error = e.message ?? 'Editing tags is not supported.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save the tags: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Edit library tags',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                Platform.isAndroid
                    ? 'These fields are stored in Android MediaStore. '
                          'The audio file itself is not rewritten.'
                    : 'Tag editing is not available on desktop — your '
                          'files are read-only here. Use your music player '
                          'or a tagger to change them.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Title'),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? 'A title is required'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _artist,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Artist'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _album,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Album'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _year,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Year'),
                      validator: _validateNumber(0, 9999),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _trackNumber,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Track number',
                      ),
                      validator: _validateNumber(1, 9999),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save tags'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String? Function(String?) _validateNumber(int min, int max) {
    return (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) return null;
      final parsed = int.tryParse(text);
      if (parsed == null || parsed < min || parsed > max) {
        return 'Use $min–$max';
      }
      return null;
    };
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    if (value == null || value!.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(value!, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
