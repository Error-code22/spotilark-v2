// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $TracksTable extends Tracks with TableInfo<$TracksTable, Track> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TracksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistMeta = const VerificationMeta('artist');
  @override
  late final GeneratedColumn<String> artist = GeneratedColumn<String>(
    'artist',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _albumMeta = const VerificationMeta('album');
  @override
  late final GeneratedColumn<String> album = GeneratedColumn<String>(
    'album',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _albumIdMeta = const VerificationMeta(
    'albumId',
  );
  @override
  late final GeneratedColumn<int> albumId = GeneratedColumn<int>(
    'album_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _albumArtistMeta = const VerificationMeta(
    'albumArtist',
  );
  @override
  late final GeneratedColumn<String> albumArtist = GeneratedColumn<String>(
    'album_artist',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _trackNumberMeta = const VerificationMeta(
    'trackNumber',
  );
  @override
  late final GeneratedColumn<int> trackNumber = GeneratedColumn<int>(
    'track_number',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _yearMeta = const VerificationMeta('year');
  @override
  late final GeneratedColumn<int> year = GeneratedColumn<int>(
    'year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _genreMeta = const VerificationMeta('genre');
  @override
  late final GeneratedColumn<String> genre = GeneratedColumn<String>(
    'genre',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dateAddedSecMeta = const VerificationMeta(
    'dateAddedSec',
  );
  @override
  late final GeneratedColumn<int> dateAddedSec = GeneratedColumn<int>(
    'date_added_sec',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dateModifiedSecMeta = const VerificationMeta(
    'dateModifiedSec',
  );
  @override
  late final GeneratedColumn<int> dateModifiedSec = GeneratedColumn<int>(
    'date_modified_sec',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('audio/mpeg'),
  );
  static const VerificationMeta _bitrateMeta = const VerificationMeta(
    'bitrate',
  );
  @override
  late final GeneratedColumn<int> bitrate = GeneratedColumn<int>(
    'bitrate',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isVideoMeta = const VerificationMeta(
    'isVideo',
  );
  @override
  late final GeneratedColumn<bool> isVideo = GeneratedColumn<bool>(
    'is_video',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_video" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _folderPathMeta = const VerificationMeta(
    'folderPath',
  );
  @override
  late final GeneratedColumn<String> folderPath = GeneratedColumn<String>(
    'folder_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _isHiddenMeta = const VerificationMeta(
    'isHidden',
  );
  @override
  late final GeneratedColumn<bool> isHidden = GeneratedColumn<bool>(
    'is_hidden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_hidden" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isUserHiddenMeta = const VerificationMeta(
    'isUserHidden',
  );
  @override
  late final GeneratedColumn<bool> isUserHidden = GeneratedColumn<bool>(
    'is_user_hidden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_user_hidden" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _playCountMeta = const VerificationMeta(
    'playCount',
  );
  @override
  late final GeneratedColumn<int> playCount = GeneratedColumn<int>(
    'play_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isFavoriteMeta = const VerificationMeta(
    'isFavorite',
  );
  @override
  late final GeneratedColumn<bool> isFavorite = GeneratedColumn<bool>(
    'is_favorite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_favorite" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _favoritedAtMsMeta = const VerificationMeta(
    'favoritedAtMs',
  );
  @override
  late final GeneratedColumn<int> favoritedAtMs = GeneratedColumn<int>(
    'favorited_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastPlayedAtMsMeta = const VerificationMeta(
    'lastPlayedAtMs',
  );
  @override
  late final GeneratedColumn<int> lastPlayedAtMs = GeneratedColumn<int>(
    'last_played_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _listenedMsMeta = const VerificationMeta(
    'listenedMs',
  );
  @override
  late final GeneratedColumn<int> listenedMs = GeneratedColumn<int>(
    'listened_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isHiddenSuppressedMeta =
      const VerificationMeta('isHiddenSuppressed');
  @override
  late final GeneratedColumn<bool> isHiddenSuppressed = GeneratedColumn<bool>(
    'is_hidden_suppressed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_hidden_suppressed" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    artist,
    album,
    albumId,
    albumArtist,
    durationMs,
    trackNumber,
    year,
    genre,
    sizeBytes,
    dateAddedSec,
    dateModifiedSec,
    mimeType,
    bitrate,
    isVideo,
    folderPath,
    fileName,
    isHidden,
    isUserHidden,
    playCount,
    isFavorite,
    favoritedAtMs,
    lastPlayedAtMs,
    listenedMs,
    isHiddenSuppressed,
    isDeleted,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tracks';
  @override
  VerificationContext validateIntegrity(
    Insertable<Track> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist')) {
      context.handle(
        _artistMeta,
        artist.isAcceptableOrUnknown(data['artist']!, _artistMeta),
      );
    }
    if (data.containsKey('album')) {
      context.handle(
        _albumMeta,
        album.isAcceptableOrUnknown(data['album']!, _albumMeta),
      );
    }
    if (data.containsKey('album_id')) {
      context.handle(
        _albumIdMeta,
        albumId.isAcceptableOrUnknown(data['album_id']!, _albumIdMeta),
      );
    }
    if (data.containsKey('album_artist')) {
      context.handle(
        _albumArtistMeta,
        albumArtist.isAcceptableOrUnknown(
          data['album_artist']!,
          _albumArtistMeta,
        ),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('track_number')) {
      context.handle(
        _trackNumberMeta,
        trackNumber.isAcceptableOrUnknown(
          data['track_number']!,
          _trackNumberMeta,
        ),
      );
    }
    if (data.containsKey('year')) {
      context.handle(
        _yearMeta,
        year.isAcceptableOrUnknown(data['year']!, _yearMeta),
      );
    }
    if (data.containsKey('genre')) {
      context.handle(
        _genreMeta,
        genre.isAcceptableOrUnknown(data['genre']!, _genreMeta),
      );
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    }
    if (data.containsKey('date_added_sec')) {
      context.handle(
        _dateAddedSecMeta,
        dateAddedSec.isAcceptableOrUnknown(
          data['date_added_sec']!,
          _dateAddedSecMeta,
        ),
      );
    }
    if (data.containsKey('date_modified_sec')) {
      context.handle(
        _dateModifiedSecMeta,
        dateModifiedSec.isAcceptableOrUnknown(
          data['date_modified_sec']!,
          _dateModifiedSecMeta,
        ),
      );
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    }
    if (data.containsKey('bitrate')) {
      context.handle(
        _bitrateMeta,
        bitrate.isAcceptableOrUnknown(data['bitrate']!, _bitrateMeta),
      );
    }
    if (data.containsKey('is_video')) {
      context.handle(
        _isVideoMeta,
        isVideo.isAcceptableOrUnknown(data['is_video']!, _isVideoMeta),
      );
    }
    if (data.containsKey('folder_path')) {
      context.handle(
        _folderPathMeta,
        folderPath.isAcceptableOrUnknown(data['folder_path']!, _folderPathMeta),
      );
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    }
    if (data.containsKey('is_hidden')) {
      context.handle(
        _isHiddenMeta,
        isHidden.isAcceptableOrUnknown(data['is_hidden']!, _isHiddenMeta),
      );
    }
    if (data.containsKey('is_user_hidden')) {
      context.handle(
        _isUserHiddenMeta,
        isUserHidden.isAcceptableOrUnknown(
          data['is_user_hidden']!,
          _isUserHiddenMeta,
        ),
      );
    }
    if (data.containsKey('play_count')) {
      context.handle(
        _playCountMeta,
        playCount.isAcceptableOrUnknown(data['play_count']!, _playCountMeta),
      );
    }
    if (data.containsKey('is_favorite')) {
      context.handle(
        _isFavoriteMeta,
        isFavorite.isAcceptableOrUnknown(data['is_favorite']!, _isFavoriteMeta),
      );
    }
    if (data.containsKey('favorited_at_ms')) {
      context.handle(
        _favoritedAtMsMeta,
        favoritedAtMs.isAcceptableOrUnknown(
          data['favorited_at_ms']!,
          _favoritedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('last_played_at_ms')) {
      context.handle(
        _lastPlayedAtMsMeta,
        lastPlayedAtMs.isAcceptableOrUnknown(
          data['last_played_at_ms']!,
          _lastPlayedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('listened_ms')) {
      context.handle(
        _listenedMsMeta,
        listenedMs.isAcceptableOrUnknown(data['listened_ms']!, _listenedMsMeta),
      );
    }
    if (data.containsKey('is_hidden_suppressed')) {
      context.handle(
        _isHiddenSuppressedMeta,
        isHiddenSuppressed.isAcceptableOrUnknown(
          data['is_hidden_suppressed']!,
          _isHiddenSuppressedMeta,
        ),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Track map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Track(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist'],
      )!,
      album: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album'],
      )!,
      albumId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}album_id'],
      ),
      albumArtist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album_artist'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      trackNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_number'],
      ),
      year: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}year'],
      ),
      genre: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}genre'],
      ),
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      dateAddedSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_added_sec'],
      )!,
      dateModifiedSec: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_modified_sec'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      bitrate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bitrate'],
      ),
      isVideo: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_video'],
      )!,
      folderPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}folder_path'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      isHidden: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_hidden'],
      )!,
      isUserHidden: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_user_hidden'],
      )!,
      playCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}play_count'],
      )!,
      isFavorite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_favorite'],
      )!,
      favoritedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}favorited_at_ms'],
      )!,
      lastPlayedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_played_at_ms'],
      )!,
      listenedMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}listened_ms'],
      )!,
      isHiddenSuppressed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_hidden_suppressed'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_deleted'],
      )!,
    );
  }

  @override
  $TracksTable createAlias(String alias) {
    return $TracksTable(attachedDatabase, alias);
  }
}

class Track extends DataClass implements Insertable<Track> {
  /// MediaStore `_ID`. Not autoIncrement — this is the platform's own id and
  /// doubles as our primary key. Playback builds `content://media/external/
  /// audio/media/{id}` from it, so we never store content URIs.
  final int id;
  final String title;
  final String artist;
  final String album;

  /// Join key for album art (`content://media/external/audio/albumart/{id}`).
  final int? albumId;
  final String? albumArtist;
  final int durationMs;
  final int? trackNumber;
  final int? year;

  /// Filled in a later milestone — MediaStore exposes genres only through a
  /// relation join, so the scanner leaves it null for now (M4).
  final String? genre;
  final int sizeBytes;
  final int dateAddedSec;
  final int dateModifiedSec;
  final String mimeType;
  final int? bitrate;

  /// Splits the Videos tab from Songs (Lark's six-tab split).
  final bool isVideo;

  /// Derived from the file path — powers the Folders tab.
  final String folderPath;
  final String fileName;

  /// Lark's hidden-files vault (`HiddenMediaFetcher`). Hidden files are
  /// scanned but not shown unless the user opts in. This is the SCANNER's
  /// view (dot-files / `.nomedia`), rewritten on every rescan.
  final bool isHidden;

  /// M8c — the USER's "removed from library" flag (multi-select delete).
  /// Deliberately separate from [isHidden]: that one comes from the
  /// filesystem and is overwritten by `applyScan` on every rescan, so a
  /// shared column would resurrect every deleted song the moment the user
  /// pulls to refresh. `applyScan` never writes this column (its companions
  /// leave it out), so user deletions survive rescans until restored.
  final bool isUserHidden;

  /// Incremented by the playback handler each time a track starts (M4) —
  /// powers the "Most played" sort. Survives rescans: `applyScan` upserts
  /// only the scanned columns it receives, and companions leave this one out.
  final int playCount;

  /// Favorite / "Liked" flag (schema v7). Kept on the track row so a rescan
  /// cannot lose it; `favoritedAtMs` provides newest-first ordering for the
  /// Liked smart list.
  final bool isFavorite;
  final int favoritedAtMs;

  /// Last time the track actually started (epoch ms). Powers the Recently
  /// played smart list; zero means it has never played.
  final int lastPlayedAtMs;

  /// Accumulated audible listening time (milliseconds). The handler only adds
  /// deltas while the player is actually running, so leaving a song paused
  /// never inflates this.
  final int listenedMs;

  /// User override for a scanner-hidden file: when true, `isHidden` rows are
  /// allowed back into the normal library without touching the file or
  /// MediaStore. `applyScan` rewrites `isHidden` but never this column, so an
  /// unhide survives a rescan.
  final bool isHiddenSuppressed;

  /// Soft-delete: a file that vanished from the device keeps its row (and its
  /// playlist membership) but disappears from the library. A rescan flips it
  /// back if the file returns.
  final bool isDeleted;
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumId,
    this.albumArtist,
    required this.durationMs,
    this.trackNumber,
    this.year,
    this.genre,
    required this.sizeBytes,
    required this.dateAddedSec,
    required this.dateModifiedSec,
    required this.mimeType,
    this.bitrate,
    required this.isVideo,
    required this.folderPath,
    required this.fileName,
    required this.isHidden,
    required this.isUserHidden,
    required this.playCount,
    required this.isFavorite,
    required this.favoritedAtMs,
    required this.lastPlayedAtMs,
    required this.listenedMs,
    required this.isHiddenSuppressed,
    required this.isDeleted,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    map['artist'] = Variable<String>(artist);
    map['album'] = Variable<String>(album);
    if (!nullToAbsent || albumId != null) {
      map['album_id'] = Variable<int>(albumId);
    }
    if (!nullToAbsent || albumArtist != null) {
      map['album_artist'] = Variable<String>(albumArtist);
    }
    map['duration_ms'] = Variable<int>(durationMs);
    if (!nullToAbsent || trackNumber != null) {
      map['track_number'] = Variable<int>(trackNumber);
    }
    if (!nullToAbsent || year != null) {
      map['year'] = Variable<int>(year);
    }
    if (!nullToAbsent || genre != null) {
      map['genre'] = Variable<String>(genre);
    }
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['date_added_sec'] = Variable<int>(dateAddedSec);
    map['date_modified_sec'] = Variable<int>(dateModifiedSec);
    map['mime_type'] = Variable<String>(mimeType);
    if (!nullToAbsent || bitrate != null) {
      map['bitrate'] = Variable<int>(bitrate);
    }
    map['is_video'] = Variable<bool>(isVideo);
    map['folder_path'] = Variable<String>(folderPath);
    map['file_name'] = Variable<String>(fileName);
    map['is_hidden'] = Variable<bool>(isHidden);
    map['is_user_hidden'] = Variable<bool>(isUserHidden);
    map['play_count'] = Variable<int>(playCount);
    map['is_favorite'] = Variable<bool>(isFavorite);
    map['favorited_at_ms'] = Variable<int>(favoritedAtMs);
    map['last_played_at_ms'] = Variable<int>(lastPlayedAtMs);
    map['listened_ms'] = Variable<int>(listenedMs);
    map['is_hidden_suppressed'] = Variable<bool>(isHiddenSuppressed);
    map['is_deleted'] = Variable<bool>(isDeleted);
    return map;
  }

  TracksCompanion toCompanion(bool nullToAbsent) {
    return TracksCompanion(
      id: Value(id),
      title: Value(title),
      artist: Value(artist),
      album: Value(album),
      albumId: albumId == null && nullToAbsent
          ? const Value.absent()
          : Value(albumId),
      albumArtist: albumArtist == null && nullToAbsent
          ? const Value.absent()
          : Value(albumArtist),
      durationMs: Value(durationMs),
      trackNumber: trackNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(trackNumber),
      year: year == null && nullToAbsent ? const Value.absent() : Value(year),
      genre: genre == null && nullToAbsent
          ? const Value.absent()
          : Value(genre),
      sizeBytes: Value(sizeBytes),
      dateAddedSec: Value(dateAddedSec),
      dateModifiedSec: Value(dateModifiedSec),
      mimeType: Value(mimeType),
      bitrate: bitrate == null && nullToAbsent
          ? const Value.absent()
          : Value(bitrate),
      isVideo: Value(isVideo),
      folderPath: Value(folderPath),
      fileName: Value(fileName),
      isHidden: Value(isHidden),
      isUserHidden: Value(isUserHidden),
      playCount: Value(playCount),
      isFavorite: Value(isFavorite),
      favoritedAtMs: Value(favoritedAtMs),
      lastPlayedAtMs: Value(lastPlayedAtMs),
      listenedMs: Value(listenedMs),
      isHiddenSuppressed: Value(isHiddenSuppressed),
      isDeleted: Value(isDeleted),
    );
  }

  factory Track.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Track(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      artist: serializer.fromJson<String>(json['artist']),
      album: serializer.fromJson<String>(json['album']),
      albumId: serializer.fromJson<int?>(json['albumId']),
      albumArtist: serializer.fromJson<String?>(json['albumArtist']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      trackNumber: serializer.fromJson<int?>(json['trackNumber']),
      year: serializer.fromJson<int?>(json['year']),
      genre: serializer.fromJson<String?>(json['genre']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      dateAddedSec: serializer.fromJson<int>(json['dateAddedSec']),
      dateModifiedSec: serializer.fromJson<int>(json['dateModifiedSec']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      bitrate: serializer.fromJson<int?>(json['bitrate']),
      isVideo: serializer.fromJson<bool>(json['isVideo']),
      folderPath: serializer.fromJson<String>(json['folderPath']),
      fileName: serializer.fromJson<String>(json['fileName']),
      isHidden: serializer.fromJson<bool>(json['isHidden']),
      isUserHidden: serializer.fromJson<bool>(json['isUserHidden']),
      playCount: serializer.fromJson<int>(json['playCount']),
      isFavorite: serializer.fromJson<bool>(json['isFavorite']),
      favoritedAtMs: serializer.fromJson<int>(json['favoritedAtMs']),
      lastPlayedAtMs: serializer.fromJson<int>(json['lastPlayedAtMs']),
      listenedMs: serializer.fromJson<int>(json['listenedMs']),
      isHiddenSuppressed: serializer.fromJson<bool>(json['isHiddenSuppressed']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'artist': serializer.toJson<String>(artist),
      'album': serializer.toJson<String>(album),
      'albumId': serializer.toJson<int?>(albumId),
      'albumArtist': serializer.toJson<String?>(albumArtist),
      'durationMs': serializer.toJson<int>(durationMs),
      'trackNumber': serializer.toJson<int?>(trackNumber),
      'year': serializer.toJson<int?>(year),
      'genre': serializer.toJson<String?>(genre),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'dateAddedSec': serializer.toJson<int>(dateAddedSec),
      'dateModifiedSec': serializer.toJson<int>(dateModifiedSec),
      'mimeType': serializer.toJson<String>(mimeType),
      'bitrate': serializer.toJson<int?>(bitrate),
      'isVideo': serializer.toJson<bool>(isVideo),
      'folderPath': serializer.toJson<String>(folderPath),
      'fileName': serializer.toJson<String>(fileName),
      'isHidden': serializer.toJson<bool>(isHidden),
      'isUserHidden': serializer.toJson<bool>(isUserHidden),
      'playCount': serializer.toJson<int>(playCount),
      'isFavorite': serializer.toJson<bool>(isFavorite),
      'favoritedAtMs': serializer.toJson<int>(favoritedAtMs),
      'lastPlayedAtMs': serializer.toJson<int>(lastPlayedAtMs),
      'listenedMs': serializer.toJson<int>(listenedMs),
      'isHiddenSuppressed': serializer.toJson<bool>(isHiddenSuppressed),
      'isDeleted': serializer.toJson<bool>(isDeleted),
    };
  }

  Track copyWith({
    int? id,
    String? title,
    String? artist,
    String? album,
    Value<int?> albumId = const Value.absent(),
    Value<String?> albumArtist = const Value.absent(),
    int? durationMs,
    Value<int?> trackNumber = const Value.absent(),
    Value<int?> year = const Value.absent(),
    Value<String?> genre = const Value.absent(),
    int? sizeBytes,
    int? dateAddedSec,
    int? dateModifiedSec,
    String? mimeType,
    Value<int?> bitrate = const Value.absent(),
    bool? isVideo,
    String? folderPath,
    String? fileName,
    bool? isHidden,
    bool? isUserHidden,
    int? playCount,
    bool? isFavorite,
    int? favoritedAtMs,
    int? lastPlayedAtMs,
    int? listenedMs,
    bool? isHiddenSuppressed,
    bool? isDeleted,
  }) => Track(
    id: id ?? this.id,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    album: album ?? this.album,
    albumId: albumId.present ? albumId.value : this.albumId,
    albumArtist: albumArtist.present ? albumArtist.value : this.albumArtist,
    durationMs: durationMs ?? this.durationMs,
    trackNumber: trackNumber.present ? trackNumber.value : this.trackNumber,
    year: year.present ? year.value : this.year,
    genre: genre.present ? genre.value : this.genre,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    dateAddedSec: dateAddedSec ?? this.dateAddedSec,
    dateModifiedSec: dateModifiedSec ?? this.dateModifiedSec,
    mimeType: mimeType ?? this.mimeType,
    bitrate: bitrate.present ? bitrate.value : this.bitrate,
    isVideo: isVideo ?? this.isVideo,
    folderPath: folderPath ?? this.folderPath,
    fileName: fileName ?? this.fileName,
    isHidden: isHidden ?? this.isHidden,
    isUserHidden: isUserHidden ?? this.isUserHidden,
    playCount: playCount ?? this.playCount,
    isFavorite: isFavorite ?? this.isFavorite,
    favoritedAtMs: favoritedAtMs ?? this.favoritedAtMs,
    lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
    listenedMs: listenedMs ?? this.listenedMs,
    isHiddenSuppressed: isHiddenSuppressed ?? this.isHiddenSuppressed,
    isDeleted: isDeleted ?? this.isDeleted,
  );
  Track copyWithCompanion(TracksCompanion data) {
    return Track(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      artist: data.artist.present ? data.artist.value : this.artist,
      album: data.album.present ? data.album.value : this.album,
      albumId: data.albumId.present ? data.albumId.value : this.albumId,
      albumArtist: data.albumArtist.present
          ? data.albumArtist.value
          : this.albumArtist,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      trackNumber: data.trackNumber.present
          ? data.trackNumber.value
          : this.trackNumber,
      year: data.year.present ? data.year.value : this.year,
      genre: data.genre.present ? data.genre.value : this.genre,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      dateAddedSec: data.dateAddedSec.present
          ? data.dateAddedSec.value
          : this.dateAddedSec,
      dateModifiedSec: data.dateModifiedSec.present
          ? data.dateModifiedSec.value
          : this.dateModifiedSec,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      bitrate: data.bitrate.present ? data.bitrate.value : this.bitrate,
      isVideo: data.isVideo.present ? data.isVideo.value : this.isVideo,
      folderPath: data.folderPath.present
          ? data.folderPath.value
          : this.folderPath,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      isHidden: data.isHidden.present ? data.isHidden.value : this.isHidden,
      isUserHidden: data.isUserHidden.present
          ? data.isUserHidden.value
          : this.isUserHidden,
      playCount: data.playCount.present ? data.playCount.value : this.playCount,
      isFavorite: data.isFavorite.present
          ? data.isFavorite.value
          : this.isFavorite,
      favoritedAtMs: data.favoritedAtMs.present
          ? data.favoritedAtMs.value
          : this.favoritedAtMs,
      lastPlayedAtMs: data.lastPlayedAtMs.present
          ? data.lastPlayedAtMs.value
          : this.lastPlayedAtMs,
      listenedMs: data.listenedMs.present
          ? data.listenedMs.value
          : this.listenedMs,
      isHiddenSuppressed: data.isHiddenSuppressed.present
          ? data.isHiddenSuppressed.value
          : this.isHiddenSuppressed,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Track(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('albumId: $albumId, ')
          ..write('albumArtist: $albumArtist, ')
          ..write('durationMs: $durationMs, ')
          ..write('trackNumber: $trackNumber, ')
          ..write('year: $year, ')
          ..write('genre: $genre, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('dateAddedSec: $dateAddedSec, ')
          ..write('dateModifiedSec: $dateModifiedSec, ')
          ..write('mimeType: $mimeType, ')
          ..write('bitrate: $bitrate, ')
          ..write('isVideo: $isVideo, ')
          ..write('folderPath: $folderPath, ')
          ..write('fileName: $fileName, ')
          ..write('isHidden: $isHidden, ')
          ..write('isUserHidden: $isUserHidden, ')
          ..write('playCount: $playCount, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('favoritedAtMs: $favoritedAtMs, ')
          ..write('lastPlayedAtMs: $lastPlayedAtMs, ')
          ..write('listenedMs: $listenedMs, ')
          ..write('isHiddenSuppressed: $isHiddenSuppressed, ')
          ..write('isDeleted: $isDeleted')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    artist,
    album,
    albumId,
    albumArtist,
    durationMs,
    trackNumber,
    year,
    genre,
    sizeBytes,
    dateAddedSec,
    dateModifiedSec,
    mimeType,
    bitrate,
    isVideo,
    folderPath,
    fileName,
    isHidden,
    isUserHidden,
    playCount,
    isFavorite,
    favoritedAtMs,
    lastPlayedAtMs,
    listenedMs,
    isHiddenSuppressed,
    isDeleted,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Track &&
          other.id == this.id &&
          other.title == this.title &&
          other.artist == this.artist &&
          other.album == this.album &&
          other.albumId == this.albumId &&
          other.albumArtist == this.albumArtist &&
          other.durationMs == this.durationMs &&
          other.trackNumber == this.trackNumber &&
          other.year == this.year &&
          other.genre == this.genre &&
          other.sizeBytes == this.sizeBytes &&
          other.dateAddedSec == this.dateAddedSec &&
          other.dateModifiedSec == this.dateModifiedSec &&
          other.mimeType == this.mimeType &&
          other.bitrate == this.bitrate &&
          other.isVideo == this.isVideo &&
          other.folderPath == this.folderPath &&
          other.fileName == this.fileName &&
          other.isHidden == this.isHidden &&
          other.isUserHidden == this.isUserHidden &&
          other.playCount == this.playCount &&
          other.isFavorite == this.isFavorite &&
          other.favoritedAtMs == this.favoritedAtMs &&
          other.lastPlayedAtMs == this.lastPlayedAtMs &&
          other.listenedMs == this.listenedMs &&
          other.isHiddenSuppressed == this.isHiddenSuppressed &&
          other.isDeleted == this.isDeleted);
}

class TracksCompanion extends UpdateCompanion<Track> {
  final Value<int> id;
  final Value<String> title;
  final Value<String> artist;
  final Value<String> album;
  final Value<int?> albumId;
  final Value<String?> albumArtist;
  final Value<int> durationMs;
  final Value<int?> trackNumber;
  final Value<int?> year;
  final Value<String?> genre;
  final Value<int> sizeBytes;
  final Value<int> dateAddedSec;
  final Value<int> dateModifiedSec;
  final Value<String> mimeType;
  final Value<int?> bitrate;
  final Value<bool> isVideo;
  final Value<String> folderPath;
  final Value<String> fileName;
  final Value<bool> isHidden;
  final Value<bool> isUserHidden;
  final Value<int> playCount;
  final Value<bool> isFavorite;
  final Value<int> favoritedAtMs;
  final Value<int> lastPlayedAtMs;
  final Value<int> listenedMs;
  final Value<bool> isHiddenSuppressed;
  final Value<bool> isDeleted;
  const TracksCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.albumId = const Value.absent(),
    this.albumArtist = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.trackNumber = const Value.absent(),
    this.year = const Value.absent(),
    this.genre = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.dateAddedSec = const Value.absent(),
    this.dateModifiedSec = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.bitrate = const Value.absent(),
    this.isVideo = const Value.absent(),
    this.folderPath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.isHidden = const Value.absent(),
    this.isUserHidden = const Value.absent(),
    this.playCount = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.favoritedAtMs = const Value.absent(),
    this.lastPlayedAtMs = const Value.absent(),
    this.listenedMs = const Value.absent(),
    this.isHiddenSuppressed = const Value.absent(),
    this.isDeleted = const Value.absent(),
  });
  TracksCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.albumId = const Value.absent(),
    this.albumArtist = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.trackNumber = const Value.absent(),
    this.year = const Value.absent(),
    this.genre = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.dateAddedSec = const Value.absent(),
    this.dateModifiedSec = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.bitrate = const Value.absent(),
    this.isVideo = const Value.absent(),
    this.folderPath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.isHidden = const Value.absent(),
    this.isUserHidden = const Value.absent(),
    this.playCount = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.favoritedAtMs = const Value.absent(),
    this.lastPlayedAtMs = const Value.absent(),
    this.listenedMs = const Value.absent(),
    this.isHiddenSuppressed = const Value.absent(),
    this.isDeleted = const Value.absent(),
  }) : title = Value(title);
  static Insertable<Track> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<String>? artist,
    Expression<String>? album,
    Expression<int>? albumId,
    Expression<String>? albumArtist,
    Expression<int>? durationMs,
    Expression<int>? trackNumber,
    Expression<int>? year,
    Expression<String>? genre,
    Expression<int>? sizeBytes,
    Expression<int>? dateAddedSec,
    Expression<int>? dateModifiedSec,
    Expression<String>? mimeType,
    Expression<int>? bitrate,
    Expression<bool>? isVideo,
    Expression<String>? folderPath,
    Expression<String>? fileName,
    Expression<bool>? isHidden,
    Expression<bool>? isUserHidden,
    Expression<int>? playCount,
    Expression<bool>? isFavorite,
    Expression<int>? favoritedAtMs,
    Expression<int>? lastPlayedAtMs,
    Expression<int>? listenedMs,
    Expression<bool>? isHiddenSuppressed,
    Expression<bool>? isDeleted,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (album != null) 'album': album,
      if (albumId != null) 'album_id': albumId,
      if (albumArtist != null) 'album_artist': albumArtist,
      if (durationMs != null) 'duration_ms': durationMs,
      if (trackNumber != null) 'track_number': trackNumber,
      if (year != null) 'year': year,
      if (genre != null) 'genre': genre,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (dateAddedSec != null) 'date_added_sec': dateAddedSec,
      if (dateModifiedSec != null) 'date_modified_sec': dateModifiedSec,
      if (mimeType != null) 'mime_type': mimeType,
      if (bitrate != null) 'bitrate': bitrate,
      if (isVideo != null) 'is_video': isVideo,
      if (folderPath != null) 'folder_path': folderPath,
      if (fileName != null) 'file_name': fileName,
      if (isHidden != null) 'is_hidden': isHidden,
      if (isUserHidden != null) 'is_user_hidden': isUserHidden,
      if (playCount != null) 'play_count': playCount,
      if (isFavorite != null) 'is_favorite': isFavorite,
      if (favoritedAtMs != null) 'favorited_at_ms': favoritedAtMs,
      if (lastPlayedAtMs != null) 'last_played_at_ms': lastPlayedAtMs,
      if (listenedMs != null) 'listened_ms': listenedMs,
      if (isHiddenSuppressed != null)
        'is_hidden_suppressed': isHiddenSuppressed,
      if (isDeleted != null) 'is_deleted': isDeleted,
    });
  }

  TracksCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<String>? artist,
    Value<String>? album,
    Value<int?>? albumId,
    Value<String?>? albumArtist,
    Value<int>? durationMs,
    Value<int?>? trackNumber,
    Value<int?>? year,
    Value<String?>? genre,
    Value<int>? sizeBytes,
    Value<int>? dateAddedSec,
    Value<int>? dateModifiedSec,
    Value<String>? mimeType,
    Value<int?>? bitrate,
    Value<bool>? isVideo,
    Value<String>? folderPath,
    Value<String>? fileName,
    Value<bool>? isHidden,
    Value<bool>? isUserHidden,
    Value<int>? playCount,
    Value<bool>? isFavorite,
    Value<int>? favoritedAtMs,
    Value<int>? lastPlayedAtMs,
    Value<int>? listenedMs,
    Value<bool>? isHiddenSuppressed,
    Value<bool>? isDeleted,
  }) {
    return TracksCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumId: albumId ?? this.albumId,
      albumArtist: albumArtist ?? this.albumArtist,
      durationMs: durationMs ?? this.durationMs,
      trackNumber: trackNumber ?? this.trackNumber,
      year: year ?? this.year,
      genre: genre ?? this.genre,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      dateAddedSec: dateAddedSec ?? this.dateAddedSec,
      dateModifiedSec: dateModifiedSec ?? this.dateModifiedSec,
      mimeType: mimeType ?? this.mimeType,
      bitrate: bitrate ?? this.bitrate,
      isVideo: isVideo ?? this.isVideo,
      folderPath: folderPath ?? this.folderPath,
      fileName: fileName ?? this.fileName,
      isHidden: isHidden ?? this.isHidden,
      isUserHidden: isUserHidden ?? this.isUserHidden,
      playCount: playCount ?? this.playCount,
      isFavorite: isFavorite ?? this.isFavorite,
      favoritedAtMs: favoritedAtMs ?? this.favoritedAtMs,
      lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
      listenedMs: listenedMs ?? this.listenedMs,
      isHiddenSuppressed: isHiddenSuppressed ?? this.isHiddenSuppressed,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artist.present) {
      map['artist'] = Variable<String>(artist.value);
    }
    if (album.present) {
      map['album'] = Variable<String>(album.value);
    }
    if (albumId.present) {
      map['album_id'] = Variable<int>(albumId.value);
    }
    if (albumArtist.present) {
      map['album_artist'] = Variable<String>(albumArtist.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (trackNumber.present) {
      map['track_number'] = Variable<int>(trackNumber.value);
    }
    if (year.present) {
      map['year'] = Variable<int>(year.value);
    }
    if (genre.present) {
      map['genre'] = Variable<String>(genre.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (dateAddedSec.present) {
      map['date_added_sec'] = Variable<int>(dateAddedSec.value);
    }
    if (dateModifiedSec.present) {
      map['date_modified_sec'] = Variable<int>(dateModifiedSec.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (bitrate.present) {
      map['bitrate'] = Variable<int>(bitrate.value);
    }
    if (isVideo.present) {
      map['is_video'] = Variable<bool>(isVideo.value);
    }
    if (folderPath.present) {
      map['folder_path'] = Variable<String>(folderPath.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (isHidden.present) {
      map['is_hidden'] = Variable<bool>(isHidden.value);
    }
    if (isUserHidden.present) {
      map['is_user_hidden'] = Variable<bool>(isUserHidden.value);
    }
    if (playCount.present) {
      map['play_count'] = Variable<int>(playCount.value);
    }
    if (isFavorite.present) {
      map['is_favorite'] = Variable<bool>(isFavorite.value);
    }
    if (favoritedAtMs.present) {
      map['favorited_at_ms'] = Variable<int>(favoritedAtMs.value);
    }
    if (lastPlayedAtMs.present) {
      map['last_played_at_ms'] = Variable<int>(lastPlayedAtMs.value);
    }
    if (listenedMs.present) {
      map['listened_ms'] = Variable<int>(listenedMs.value);
    }
    if (isHiddenSuppressed.present) {
      map['is_hidden_suppressed'] = Variable<bool>(isHiddenSuppressed.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TracksCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('albumId: $albumId, ')
          ..write('albumArtist: $albumArtist, ')
          ..write('durationMs: $durationMs, ')
          ..write('trackNumber: $trackNumber, ')
          ..write('year: $year, ')
          ..write('genre: $genre, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('dateAddedSec: $dateAddedSec, ')
          ..write('dateModifiedSec: $dateModifiedSec, ')
          ..write('mimeType: $mimeType, ')
          ..write('bitrate: $bitrate, ')
          ..write('isVideo: $isVideo, ')
          ..write('folderPath: $folderPath, ')
          ..write('fileName: $fileName, ')
          ..write('isHidden: $isHidden, ')
          ..write('isUserHidden: $isUserHidden, ')
          ..write('playCount: $playCount, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('favoritedAtMs: $favoritedAtMs, ')
          ..write('lastPlayedAtMs: $lastPlayedAtMs, ')
          ..write('listenedMs: $listenedMs, ')
          ..write('isHiddenSuppressed: $isHiddenSuppressed, ')
          ..write('isDeleted: $isDeleted')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  const AppSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory AppSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSetting copyWith({String? key, String? value}) =>
      AppSetting(key: key ?? this.key, value: value ?? this.value);
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlaylistsTable extends Playlists
    with TableInfo<$PlaylistsTable, Playlist> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _coverPathMeta = const VerificationMeta(
    'coverPath',
  );
  @override
  late final GeneratedColumn<String> coverPath = GeneratedColumn<String>(
    'cover_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceUrlMeta = const VerificationMeta(
    'sourceUrl',
  );
  @override
  late final GeneratedColumn<String> sourceUrl = GeneratedColumn<String>(
    'source_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    createdAtMs,
    coverPath,
    sourceUrl,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlists';
  @override
  VerificationContext validateIntegrity(
    Insertable<Playlist> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    }
    if (data.containsKey('cover_path')) {
      context.handle(
        _coverPathMeta,
        coverPath.isAcceptableOrUnknown(data['cover_path']!, _coverPathMeta),
      );
    }
    if (data.containsKey('source_url')) {
      context.handle(
        _sourceUrlMeta,
        sourceUrl.isAcceptableOrUnknown(data['source_url']!, _sourceUrlMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Playlist map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Playlist(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      coverPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_path'],
      ),
      sourceUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_url'],
      ),
    );
  }

  @override
  $PlaylistsTable createAlias(String alias) {
    return $PlaylistsTable(attachedDatabase, alias);
  }
}

class Playlist extends DataClass implements Insertable<Playlist> {
  final int id;

  /// Not unique — Lark allows same-named playlists; the create dialog
  /// doesn't dedupe either.
  final String name;

  /// Epoch ms — "Newest" sort for the Playlists tab.
  final int createdAtMs;

  /// Absolute path to a user-chosen cover copied into app-private storage
  /// (schema v7). Null keeps Lark's first-member artwork / placeholder.
  final String? coverPath;

  /// The YouTube playlist this playlist was imported from (schema v10), kept
  /// so a future "Refresh from YouTube" can re-fetch it. Null for playlists
  /// built by hand.
  final String? sourceUrl;
  const Playlist({
    required this.id,
    required this.name,
    required this.createdAtMs,
    this.coverPath,
    this.sourceUrl,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    if (!nullToAbsent || coverPath != null) {
      map['cover_path'] = Variable<String>(coverPath);
    }
    if (!nullToAbsent || sourceUrl != null) {
      map['source_url'] = Variable<String>(sourceUrl);
    }
    return map;
  }

  PlaylistsCompanion toCompanion(bool nullToAbsent) {
    return PlaylistsCompanion(
      id: Value(id),
      name: Value(name),
      createdAtMs: Value(createdAtMs),
      coverPath: coverPath == null && nullToAbsent
          ? const Value.absent()
          : Value(coverPath),
      sourceUrl: sourceUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceUrl),
    );
  }

  factory Playlist.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Playlist(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      coverPath: serializer.fromJson<String?>(json['coverPath']),
      sourceUrl: serializer.fromJson<String?>(json['sourceUrl']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'coverPath': serializer.toJson<String?>(coverPath),
      'sourceUrl': serializer.toJson<String?>(sourceUrl),
    };
  }

  Playlist copyWith({
    int? id,
    String? name,
    int? createdAtMs,
    Value<String?> coverPath = const Value.absent(),
    Value<String?> sourceUrl = const Value.absent(),
  }) => Playlist(
    id: id ?? this.id,
    name: name ?? this.name,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    coverPath: coverPath.present ? coverPath.value : this.coverPath,
    sourceUrl: sourceUrl.present ? sourceUrl.value : this.sourceUrl,
  );
  Playlist copyWithCompanion(PlaylistsCompanion data) {
    return Playlist(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      coverPath: data.coverPath.present ? data.coverPath.value : this.coverPath,
      sourceUrl: data.sourceUrl.present ? data.sourceUrl.value : this.sourceUrl,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Playlist(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceUrl: $sourceUrl')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, createdAtMs, coverPath, sourceUrl);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Playlist &&
          other.id == this.id &&
          other.name == this.name &&
          other.createdAtMs == this.createdAtMs &&
          other.coverPath == this.coverPath &&
          other.sourceUrl == this.sourceUrl);
}

class PlaylistsCompanion extends UpdateCompanion<Playlist> {
  final Value<int> id;
  final Value<String> name;
  final Value<int> createdAtMs;
  final Value<String?> coverPath;
  final Value<String?> sourceUrl;
  const PlaylistsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceUrl = const Value.absent(),
  });
  PlaylistsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.createdAtMs = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceUrl = const Value.absent(),
  }) : name = Value(name);
  static Insertable<Playlist> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<int>? createdAtMs,
    Expression<String>? coverPath,
    Expression<String>? sourceUrl,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (coverPath != null) 'cover_path': coverPath,
      if (sourceUrl != null) 'source_url': sourceUrl,
    });
  }

  PlaylistsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<int>? createdAtMs,
    Value<String?>? coverPath,
    Value<String?>? sourceUrl,
  }) {
    return PlaylistsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      coverPath: coverPath ?? this.coverPath,
      sourceUrl: sourceUrl ?? this.sourceUrl,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (coverPath.present) {
      map['cover_path'] = Variable<String>(coverPath.value);
    }
    if (sourceUrl.present) {
      map['source_url'] = Variable<String>(sourceUrl.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceUrl: $sourceUrl')
          ..write(')'))
        .toString();
  }
}

class $PlaylistEntriesTable extends PlaylistEntries
    with TableInfo<$PlaylistEntriesTable, PlaylistEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _playlistIdMeta = const VerificationMeta(
    'playlistId',
  );
  @override
  late final GeneratedColumn<int> playlistId = GeneratedColumn<int>(
    'playlist_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<int> trackId = GeneratedColumn<int>(
    'track_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _videoIdMeta = const VerificationMeta(
    'videoId',
  );
  @override
  late final GeneratedColumn<String> videoId = GeneratedColumn<String>(
    'video_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _uploaderMeta = const VerificationMeta(
    'uploader',
  );
  @override
  late final GeneratedColumn<String> uploader = GeneratedColumn<String>(
    'uploader',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _thumbnailUrlMeta = const VerificationMeta(
    'thumbnailUrl',
  );
  @override
  late final GeneratedColumn<String> thumbnailUrl = GeneratedColumn<String>(
    'thumbnail_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    playlistId,
    position,
    sourceKey,
    trackId,
    videoId,
    title,
    uploader,
    durationMs,
    thumbnailUrl,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlist_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('playlist_id')) {
      context.handle(
        _playlistIdMeta,
        playlistId.isAcceptableOrUnknown(data['playlist_id']!, _playlistIdMeta),
      );
    } else if (isInserting) {
      context.missing(_playlistIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    }
    if (data.containsKey('video_id')) {
      context.handle(
        _videoIdMeta,
        videoId.isAcceptableOrUnknown(data['video_id']!, _videoIdMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('uploader')) {
      context.handle(
        _uploaderMeta,
        uploader.isAcceptableOrUnknown(data['uploader']!, _uploaderMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('thumbnail_url')) {
      context.handle(
        _thumbnailUrlMeta,
        thumbnailUrl.isAcceptableOrUnknown(
          data['thumbnail_url']!,
          _thumbnailUrlMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {playlistId, sourceKey},
  ];
  @override
  PlaylistEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      playlistId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}playlist_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      ),
      videoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}video_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      uploader: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uploader'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      thumbnailUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thumbnail_url'],
      ),
    );
  }

  @override
  $PlaylistEntriesTable createAlias(String alias) {
    return $PlaylistEntriesTable(attachedDatabase, alias);
  }
}

class PlaylistEntryRow extends DataClass
    implements Insertable<PlaylistEntryRow> {
  final int id;
  final int playlistId;
  final int position;

  /// Stable identity inside the playlist: `local:<trackId>` or
  /// `youtube:<videoId>`. Adding the same source twice is a no-op.
  final String sourceKey;
  final int? trackId;
  final String? videoId;

  /// Cached online metadata. Local rows leave these at their defaults and the
  /// reader takes title/artist/duration from the joined `tracks` row instead.
  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;
  const PlaylistEntryRow({
    required this.id,
    required this.playlistId,
    required this.position,
    required this.sourceKey,
    this.trackId,
    this.videoId,
    required this.title,
    required this.uploader,
    required this.durationMs,
    this.thumbnailUrl,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['playlist_id'] = Variable<int>(playlistId);
    map['position'] = Variable<int>(position);
    map['source_key'] = Variable<String>(sourceKey);
    if (!nullToAbsent || trackId != null) {
      map['track_id'] = Variable<int>(trackId);
    }
    if (!nullToAbsent || videoId != null) {
      map['video_id'] = Variable<String>(videoId);
    }
    map['title'] = Variable<String>(title);
    map['uploader'] = Variable<String>(uploader);
    map['duration_ms'] = Variable<int>(durationMs);
    if (!nullToAbsent || thumbnailUrl != null) {
      map['thumbnail_url'] = Variable<String>(thumbnailUrl);
    }
    return map;
  }

  PlaylistEntriesCompanion toCompanion(bool nullToAbsent) {
    return PlaylistEntriesCompanion(
      id: Value(id),
      playlistId: Value(playlistId),
      position: Value(position),
      sourceKey: Value(sourceKey),
      trackId: trackId == null && nullToAbsent
          ? const Value.absent()
          : Value(trackId),
      videoId: videoId == null && nullToAbsent
          ? const Value.absent()
          : Value(videoId),
      title: Value(title),
      uploader: Value(uploader),
      durationMs: Value(durationMs),
      thumbnailUrl: thumbnailUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbnailUrl),
    );
  }

  factory PlaylistEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistEntryRow(
      id: serializer.fromJson<int>(json['id']),
      playlistId: serializer.fromJson<int>(json['playlistId']),
      position: serializer.fromJson<int>(json['position']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      trackId: serializer.fromJson<int?>(json['trackId']),
      videoId: serializer.fromJson<String?>(json['videoId']),
      title: serializer.fromJson<String>(json['title']),
      uploader: serializer.fromJson<String>(json['uploader']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      thumbnailUrl: serializer.fromJson<String?>(json['thumbnailUrl']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'playlistId': serializer.toJson<int>(playlistId),
      'position': serializer.toJson<int>(position),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'trackId': serializer.toJson<int?>(trackId),
      'videoId': serializer.toJson<String?>(videoId),
      'title': serializer.toJson<String>(title),
      'uploader': serializer.toJson<String>(uploader),
      'durationMs': serializer.toJson<int>(durationMs),
      'thumbnailUrl': serializer.toJson<String?>(thumbnailUrl),
    };
  }

  PlaylistEntryRow copyWith({
    int? id,
    int? playlistId,
    int? position,
    String? sourceKey,
    Value<int?> trackId = const Value.absent(),
    Value<String?> videoId = const Value.absent(),
    String? title,
    String? uploader,
    int? durationMs,
    Value<String?> thumbnailUrl = const Value.absent(),
  }) => PlaylistEntryRow(
    id: id ?? this.id,
    playlistId: playlistId ?? this.playlistId,
    position: position ?? this.position,
    sourceKey: sourceKey ?? this.sourceKey,
    trackId: trackId.present ? trackId.value : this.trackId,
    videoId: videoId.present ? videoId.value : this.videoId,
    title: title ?? this.title,
    uploader: uploader ?? this.uploader,
    durationMs: durationMs ?? this.durationMs,
    thumbnailUrl: thumbnailUrl.present ? thumbnailUrl.value : this.thumbnailUrl,
  );
  PlaylistEntryRow copyWithCompanion(PlaylistEntriesCompanion data) {
    return PlaylistEntryRow(
      id: data.id.present ? data.id.value : this.id,
      playlistId: data.playlistId.present
          ? data.playlistId.value
          : this.playlistId,
      position: data.position.present ? data.position.value : this.position,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      videoId: data.videoId.present ? data.videoId.value : this.videoId,
      title: data.title.present ? data.title.value : this.title,
      uploader: data.uploader.present ? data.uploader.value : this.uploader,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      thumbnailUrl: data.thumbnailUrl.present
          ? data.thumbnailUrl.value
          : this.thumbnailUrl,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistEntryRow(')
          ..write('id: $id, ')
          ..write('playlistId: $playlistId, ')
          ..write('position: $position, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('trackId: $trackId, ')
          ..write('videoId: $videoId, ')
          ..write('title: $title, ')
          ..write('uploader: $uploader, ')
          ..write('durationMs: $durationMs, ')
          ..write('thumbnailUrl: $thumbnailUrl')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    playlistId,
    position,
    sourceKey,
    trackId,
    videoId,
    title,
    uploader,
    durationMs,
    thumbnailUrl,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistEntryRow &&
          other.id == this.id &&
          other.playlistId == this.playlistId &&
          other.position == this.position &&
          other.sourceKey == this.sourceKey &&
          other.trackId == this.trackId &&
          other.videoId == this.videoId &&
          other.title == this.title &&
          other.uploader == this.uploader &&
          other.durationMs == this.durationMs &&
          other.thumbnailUrl == this.thumbnailUrl);
}

class PlaylistEntriesCompanion extends UpdateCompanion<PlaylistEntryRow> {
  final Value<int> id;
  final Value<int> playlistId;
  final Value<int> position;
  final Value<String> sourceKey;
  final Value<int?> trackId;
  final Value<String?> videoId;
  final Value<String> title;
  final Value<String> uploader;
  final Value<int> durationMs;
  final Value<String?> thumbnailUrl;
  const PlaylistEntriesCompanion({
    this.id = const Value.absent(),
    this.playlistId = const Value.absent(),
    this.position = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.trackId = const Value.absent(),
    this.videoId = const Value.absent(),
    this.title = const Value.absent(),
    this.uploader = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.thumbnailUrl = const Value.absent(),
  });
  PlaylistEntriesCompanion.insert({
    this.id = const Value.absent(),
    required int playlistId,
    this.position = const Value.absent(),
    required String sourceKey,
    this.trackId = const Value.absent(),
    this.videoId = const Value.absent(),
    this.title = const Value.absent(),
    this.uploader = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.thumbnailUrl = const Value.absent(),
  }) : playlistId = Value(playlistId),
       sourceKey = Value(sourceKey);
  static Insertable<PlaylistEntryRow> custom({
    Expression<int>? id,
    Expression<int>? playlistId,
    Expression<int>? position,
    Expression<String>? sourceKey,
    Expression<int>? trackId,
    Expression<String>? videoId,
    Expression<String>? title,
    Expression<String>? uploader,
    Expression<int>? durationMs,
    Expression<String>? thumbnailUrl,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (playlistId != null) 'playlist_id': playlistId,
      if (position != null) 'position': position,
      if (sourceKey != null) 'source_key': sourceKey,
      if (trackId != null) 'track_id': trackId,
      if (videoId != null) 'video_id': videoId,
      if (title != null) 'title': title,
      if (uploader != null) 'uploader': uploader,
      if (durationMs != null) 'duration_ms': durationMs,
      if (thumbnailUrl != null) 'thumbnail_url': thumbnailUrl,
    });
  }

  PlaylistEntriesCompanion copyWith({
    Value<int>? id,
    Value<int>? playlistId,
    Value<int>? position,
    Value<String>? sourceKey,
    Value<int?>? trackId,
    Value<String?>? videoId,
    Value<String>? title,
    Value<String>? uploader,
    Value<int>? durationMs,
    Value<String?>? thumbnailUrl,
  }) {
    return PlaylistEntriesCompanion(
      id: id ?? this.id,
      playlistId: playlistId ?? this.playlistId,
      position: position ?? this.position,
      sourceKey: sourceKey ?? this.sourceKey,
      trackId: trackId ?? this.trackId,
      videoId: videoId ?? this.videoId,
      title: title ?? this.title,
      uploader: uploader ?? this.uploader,
      durationMs: durationMs ?? this.durationMs,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (playlistId.present) {
      map['playlist_id'] = Variable<int>(playlistId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<int>(trackId.value);
    }
    if (videoId.present) {
      map['video_id'] = Variable<String>(videoId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (uploader.present) {
      map['uploader'] = Variable<String>(uploader.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (thumbnailUrl.present) {
      map['thumbnail_url'] = Variable<String>(thumbnailUrl.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistEntriesCompanion(')
          ..write('id: $id, ')
          ..write('playlistId: $playlistId, ')
          ..write('position: $position, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('trackId: $trackId, ')
          ..write('videoId: $videoId, ')
          ..write('title: $title, ')
          ..write('uploader: $uploader, ')
          ..write('durationMs: $durationMs, ')
          ..write('thumbnailUrl: $thumbnailUrl')
          ..write(')'))
        .toString();
  }
}

class $TrackLyricsTable extends TrackLyrics
    with TableInfo<$TrackLyricsTable, TrackLyric> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrackLyricsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<int> trackId = GeneratedColumn<int>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('local'),
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [trackId, content, source, updatedAtMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'lyrics';
  @override
  VerificationContext validateIntegrity(
    Insertable<TrackLyric> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {trackId};
  @override
  TrackLyric map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrackLyric(
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $TrackLyricsTable createAlias(String alias) {
    return $TrackLyricsTable(attachedDatabase, alias);
  }
}

class TrackLyric extends DataClass implements Insertable<TrackLyric> {
  final int trackId;
  final String content;

  /// `legacy` (imported old `<trackId>.lrc`), an online provider name, or `user`.
  final String source;
  final int updatedAtMs;
  const TrackLyric({
    required this.trackId,
    required this.content,
    required this.source,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['track_id'] = Variable<int>(trackId);
    map['content'] = Variable<String>(content);
    map['source'] = Variable<String>(source);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  TrackLyricsCompanion toCompanion(bool nullToAbsent) {
    return TrackLyricsCompanion(
      trackId: Value(trackId),
      content: Value(content),
      source: Value(source),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory TrackLyric.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrackLyric(
      trackId: serializer.fromJson<int>(json['trackId']),
      content: serializer.fromJson<String>(json['content']),
      source: serializer.fromJson<String>(json['source']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<int>(trackId),
      'content': serializer.toJson<String>(content),
      'source': serializer.toJson<String>(source),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  TrackLyric copyWith({
    int? trackId,
    String? content,
    String? source,
    int? updatedAtMs,
  }) => TrackLyric(
    trackId: trackId ?? this.trackId,
    content: content ?? this.content,
    source: source ?? this.source,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  TrackLyric copyWithCompanion(TrackLyricsCompanion data) {
    return TrackLyric(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      content: data.content.present ? data.content.value : this.content,
      source: data.source.present ? data.source.value : this.source,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackLyric(')
          ..write('trackId: $trackId, ')
          ..write('content: $content, ')
          ..write('source: $source, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(trackId, content, source, updatedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackLyric &&
          other.trackId == this.trackId &&
          other.content == this.content &&
          other.source == this.source &&
          other.updatedAtMs == this.updatedAtMs);
}

class TrackLyricsCompanion extends UpdateCompanion<TrackLyric> {
  final Value<int> trackId;
  final Value<String> content;
  final Value<String> source;
  final Value<int> updatedAtMs;
  const TrackLyricsCompanion({
    this.trackId = const Value.absent(),
    this.content = const Value.absent(),
    this.source = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
  });
  TrackLyricsCompanion.insert({
    this.trackId = const Value.absent(),
    required String content,
    this.source = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
  }) : content = Value(content);
  static Insertable<TrackLyric> custom({
    Expression<int>? trackId,
    Expression<String>? content,
    Expression<String>? source,
    Expression<int>? updatedAtMs,
  }) {
    return RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (content != null) 'content': content,
      if (source != null) 'source': source,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
    });
  }

  TrackLyricsCompanion copyWith({
    Value<int>? trackId,
    Value<String>? content,
    Value<String>? source,
    Value<int>? updatedAtMs,
  }) {
    return TrackLyricsCompanion(
      trackId: trackId ?? this.trackId,
      content: content ?? this.content,
      source: source ?? this.source,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (trackId.present) {
      map['track_id'] = Variable<int>(trackId.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrackLyricsCompanion(')
          ..write('trackId: $trackId, ')
          ..write('content: $content, ')
          ..write('source: $source, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }
}

class $ResumePositionsTable extends ResumePositions
    with TableInfo<$ResumePositionsTable, ResumePosition> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ResumePositionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<int> trackId = GeneratedColumn<int>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [trackId, positionMs, updatedAtMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'resume_positions';
  @override
  VerificationContext validateIntegrity(
    Insertable<ResumePosition> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMsMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {trackId};
  @override
  ResumePosition map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ResumePosition(
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $ResumePositionsTable createAlias(String alias) {
    return $ResumePositionsTable(attachedDatabase, alias);
  }
}

class ResumePosition extends DataClass implements Insertable<ResumePosition> {
  final int trackId;
  final int positionMs;

  /// Epoch ms of the last checkpoint — Continue listening's "newest" order.
  final int updatedAtMs;
  const ResumePosition({
    required this.trackId,
    required this.positionMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['track_id'] = Variable<int>(trackId);
    map['position_ms'] = Variable<int>(positionMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  ResumePositionsCompanion toCompanion(bool nullToAbsent) {
    return ResumePositionsCompanion(
      trackId: Value(trackId),
      positionMs: Value(positionMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory ResumePosition.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ResumePosition(
      trackId: serializer.fromJson<int>(json['trackId']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<int>(trackId),
      'positionMs': serializer.toJson<int>(positionMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  ResumePosition copyWith({int? trackId, int? positionMs, int? updatedAtMs}) =>
      ResumePosition(
        trackId: trackId ?? this.trackId,
        positionMs: positionMs ?? this.positionMs,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );
  ResumePosition copyWithCompanion(ResumePositionsCompanion data) {
    return ResumePosition(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ResumePosition(')
          ..write('trackId: $trackId, ')
          ..write('positionMs: $positionMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(trackId, positionMs, updatedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ResumePosition &&
          other.trackId == this.trackId &&
          other.positionMs == this.positionMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class ResumePositionsCompanion extends UpdateCompanion<ResumePosition> {
  final Value<int> trackId;
  final Value<int> positionMs;
  final Value<int> updatedAtMs;
  const ResumePositionsCompanion({
    this.trackId = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
  });
  ResumePositionsCompanion.insert({
    this.trackId = const Value.absent(),
    required int positionMs,
    this.updatedAtMs = const Value.absent(),
  }) : positionMs = Value(positionMs);
  static Insertable<ResumePosition> custom({
    Expression<int>? trackId,
    Expression<int>? positionMs,
    Expression<int>? updatedAtMs,
  }) {
    return RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (positionMs != null) 'position_ms': positionMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
    });
  }

  ResumePositionsCompanion copyWith({
    Value<int>? trackId,
    Value<int>? positionMs,
    Value<int>? updatedAtMs,
  }) {
    return ResumePositionsCompanion(
      trackId: trackId ?? this.trackId,
      positionMs: positionMs ?? this.positionMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (trackId.present) {
      map['track_id'] = Variable<int>(trackId.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ResumePositionsCompanion(')
          ..write('trackId: $trackId, ')
          ..write('positionMs: $positionMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }
}

class $RecognitionsTable extends Recognitions
    with TableInfo<$RecognitionsTable, Recognition> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecognitionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _shazamKeyMeta = const VerificationMeta(
    'shazamKey',
  );
  @override
  late final GeneratedColumn<String> shazamKey = GeneratedColumn<String>(
    'shazam_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistMeta = const VerificationMeta('artist');
  @override
  late final GeneratedColumn<String> artist = GeneratedColumn<String>(
    'artist',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _albumMeta = const VerificationMeta('album');
  @override
  late final GeneratedColumn<String> album = GeneratedColumn<String>(
    'album',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _artworkUrlMeta = const VerificationMeta(
    'artworkUrl',
  );
  @override
  late final GeneratedColumn<String> artworkUrl = GeneratedColumn<String>(
    'artwork_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scoreMeta = const VerificationMeta('score');
  @override
  late final GeneratedColumn<double> score = GeneratedColumn<double>(
    'score',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.0),
  );
  static const VerificationMeta _matchedTrackIdMeta = const VerificationMeta(
    'matchedTrackId',
  );
  @override
  late final GeneratedColumn<int> matchedTrackId = GeneratedColumn<int>(
    'matched_track_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deviceLabelMeta = const VerificationMeta(
    'deviceLabel',
  );
  @override
  late final GeneratedColumn<String> deviceLabel = GeneratedColumn<String>(
    'device_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _clipMsMeta = const VerificationMeta('clipMs');
  @override
  late final GeneratedColumn<int> clipMs = GeneratedColumn<int>(
    'clip_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    shazamKey,
    title,
    artist,
    album,
    artworkUrl,
    score,
    matchedTrackId,
    deviceLabel,
    clipMs,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recognitions';
  @override
  VerificationContext validateIntegrity(
    Insertable<Recognition> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('shazam_key')) {
      context.handle(
        _shazamKeyMeta,
        shazamKey.isAcceptableOrUnknown(data['shazam_key']!, _shazamKeyMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist')) {
      context.handle(
        _artistMeta,
        artist.isAcceptableOrUnknown(data['artist']!, _artistMeta),
      );
    }
    if (data.containsKey('album')) {
      context.handle(
        _albumMeta,
        album.isAcceptableOrUnknown(data['album']!, _albumMeta),
      );
    }
    if (data.containsKey('artwork_url')) {
      context.handle(
        _artworkUrlMeta,
        artworkUrl.isAcceptableOrUnknown(data['artwork_url']!, _artworkUrlMeta),
      );
    }
    if (data.containsKey('score')) {
      context.handle(
        _scoreMeta,
        score.isAcceptableOrUnknown(data['score']!, _scoreMeta),
      );
    }
    if (data.containsKey('matched_track_id')) {
      context.handle(
        _matchedTrackIdMeta,
        matchedTrackId.isAcceptableOrUnknown(
          data['matched_track_id']!,
          _matchedTrackIdMeta,
        ),
      );
    }
    if (data.containsKey('device_label')) {
      context.handle(
        _deviceLabelMeta,
        deviceLabel.isAcceptableOrUnknown(
          data['device_label']!,
          _deviceLabelMeta,
        ),
      );
    }
    if (data.containsKey('clip_ms')) {
      context.handle(
        _clipMsMeta,
        clipMs.isAcceptableOrUnknown(data['clip_ms']!, _clipMsMeta),
      );
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Recognition map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Recognition(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      shazamKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}shazam_key'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist'],
      )!,
      album: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album'],
      )!,
      artworkUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artwork_url'],
      ),
      score: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}score'],
      )!,
      matchedTrackId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}matched_track_id'],
      ),
      deviceLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_label'],
      )!,
      clipMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}clip_ms'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $RecognitionsTable createAlias(String alias) {
    return $RecognitionsTable(attachedDatabase, alias);
  }
}

class Recognition extends DataClass implements Insertable<Recognition> {
  final int id;
  final String shazamKey;
  final String title;
  final String artist;
  final String album;
  final String? artworkUrl;
  final double score;
  final int? matchedTrackId;
  final String deviceLabel;
  final int clipMs;
  final int createdAtMs;
  const Recognition({
    required this.id,
    required this.shazamKey,
    required this.title,
    required this.artist,
    required this.album,
    this.artworkUrl,
    required this.score,
    this.matchedTrackId,
    required this.deviceLabel,
    required this.clipMs,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['shazam_key'] = Variable<String>(shazamKey);
    map['title'] = Variable<String>(title);
    map['artist'] = Variable<String>(artist);
    map['album'] = Variable<String>(album);
    if (!nullToAbsent || artworkUrl != null) {
      map['artwork_url'] = Variable<String>(artworkUrl);
    }
    map['score'] = Variable<double>(score);
    if (!nullToAbsent || matchedTrackId != null) {
      map['matched_track_id'] = Variable<int>(matchedTrackId);
    }
    map['device_label'] = Variable<String>(deviceLabel);
    map['clip_ms'] = Variable<int>(clipMs);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  RecognitionsCompanion toCompanion(bool nullToAbsent) {
    return RecognitionsCompanion(
      id: Value(id),
      shazamKey: Value(shazamKey),
      title: Value(title),
      artist: Value(artist),
      album: Value(album),
      artworkUrl: artworkUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(artworkUrl),
      score: Value(score),
      matchedTrackId: matchedTrackId == null && nullToAbsent
          ? const Value.absent()
          : Value(matchedTrackId),
      deviceLabel: Value(deviceLabel),
      clipMs: Value(clipMs),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory Recognition.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Recognition(
      id: serializer.fromJson<int>(json['id']),
      shazamKey: serializer.fromJson<String>(json['shazamKey']),
      title: serializer.fromJson<String>(json['title']),
      artist: serializer.fromJson<String>(json['artist']),
      album: serializer.fromJson<String>(json['album']),
      artworkUrl: serializer.fromJson<String?>(json['artworkUrl']),
      score: serializer.fromJson<double>(json['score']),
      matchedTrackId: serializer.fromJson<int?>(json['matchedTrackId']),
      deviceLabel: serializer.fromJson<String>(json['deviceLabel']),
      clipMs: serializer.fromJson<int>(json['clipMs']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'shazamKey': serializer.toJson<String>(shazamKey),
      'title': serializer.toJson<String>(title),
      'artist': serializer.toJson<String>(artist),
      'album': serializer.toJson<String>(album),
      'artworkUrl': serializer.toJson<String?>(artworkUrl),
      'score': serializer.toJson<double>(score),
      'matchedTrackId': serializer.toJson<int?>(matchedTrackId),
      'deviceLabel': serializer.toJson<String>(deviceLabel),
      'clipMs': serializer.toJson<int>(clipMs),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  Recognition copyWith({
    int? id,
    String? shazamKey,
    String? title,
    String? artist,
    String? album,
    Value<String?> artworkUrl = const Value.absent(),
    double? score,
    Value<int?> matchedTrackId = const Value.absent(),
    String? deviceLabel,
    int? clipMs,
    int? createdAtMs,
  }) => Recognition(
    id: id ?? this.id,
    shazamKey: shazamKey ?? this.shazamKey,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    album: album ?? this.album,
    artworkUrl: artworkUrl.present ? artworkUrl.value : this.artworkUrl,
    score: score ?? this.score,
    matchedTrackId: matchedTrackId.present
        ? matchedTrackId.value
        : this.matchedTrackId,
    deviceLabel: deviceLabel ?? this.deviceLabel,
    clipMs: clipMs ?? this.clipMs,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  Recognition copyWithCompanion(RecognitionsCompanion data) {
    return Recognition(
      id: data.id.present ? data.id.value : this.id,
      shazamKey: data.shazamKey.present ? data.shazamKey.value : this.shazamKey,
      title: data.title.present ? data.title.value : this.title,
      artist: data.artist.present ? data.artist.value : this.artist,
      album: data.album.present ? data.album.value : this.album,
      artworkUrl: data.artworkUrl.present
          ? data.artworkUrl.value
          : this.artworkUrl,
      score: data.score.present ? data.score.value : this.score,
      matchedTrackId: data.matchedTrackId.present
          ? data.matchedTrackId.value
          : this.matchedTrackId,
      deviceLabel: data.deviceLabel.present
          ? data.deviceLabel.value
          : this.deviceLabel,
      clipMs: data.clipMs.present ? data.clipMs.value : this.clipMs,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Recognition(')
          ..write('id: $id, ')
          ..write('shazamKey: $shazamKey, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('score: $score, ')
          ..write('matchedTrackId: $matchedTrackId, ')
          ..write('deviceLabel: $deviceLabel, ')
          ..write('clipMs: $clipMs, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    shazamKey,
    title,
    artist,
    album,
    artworkUrl,
    score,
    matchedTrackId,
    deviceLabel,
    clipMs,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Recognition &&
          other.id == this.id &&
          other.shazamKey == this.shazamKey &&
          other.title == this.title &&
          other.artist == this.artist &&
          other.album == this.album &&
          other.artworkUrl == this.artworkUrl &&
          other.score == this.score &&
          other.matchedTrackId == this.matchedTrackId &&
          other.deviceLabel == this.deviceLabel &&
          other.clipMs == this.clipMs &&
          other.createdAtMs == this.createdAtMs);
}

class RecognitionsCompanion extends UpdateCompanion<Recognition> {
  final Value<int> id;
  final Value<String> shazamKey;
  final Value<String> title;
  final Value<String> artist;
  final Value<String> album;
  final Value<String?> artworkUrl;
  final Value<double> score;
  final Value<int?> matchedTrackId;
  final Value<String> deviceLabel;
  final Value<int> clipMs;
  final Value<int> createdAtMs;
  const RecognitionsCompanion({
    this.id = const Value.absent(),
    this.shazamKey = const Value.absent(),
    this.title = const Value.absent(),
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.score = const Value.absent(),
    this.matchedTrackId = const Value.absent(),
    this.deviceLabel = const Value.absent(),
    this.clipMs = const Value.absent(),
    this.createdAtMs = const Value.absent(),
  });
  RecognitionsCompanion.insert({
    this.id = const Value.absent(),
    this.shazamKey = const Value.absent(),
    required String title,
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.artworkUrl = const Value.absent(),
    this.score = const Value.absent(),
    this.matchedTrackId = const Value.absent(),
    this.deviceLabel = const Value.absent(),
    this.clipMs = const Value.absent(),
    required int createdAtMs,
  }) : title = Value(title),
       createdAtMs = Value(createdAtMs);
  static Insertable<Recognition> custom({
    Expression<int>? id,
    Expression<String>? shazamKey,
    Expression<String>? title,
    Expression<String>? artist,
    Expression<String>? album,
    Expression<String>? artworkUrl,
    Expression<double>? score,
    Expression<int>? matchedTrackId,
    Expression<String>? deviceLabel,
    Expression<int>? clipMs,
    Expression<int>? createdAtMs,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (shazamKey != null) 'shazam_key': shazamKey,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (album != null) 'album': album,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (score != null) 'score': score,
      if (matchedTrackId != null) 'matched_track_id': matchedTrackId,
      if (deviceLabel != null) 'device_label': deviceLabel,
      if (clipMs != null) 'clip_ms': clipMs,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
    });
  }

  RecognitionsCompanion copyWith({
    Value<int>? id,
    Value<String>? shazamKey,
    Value<String>? title,
    Value<String>? artist,
    Value<String>? album,
    Value<String?>? artworkUrl,
    Value<double>? score,
    Value<int?>? matchedTrackId,
    Value<String>? deviceLabel,
    Value<int>? clipMs,
    Value<int>? createdAtMs,
  }) {
    return RecognitionsCompanion(
      id: id ?? this.id,
      shazamKey: shazamKey ?? this.shazamKey,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      score: score ?? this.score,
      matchedTrackId: matchedTrackId ?? this.matchedTrackId,
      deviceLabel: deviceLabel ?? this.deviceLabel,
      clipMs: clipMs ?? this.clipMs,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (shazamKey.present) {
      map['shazam_key'] = Variable<String>(shazamKey.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artist.present) {
      map['artist'] = Variable<String>(artist.value);
    }
    if (album.present) {
      map['album'] = Variable<String>(album.value);
    }
    if (artworkUrl.present) {
      map['artwork_url'] = Variable<String>(artworkUrl.value);
    }
    if (score.present) {
      map['score'] = Variable<double>(score.value);
    }
    if (matchedTrackId.present) {
      map['matched_track_id'] = Variable<int>(matchedTrackId.value);
    }
    if (deviceLabel.present) {
      map['device_label'] = Variable<String>(deviceLabel.value);
    }
    if (clipMs.present) {
      map['clip_ms'] = Variable<int>(clipMs.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecognitionsCompanion(')
          ..write('id: $id, ')
          ..write('shazamKey: $shazamKey, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('artworkUrl: $artworkUrl, ')
          ..write('score: $score, ')
          ..write('matchedTrackId: $matchedTrackId, ')
          ..write('deviceLabel: $deviceLabel, ')
          ..write('clipMs: $clipMs, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }
}

class $PlayHistoryTable extends PlayHistory
    with TableInfo<$PlayHistoryTable, PlayHistoryData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlayHistoryTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<int> trackId = GeneratedColumn<int>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  );
  static const VerificationMeta _playedAtMsMeta = const VerificationMeta(
    'playedAtMs',
  );
  @override
  late final GeneratedColumn<int> playedAtMs = GeneratedColumn<int>(
    'played_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _listenedMsMeta = const VerificationMeta(
    'listenedMs',
  );
  @override
  late final GeneratedColumn<int> listenedMs = GeneratedColumn<int>(
    'listened_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _ctxKindMeta = const VerificationMeta(
    'ctxKind',
  );
  @override
  late final GeneratedColumn<String> ctxKind = GeneratedColumn<String>(
    'ctx_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _ctxIdMeta = const VerificationMeta('ctxId');
  @override
  late final GeneratedColumn<String> ctxId = GeneratedColumn<String>(
    'ctx_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _ctxTitleMeta = const VerificationMeta(
    'ctxTitle',
  );
  @override
  late final GeneratedColumn<String> ctxTitle = GeneratedColumn<String>(
    'ctx_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _ctxThumbMeta = const VerificationMeta(
    'ctxThumb',
  );
  @override
  late final GeneratedColumn<String> ctxThumb = GeneratedColumn<String>(
    'ctx_thumb',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    trackId,
    playedAtMs,
    listenedMs,
    ctxKind,
    ctxId,
    ctxTitle,
    ctxThumb,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'play_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlayHistoryData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('played_at_ms')) {
      context.handle(
        _playedAtMsMeta,
        playedAtMs.isAcceptableOrUnknown(
          data['played_at_ms']!,
          _playedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_playedAtMsMeta);
    }
    if (data.containsKey('listened_ms')) {
      context.handle(
        _listenedMsMeta,
        listenedMs.isAcceptableOrUnknown(data['listened_ms']!, _listenedMsMeta),
      );
    }
    if (data.containsKey('ctx_kind')) {
      context.handle(
        _ctxKindMeta,
        ctxKind.isAcceptableOrUnknown(data['ctx_kind']!, _ctxKindMeta),
      );
    }
    if (data.containsKey('ctx_id')) {
      context.handle(
        _ctxIdMeta,
        ctxId.isAcceptableOrUnknown(data['ctx_id']!, _ctxIdMeta),
      );
    }
    if (data.containsKey('ctx_title')) {
      context.handle(
        _ctxTitleMeta,
        ctxTitle.isAcceptableOrUnknown(data['ctx_title']!, _ctxTitleMeta),
      );
    }
    if (data.containsKey('ctx_thumb')) {
      context.handle(
        _ctxThumbMeta,
        ctxThumb.isAcceptableOrUnknown(data['ctx_thumb']!, _ctxThumbMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PlayHistoryData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlayHistoryData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      )!,
      playedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}played_at_ms'],
      )!,
      listenedMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}listened_ms'],
      )!,
      ctxKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ctx_kind'],
      )!,
      ctxId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ctx_id'],
      )!,
      ctxTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ctx_title'],
      )!,
      ctxThumb: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ctx_thumb'],
      )!,
    );
  }

  @override
  $PlayHistoryTable createAlias(String alias) {
    return $PlayHistoryTable(attachedDatabase, alias);
  }
}

class PlayHistoryData extends DataClass implements Insertable<PlayHistoryData> {
  final int id;

  /// References `tracks.id`. Cascade on delete.
  final int trackId;

  /// Epoch ms when the track started playing.
  final int playedAtMs;

  /// Milliseconds actually heard before the user stopped/skipped (v7+).
  final int listenedMs;

  /// Context kind where playback started: playlist / album / artist / folder / search / download / online.
  final String ctxKind;

  /// Context identifier (playlist id, album name, artist name, folder path, query, etc.).
  final String ctxId;

  /// Human-readable context title for display.
  final String ctxTitle;

  /// Thumbnail/artwork URL or path for the context.
  final String ctxThumb;
  const PlayHistoryData({
    required this.id,
    required this.trackId,
    required this.playedAtMs,
    required this.listenedMs,
    required this.ctxKind,
    required this.ctxId,
    required this.ctxTitle,
    required this.ctxThumb,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['track_id'] = Variable<int>(trackId);
    map['played_at_ms'] = Variable<int>(playedAtMs);
    map['listened_ms'] = Variable<int>(listenedMs);
    map['ctx_kind'] = Variable<String>(ctxKind);
    map['ctx_id'] = Variable<String>(ctxId);
    map['ctx_title'] = Variable<String>(ctxTitle);
    map['ctx_thumb'] = Variable<String>(ctxThumb);
    return map;
  }

  PlayHistoryCompanion toCompanion(bool nullToAbsent) {
    return PlayHistoryCompanion(
      id: Value(id),
      trackId: Value(trackId),
      playedAtMs: Value(playedAtMs),
      listenedMs: Value(listenedMs),
      ctxKind: Value(ctxKind),
      ctxId: Value(ctxId),
      ctxTitle: Value(ctxTitle),
      ctxThumb: Value(ctxThumb),
    );
  }

  factory PlayHistoryData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlayHistoryData(
      id: serializer.fromJson<int>(json['id']),
      trackId: serializer.fromJson<int>(json['trackId']),
      playedAtMs: serializer.fromJson<int>(json['playedAtMs']),
      listenedMs: serializer.fromJson<int>(json['listenedMs']),
      ctxKind: serializer.fromJson<String>(json['ctxKind']),
      ctxId: serializer.fromJson<String>(json['ctxId']),
      ctxTitle: serializer.fromJson<String>(json['ctxTitle']),
      ctxThumb: serializer.fromJson<String>(json['ctxThumb']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'trackId': serializer.toJson<int>(trackId),
      'playedAtMs': serializer.toJson<int>(playedAtMs),
      'listenedMs': serializer.toJson<int>(listenedMs),
      'ctxKind': serializer.toJson<String>(ctxKind),
      'ctxId': serializer.toJson<String>(ctxId),
      'ctxTitle': serializer.toJson<String>(ctxTitle),
      'ctxThumb': serializer.toJson<String>(ctxThumb),
    };
  }

  PlayHistoryData copyWith({
    int? id,
    int? trackId,
    int? playedAtMs,
    int? listenedMs,
    String? ctxKind,
    String? ctxId,
    String? ctxTitle,
    String? ctxThumb,
  }) => PlayHistoryData(
    id: id ?? this.id,
    trackId: trackId ?? this.trackId,
    playedAtMs: playedAtMs ?? this.playedAtMs,
    listenedMs: listenedMs ?? this.listenedMs,
    ctxKind: ctxKind ?? this.ctxKind,
    ctxId: ctxId ?? this.ctxId,
    ctxTitle: ctxTitle ?? this.ctxTitle,
    ctxThumb: ctxThumb ?? this.ctxThumb,
  );
  PlayHistoryData copyWithCompanion(PlayHistoryCompanion data) {
    return PlayHistoryData(
      id: data.id.present ? data.id.value : this.id,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      playedAtMs: data.playedAtMs.present
          ? data.playedAtMs.value
          : this.playedAtMs,
      listenedMs: data.listenedMs.present
          ? data.listenedMs.value
          : this.listenedMs,
      ctxKind: data.ctxKind.present ? data.ctxKind.value : this.ctxKind,
      ctxId: data.ctxId.present ? data.ctxId.value : this.ctxId,
      ctxTitle: data.ctxTitle.present ? data.ctxTitle.value : this.ctxTitle,
      ctxThumb: data.ctxThumb.present ? data.ctxThumb.value : this.ctxThumb,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlayHistoryData(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('playedAtMs: $playedAtMs, ')
          ..write('listenedMs: $listenedMs, ')
          ..write('ctxKind: $ctxKind, ')
          ..write('ctxId: $ctxId, ')
          ..write('ctxTitle: $ctxTitle, ')
          ..write('ctxThumb: $ctxThumb')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    trackId,
    playedAtMs,
    listenedMs,
    ctxKind,
    ctxId,
    ctxTitle,
    ctxThumb,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayHistoryData &&
          other.id == this.id &&
          other.trackId == this.trackId &&
          other.playedAtMs == this.playedAtMs &&
          other.listenedMs == this.listenedMs &&
          other.ctxKind == this.ctxKind &&
          other.ctxId == this.ctxId &&
          other.ctxTitle == this.ctxTitle &&
          other.ctxThumb == this.ctxThumb);
}

class PlayHistoryCompanion extends UpdateCompanion<PlayHistoryData> {
  final Value<int> id;
  final Value<int> trackId;
  final Value<int> playedAtMs;
  final Value<int> listenedMs;
  final Value<String> ctxKind;
  final Value<String> ctxId;
  final Value<String> ctxTitle;
  final Value<String> ctxThumb;
  const PlayHistoryCompanion({
    this.id = const Value.absent(),
    this.trackId = const Value.absent(),
    this.playedAtMs = const Value.absent(),
    this.listenedMs = const Value.absent(),
    this.ctxKind = const Value.absent(),
    this.ctxId = const Value.absent(),
    this.ctxTitle = const Value.absent(),
    this.ctxThumb = const Value.absent(),
  });
  PlayHistoryCompanion.insert({
    this.id = const Value.absent(),
    required int trackId,
    required int playedAtMs,
    this.listenedMs = const Value.absent(),
    this.ctxKind = const Value.absent(),
    this.ctxId = const Value.absent(),
    this.ctxTitle = const Value.absent(),
    this.ctxThumb = const Value.absent(),
  }) : trackId = Value(trackId),
       playedAtMs = Value(playedAtMs);
  static Insertable<PlayHistoryData> custom({
    Expression<int>? id,
    Expression<int>? trackId,
    Expression<int>? playedAtMs,
    Expression<int>? listenedMs,
    Expression<String>? ctxKind,
    Expression<String>? ctxId,
    Expression<String>? ctxTitle,
    Expression<String>? ctxThumb,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (trackId != null) 'track_id': trackId,
      if (playedAtMs != null) 'played_at_ms': playedAtMs,
      if (listenedMs != null) 'listened_ms': listenedMs,
      if (ctxKind != null) 'ctx_kind': ctxKind,
      if (ctxId != null) 'ctx_id': ctxId,
      if (ctxTitle != null) 'ctx_title': ctxTitle,
      if (ctxThumb != null) 'ctx_thumb': ctxThumb,
    });
  }

  PlayHistoryCompanion copyWith({
    Value<int>? id,
    Value<int>? trackId,
    Value<int>? playedAtMs,
    Value<int>? listenedMs,
    Value<String>? ctxKind,
    Value<String>? ctxId,
    Value<String>? ctxTitle,
    Value<String>? ctxThumb,
  }) {
    return PlayHistoryCompanion(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      playedAtMs: playedAtMs ?? this.playedAtMs,
      listenedMs: listenedMs ?? this.listenedMs,
      ctxKind: ctxKind ?? this.ctxKind,
      ctxId: ctxId ?? this.ctxId,
      ctxTitle: ctxTitle ?? this.ctxTitle,
      ctxThumb: ctxThumb ?? this.ctxThumb,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<int>(trackId.value);
    }
    if (playedAtMs.present) {
      map['played_at_ms'] = Variable<int>(playedAtMs.value);
    }
    if (listenedMs.present) {
      map['listened_ms'] = Variable<int>(listenedMs.value);
    }
    if (ctxKind.present) {
      map['ctx_kind'] = Variable<String>(ctxKind.value);
    }
    if (ctxId.present) {
      map['ctx_id'] = Variable<String>(ctxId.value);
    }
    if (ctxTitle.present) {
      map['ctx_title'] = Variable<String>(ctxTitle.value);
    }
    if (ctxThumb.present) {
      map['ctx_thumb'] = Variable<String>(ctxThumb.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlayHistoryCompanion(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('playedAtMs: $playedAtMs, ')
          ..write('listenedMs: $listenedMs, ')
          ..write('ctxKind: $ctxKind, ')
          ..write('ctxId: $ctxId, ')
          ..write('ctxTitle: $ctxTitle, ')
          ..write('ctxThumb: $ctxThumb')
          ..write(')'))
        .toString();
  }
}

class $FeedbackReportsTable extends FeedbackReports
    with TableInfo<$FeedbackReportsTable, FeedbackReportRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FeedbackReportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta(
    'clientId',
  );
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _detailsMeta = const VerificationMeta(
    'details',
  );
  @override
  late final GeneratedColumn<String> details = GeneratedColumn<String>(
    'details',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contactMeta = const VerificationMeta(
    'contact',
  );
  @override
  late final GeneratedColumn<String> contact = GeneratedColumn<String>(
    'contact',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _appVersionMeta = const VerificationMeta(
    'appVersion',
  );
  @override
  late final GeneratedColumn<String> appVersion = GeneratedColumn<String>(
    'app_version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _buildNumberMeta = const VerificationMeta(
    'buildNumber',
  );
  @override
  late final GeneratedColumn<String> buildNumber = GeneratedColumn<String>(
    'build_number',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _platformMeta = const VerificationMeta(
    'platform',
  );
  @override
  late final GeneratedColumn<String> platform = GeneratedColumn<String>(
    'platform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _imagePathsMeta = const VerificationMeta(
    'imagePaths',
  );
  @override
  late final GeneratedColumn<String> imagePaths = GeneratedColumn<String>(
    'image_paths',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncedAtMsMeta = const VerificationMeta(
    'syncedAtMs',
  );
  @override
  late final GeneratedColumn<int> syncedAtMs = GeneratedColumn<int>(
    'synced_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    clientId,
    kind,
    title,
    details,
    contact,
    appVersion,
    buildNumber,
    platform,
    imagePaths,
    status,
    createdAtMs,
    syncedAtMs,
    lastError,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'feedback_reports';
  @override
  VerificationContext validateIntegrity(
    Insertable<FeedbackReportRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('client_id')) {
      context.handle(
        _clientIdMeta,
        clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta),
      );
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('details')) {
      context.handle(
        _detailsMeta,
        details.isAcceptableOrUnknown(data['details']!, _detailsMeta),
      );
    } else if (isInserting) {
      context.missing(_detailsMeta);
    }
    if (data.containsKey('contact')) {
      context.handle(
        _contactMeta,
        contact.isAcceptableOrUnknown(data['contact']!, _contactMeta),
      );
    }
    if (data.containsKey('app_version')) {
      context.handle(
        _appVersionMeta,
        appVersion.isAcceptableOrUnknown(data['app_version']!, _appVersionMeta),
      );
    }
    if (data.containsKey('build_number')) {
      context.handle(
        _buildNumberMeta,
        buildNumber.isAcceptableOrUnknown(
          data['build_number']!,
          _buildNumberMeta,
        ),
      );
    }
    if (data.containsKey('platform')) {
      context.handle(
        _platformMeta,
        platform.isAcceptableOrUnknown(data['platform']!, _platformMeta),
      );
    }
    if (data.containsKey('image_paths')) {
      context.handle(
        _imagePathsMeta,
        imagePaths.isAcceptableOrUnknown(data['image_paths']!, _imagePathsMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    if (data.containsKey('synced_at_ms')) {
      context.handle(
        _syncedAtMsMeta,
        syncedAtMs.isAcceptableOrUnknown(
          data['synced_at_ms']!,
          _syncedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FeedbackReportRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FeedbackReportRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      clientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      details: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}details'],
      )!,
      contact: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}contact'],
      ),
      appVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}app_version'],
      )!,
      buildNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}build_number'],
      )!,
      platform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}platform'],
      )!,
      imagePaths: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}image_paths'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      syncedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at_ms'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
    );
  }

  @override
  $FeedbackReportsTable createAlias(String alias) {
    return $FeedbackReportsTable(attachedDatabase, alias);
  }
}

class FeedbackReportRow extends DataClass
    implements Insertable<FeedbackReportRow> {
  final int id;
  final String clientId;

  /// `bug` or `feature`.
  final String kind;
  final String title;
  final String details;
  final String? contact;
  final String appVersion;
  final String buildNumber;
  final String platform;

  /// JSON array of app-private image paths copied by the picker.
  final String imagePaths;

  /// `pending` or `synced`.
  final String status;
  final int createdAtMs;
  final int? syncedAtMs;
  final String? lastError;
  const FeedbackReportRow({
    required this.id,
    required this.clientId,
    required this.kind,
    required this.title,
    required this.details,
    this.contact,
    required this.appVersion,
    required this.buildNumber,
    required this.platform,
    required this.imagePaths,
    required this.status,
    required this.createdAtMs,
    this.syncedAtMs,
    this.lastError,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['client_id'] = Variable<String>(clientId);
    map['kind'] = Variable<String>(kind);
    map['title'] = Variable<String>(title);
    map['details'] = Variable<String>(details);
    if (!nullToAbsent || contact != null) {
      map['contact'] = Variable<String>(contact);
    }
    map['app_version'] = Variable<String>(appVersion);
    map['build_number'] = Variable<String>(buildNumber);
    map['platform'] = Variable<String>(platform);
    map['image_paths'] = Variable<String>(imagePaths);
    map['status'] = Variable<String>(status);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    if (!nullToAbsent || syncedAtMs != null) {
      map['synced_at_ms'] = Variable<int>(syncedAtMs);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    return map;
  }

  FeedbackReportsCompanion toCompanion(bool nullToAbsent) {
    return FeedbackReportsCompanion(
      id: Value(id),
      clientId: Value(clientId),
      kind: Value(kind),
      title: Value(title),
      details: Value(details),
      contact: contact == null && nullToAbsent
          ? const Value.absent()
          : Value(contact),
      appVersion: Value(appVersion),
      buildNumber: Value(buildNumber),
      platform: Value(platform),
      imagePaths: Value(imagePaths),
      status: Value(status),
      createdAtMs: Value(createdAtMs),
      syncedAtMs: syncedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAtMs),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
    );
  }

  factory FeedbackReportRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FeedbackReportRow(
      id: serializer.fromJson<int>(json['id']),
      clientId: serializer.fromJson<String>(json['clientId']),
      kind: serializer.fromJson<String>(json['kind']),
      title: serializer.fromJson<String>(json['title']),
      details: serializer.fromJson<String>(json['details']),
      contact: serializer.fromJson<String?>(json['contact']),
      appVersion: serializer.fromJson<String>(json['appVersion']),
      buildNumber: serializer.fromJson<String>(json['buildNumber']),
      platform: serializer.fromJson<String>(json['platform']),
      imagePaths: serializer.fromJson<String>(json['imagePaths']),
      status: serializer.fromJson<String>(json['status']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      syncedAtMs: serializer.fromJson<int?>(json['syncedAtMs']),
      lastError: serializer.fromJson<String?>(json['lastError']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'clientId': serializer.toJson<String>(clientId),
      'kind': serializer.toJson<String>(kind),
      'title': serializer.toJson<String>(title),
      'details': serializer.toJson<String>(details),
      'contact': serializer.toJson<String?>(contact),
      'appVersion': serializer.toJson<String>(appVersion),
      'buildNumber': serializer.toJson<String>(buildNumber),
      'platform': serializer.toJson<String>(platform),
      'imagePaths': serializer.toJson<String>(imagePaths),
      'status': serializer.toJson<String>(status),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'syncedAtMs': serializer.toJson<int?>(syncedAtMs),
      'lastError': serializer.toJson<String?>(lastError),
    };
  }

  FeedbackReportRow copyWith({
    int? id,
    String? clientId,
    String? kind,
    String? title,
    String? details,
    Value<String?> contact = const Value.absent(),
    String? appVersion,
    String? buildNumber,
    String? platform,
    String? imagePaths,
    String? status,
    int? createdAtMs,
    Value<int?> syncedAtMs = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
  }) => FeedbackReportRow(
    id: id ?? this.id,
    clientId: clientId ?? this.clientId,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    details: details ?? this.details,
    contact: contact.present ? contact.value : this.contact,
    appVersion: appVersion ?? this.appVersion,
    buildNumber: buildNumber ?? this.buildNumber,
    platform: platform ?? this.platform,
    imagePaths: imagePaths ?? this.imagePaths,
    status: status ?? this.status,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    syncedAtMs: syncedAtMs.present ? syncedAtMs.value : this.syncedAtMs,
    lastError: lastError.present ? lastError.value : this.lastError,
  );
  FeedbackReportRow copyWithCompanion(FeedbackReportsCompanion data) {
    return FeedbackReportRow(
      id: data.id.present ? data.id.value : this.id,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      details: data.details.present ? data.details.value : this.details,
      contact: data.contact.present ? data.contact.value : this.contact,
      appVersion: data.appVersion.present
          ? data.appVersion.value
          : this.appVersion,
      buildNumber: data.buildNumber.present
          ? data.buildNumber.value
          : this.buildNumber,
      platform: data.platform.present ? data.platform.value : this.platform,
      imagePaths: data.imagePaths.present
          ? data.imagePaths.value
          : this.imagePaths,
      status: data.status.present ? data.status.value : this.status,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      syncedAtMs: data.syncedAtMs.present
          ? data.syncedAtMs.value
          : this.syncedAtMs,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FeedbackReportRow(')
          ..write('id: $id, ')
          ..write('clientId: $clientId, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('details: $details, ')
          ..write('contact: $contact, ')
          ..write('appVersion: $appVersion, ')
          ..write('buildNumber: $buildNumber, ')
          ..write('platform: $platform, ')
          ..write('imagePaths: $imagePaths, ')
          ..write('status: $status, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('syncedAtMs: $syncedAtMs, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    clientId,
    kind,
    title,
    details,
    contact,
    appVersion,
    buildNumber,
    platform,
    imagePaths,
    status,
    createdAtMs,
    syncedAtMs,
    lastError,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FeedbackReportRow &&
          other.id == this.id &&
          other.clientId == this.clientId &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.details == this.details &&
          other.contact == this.contact &&
          other.appVersion == this.appVersion &&
          other.buildNumber == this.buildNumber &&
          other.platform == this.platform &&
          other.imagePaths == this.imagePaths &&
          other.status == this.status &&
          other.createdAtMs == this.createdAtMs &&
          other.syncedAtMs == this.syncedAtMs &&
          other.lastError == this.lastError);
}

class FeedbackReportsCompanion extends UpdateCompanion<FeedbackReportRow> {
  final Value<int> id;
  final Value<String> clientId;
  final Value<String> kind;
  final Value<String> title;
  final Value<String> details;
  final Value<String?> contact;
  final Value<String> appVersion;
  final Value<String> buildNumber;
  final Value<String> platform;
  final Value<String> imagePaths;
  final Value<String> status;
  final Value<int> createdAtMs;
  final Value<int?> syncedAtMs;
  final Value<String?> lastError;
  const FeedbackReportsCompanion({
    this.id = const Value.absent(),
    this.clientId = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.details = const Value.absent(),
    this.contact = const Value.absent(),
    this.appVersion = const Value.absent(),
    this.buildNumber = const Value.absent(),
    this.platform = const Value.absent(),
    this.imagePaths = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.syncedAtMs = const Value.absent(),
    this.lastError = const Value.absent(),
  });
  FeedbackReportsCompanion.insert({
    this.id = const Value.absent(),
    required String clientId,
    required String kind,
    this.title = const Value.absent(),
    required String details,
    this.contact = const Value.absent(),
    this.appVersion = const Value.absent(),
    this.buildNumber = const Value.absent(),
    this.platform = const Value.absent(),
    this.imagePaths = const Value.absent(),
    this.status = const Value.absent(),
    required int createdAtMs,
    this.syncedAtMs = const Value.absent(),
    this.lastError = const Value.absent(),
  }) : clientId = Value(clientId),
       kind = Value(kind),
       details = Value(details),
       createdAtMs = Value(createdAtMs);
  static Insertable<FeedbackReportRow> custom({
    Expression<int>? id,
    Expression<String>? clientId,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<String>? details,
    Expression<String>? contact,
    Expression<String>? appVersion,
    Expression<String>? buildNumber,
    Expression<String>? platform,
    Expression<String>? imagePaths,
    Expression<String>? status,
    Expression<int>? createdAtMs,
    Expression<int>? syncedAtMs,
    Expression<String>? lastError,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientId != null) 'client_id': clientId,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (details != null) 'details': details,
      if (contact != null) 'contact': contact,
      if (appVersion != null) 'app_version': appVersion,
      if (buildNumber != null) 'build_number': buildNumber,
      if (platform != null) 'platform': platform,
      if (imagePaths != null) 'image_paths': imagePaths,
      if (status != null) 'status': status,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (syncedAtMs != null) 'synced_at_ms': syncedAtMs,
      if (lastError != null) 'last_error': lastError,
    });
  }

  FeedbackReportsCompanion copyWith({
    Value<int>? id,
    Value<String>? clientId,
    Value<String>? kind,
    Value<String>? title,
    Value<String>? details,
    Value<String?>? contact,
    Value<String>? appVersion,
    Value<String>? buildNumber,
    Value<String>? platform,
    Value<String>? imagePaths,
    Value<String>? status,
    Value<int>? createdAtMs,
    Value<int?>? syncedAtMs,
    Value<String?>? lastError,
  }) {
    return FeedbackReportsCompanion(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      details: details ?? this.details,
      contact: contact ?? this.contact,
      appVersion: appVersion ?? this.appVersion,
      buildNumber: buildNumber ?? this.buildNumber,
      platform: platform ?? this.platform,
      imagePaths: imagePaths ?? this.imagePaths,
      status: status ?? this.status,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      syncedAtMs: syncedAtMs ?? this.syncedAtMs,
      lastError: lastError ?? this.lastError,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (details.present) {
      map['details'] = Variable<String>(details.value);
    }
    if (contact.present) {
      map['contact'] = Variable<String>(contact.value);
    }
    if (appVersion.present) {
      map['app_version'] = Variable<String>(appVersion.value);
    }
    if (buildNumber.present) {
      map['build_number'] = Variable<String>(buildNumber.value);
    }
    if (platform.present) {
      map['platform'] = Variable<String>(platform.value);
    }
    if (imagePaths.present) {
      map['image_paths'] = Variable<String>(imagePaths.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (syncedAtMs.present) {
      map['synced_at_ms'] = Variable<int>(syncedAtMs.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FeedbackReportsCompanion(')
          ..write('id: $id, ')
          ..write('clientId: $clientId, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('details: $details, ')
          ..write('contact: $contact, ')
          ..write('appVersion: $appVersion, ')
          ..write('buildNumber: $buildNumber, ')
          ..write('platform: $platform, ')
          ..write('imagePaths: $imagePaths, ')
          ..write('status: $status, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('syncedAtMs: $syncedAtMs, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $TracksTable tracks = $TracksTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final $PlaylistsTable playlists = $PlaylistsTable(this);
  late final $PlaylistEntriesTable playlistEntries = $PlaylistEntriesTable(
    this,
  );
  late final $TrackLyricsTable trackLyrics = $TrackLyricsTable(this);
  late final $ResumePositionsTable resumePositions = $ResumePositionsTable(
    this,
  );
  late final $RecognitionsTable recognitions = $RecognitionsTable(this);
  late final $PlayHistoryTable playHistory = $PlayHistoryTable(this);
  late final $FeedbackReportsTable feedbackReports = $FeedbackReportsTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    tracks,
    appSettings,
    playlists,
    playlistEntries,
    trackLyrics,
    resumePositions,
    recognitions,
    playHistory,
    feedbackReports,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('lyrics', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('resume_positions', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('play_history', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$TracksTableCreateCompanionBuilder =
    TracksCompanion Function({
      Value<int> id,
      required String title,
      Value<String> artist,
      Value<String> album,
      Value<int?> albumId,
      Value<String?> albumArtist,
      Value<int> durationMs,
      Value<int?> trackNumber,
      Value<int?> year,
      Value<String?> genre,
      Value<int> sizeBytes,
      Value<int> dateAddedSec,
      Value<int> dateModifiedSec,
      Value<String> mimeType,
      Value<int?> bitrate,
      Value<bool> isVideo,
      Value<String> folderPath,
      Value<String> fileName,
      Value<bool> isHidden,
      Value<bool> isUserHidden,
      Value<int> playCount,
      Value<bool> isFavorite,
      Value<int> favoritedAtMs,
      Value<int> lastPlayedAtMs,
      Value<int> listenedMs,
      Value<bool> isHiddenSuppressed,
      Value<bool> isDeleted,
    });
typedef $$TracksTableUpdateCompanionBuilder =
    TracksCompanion Function({
      Value<int> id,
      Value<String> title,
      Value<String> artist,
      Value<String> album,
      Value<int?> albumId,
      Value<String?> albumArtist,
      Value<int> durationMs,
      Value<int?> trackNumber,
      Value<int?> year,
      Value<String?> genre,
      Value<int> sizeBytes,
      Value<int> dateAddedSec,
      Value<int> dateModifiedSec,
      Value<String> mimeType,
      Value<int?> bitrate,
      Value<bool> isVideo,
      Value<String> folderPath,
      Value<String> fileName,
      Value<bool> isHidden,
      Value<bool> isUserHidden,
      Value<int> playCount,
      Value<bool> isFavorite,
      Value<int> favoritedAtMs,
      Value<int> lastPlayedAtMs,
      Value<int> listenedMs,
      Value<bool> isHiddenSuppressed,
      Value<bool> isDeleted,
    });

final class $$TracksTableReferences
    extends BaseReferences<_$AppDatabase, $TracksTable, Track> {
  $$TracksTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$TrackLyricsTable, List<TrackLyric>>
  _trackLyricsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.trackLyrics,
    aliasName: $_aliasNameGenerator(db.tracks.id, db.trackLyrics.trackId),
  );

  $$TrackLyricsTableProcessedTableManager get trackLyricsRefs {
    final manager = $$TrackLyricsTableTableManager(
      $_db,
      $_db.trackLyrics,
    ).filter((f) => f.trackId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_trackLyricsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ResumePositionsTable, List<ResumePosition>>
  _resumePositionsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.resumePositions,
    aliasName: $_aliasNameGenerator(db.tracks.id, db.resumePositions.trackId),
  );

  $$ResumePositionsTableProcessedTableManager get resumePositionsRefs {
    final manager = $$ResumePositionsTableTableManager(
      $_db,
      $_db.resumePositions,
    ).filter((f) => f.trackId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _resumePositionsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PlayHistoryTable, List<PlayHistoryData>>
  _playHistoryRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.playHistory,
    aliasName: $_aliasNameGenerator(db.tracks.id, db.playHistory.trackId),
  );

  $$PlayHistoryTableProcessedTableManager get playHistoryRefs {
    final manager = $$PlayHistoryTableTableManager(
      $_db,
      $_db.playHistory,
    ).filter((f) => f.trackId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_playHistoryRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$TracksTableFilterComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get albumId => $composableBuilder(
    column: $table.albumId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get genre => $composableBuilder(
    column: $table.genre,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateAddedSec => $composableBuilder(
    column: $table.dateAddedSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateModifiedSec => $composableBuilder(
    column: $table.dateModifiedSec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bitrate => $composableBuilder(
    column: $table.bitrate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isVideo => $composableBuilder(
    column: $table.isVideo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get folderPath => $composableBuilder(
    column: $table.folderPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isHidden => $composableBuilder(
    column: $table.isHidden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isUserHidden => $composableBuilder(
    column: $table.isUserHidden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get playCount => $composableBuilder(
    column: $table.playCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get favoritedAtMs => $composableBuilder(
    column: $table.favoritedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPlayedAtMs => $composableBuilder(
    column: $table.lastPlayedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isHiddenSuppressed => $composableBuilder(
    column: $table.isHiddenSuppressed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> trackLyricsRefs(
    Expression<bool> Function($$TrackLyricsTableFilterComposer f) f,
  ) {
    final $$TrackLyricsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.trackLyrics,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TrackLyricsTableFilterComposer(
            $db: $db,
            $table: $db.trackLyrics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> resumePositionsRefs(
    Expression<bool> Function($$ResumePositionsTableFilterComposer f) f,
  ) {
    final $$ResumePositionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.resumePositions,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ResumePositionsTableFilterComposer(
            $db: $db,
            $table: $db.resumePositions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> playHistoryRefs(
    Expression<bool> Function($$PlayHistoryTableFilterComposer f) f,
  ) {
    final $$PlayHistoryTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playHistory,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayHistoryTableFilterComposer(
            $db: $db,
            $table: $db.playHistory,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TracksTableOrderingComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get albumId => $composableBuilder(
    column: $table.albumId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get genre => $composableBuilder(
    column: $table.genre,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateAddedSec => $composableBuilder(
    column: $table.dateAddedSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateModifiedSec => $composableBuilder(
    column: $table.dateModifiedSec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bitrate => $composableBuilder(
    column: $table.bitrate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isVideo => $composableBuilder(
    column: $table.isVideo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get folderPath => $composableBuilder(
    column: $table.folderPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isHidden => $composableBuilder(
    column: $table.isHidden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isUserHidden => $composableBuilder(
    column: $table.isUserHidden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get playCount => $composableBuilder(
    column: $table.playCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get favoritedAtMs => $composableBuilder(
    column: $table.favoritedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPlayedAtMs => $composableBuilder(
    column: $table.lastPlayedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isHiddenSuppressed => $composableBuilder(
    column: $table.isHiddenSuppressed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TracksTableAnnotationComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artist =>
      $composableBuilder(column: $table.artist, builder: (column) => column);

  GeneratedColumn<String> get album =>
      $composableBuilder(column: $table.album, builder: (column) => column);

  GeneratedColumn<int> get albumId =>
      $composableBuilder(column: $table.albumId, builder: (column) => column);

  GeneratedColumn<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => column,
  );

  GeneratedColumn<int> get year =>
      $composableBuilder(column: $table.year, builder: (column) => column);

  GeneratedColumn<String> get genre =>
      $composableBuilder(column: $table.genre, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<int> get dateAddedSec => $composableBuilder(
    column: $table.dateAddedSec,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dateModifiedSec => $composableBuilder(
    column: $table.dateModifiedSec,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get bitrate =>
      $composableBuilder(column: $table.bitrate, builder: (column) => column);

  GeneratedColumn<bool> get isVideo =>
      $composableBuilder(column: $table.isVideo, builder: (column) => column);

  GeneratedColumn<String> get folderPath => $composableBuilder(
    column: $table.folderPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<bool> get isHidden =>
      $composableBuilder(column: $table.isHidden, builder: (column) => column);

  GeneratedColumn<bool> get isUserHidden => $composableBuilder(
    column: $table.isUserHidden,
    builder: (column) => column,
  );

  GeneratedColumn<int> get playCount =>
      $composableBuilder(column: $table.playCount, builder: (column) => column);

  GeneratedColumn<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => column,
  );

  GeneratedColumn<int> get favoritedAtMs => $composableBuilder(
    column: $table.favoritedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastPlayedAtMs => $composableBuilder(
    column: $table.lastPlayedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isHiddenSuppressed => $composableBuilder(
    column: $table.isHiddenSuppressed,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  Expression<T> trackLyricsRefs<T extends Object>(
    Expression<T> Function($$TrackLyricsTableAnnotationComposer a) f,
  ) {
    final $$TrackLyricsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.trackLyrics,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TrackLyricsTableAnnotationComposer(
            $db: $db,
            $table: $db.trackLyrics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> resumePositionsRefs<T extends Object>(
    Expression<T> Function($$ResumePositionsTableAnnotationComposer a) f,
  ) {
    final $$ResumePositionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.resumePositions,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ResumePositionsTableAnnotationComposer(
            $db: $db,
            $table: $db.resumePositions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> playHistoryRefs<T extends Object>(
    Expression<T> Function($$PlayHistoryTableAnnotationComposer a) f,
  ) {
    final $$PlayHistoryTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playHistory,
      getReferencedColumn: (t) => t.trackId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayHistoryTableAnnotationComposer(
            $db: $db,
            $table: $db.playHistory,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TracksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TracksTable,
          Track,
          $$TracksTableFilterComposer,
          $$TracksTableOrderingComposer,
          $$TracksTableAnnotationComposer,
          $$TracksTableCreateCompanionBuilder,
          $$TracksTableUpdateCompanionBuilder,
          (Track, $$TracksTableReferences),
          Track,
          PrefetchHooks Function({
            bool trackLyricsRefs,
            bool resumePositionsRefs,
            bool playHistoryRefs,
          })
        > {
  $$TracksTableTableManager(_$AppDatabase db, $TracksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TracksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TracksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TracksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> artist = const Value.absent(),
                Value<String> album = const Value.absent(),
                Value<int?> albumId = const Value.absent(),
                Value<String?> albumArtist = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int?> trackNumber = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<String?> genre = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<int> dateAddedSec = const Value.absent(),
                Value<int> dateModifiedSec = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int?> bitrate = const Value.absent(),
                Value<bool> isVideo = const Value.absent(),
                Value<String> folderPath = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<bool> isHidden = const Value.absent(),
                Value<bool> isUserHidden = const Value.absent(),
                Value<int> playCount = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<int> favoritedAtMs = const Value.absent(),
                Value<int> lastPlayedAtMs = const Value.absent(),
                Value<int> listenedMs = const Value.absent(),
                Value<bool> isHiddenSuppressed = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
              }) => TracksCompanion(
                id: id,
                title: title,
                artist: artist,
                album: album,
                albumId: albumId,
                albumArtist: albumArtist,
                durationMs: durationMs,
                trackNumber: trackNumber,
                year: year,
                genre: genre,
                sizeBytes: sizeBytes,
                dateAddedSec: dateAddedSec,
                dateModifiedSec: dateModifiedSec,
                mimeType: mimeType,
                bitrate: bitrate,
                isVideo: isVideo,
                folderPath: folderPath,
                fileName: fileName,
                isHidden: isHidden,
                isUserHidden: isUserHidden,
                playCount: playCount,
                isFavorite: isFavorite,
                favoritedAtMs: favoritedAtMs,
                lastPlayedAtMs: lastPlayedAtMs,
                listenedMs: listenedMs,
                isHiddenSuppressed: isHiddenSuppressed,
                isDeleted: isDeleted,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                Value<String> artist = const Value.absent(),
                Value<String> album = const Value.absent(),
                Value<int?> albumId = const Value.absent(),
                Value<String?> albumArtist = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int?> trackNumber = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<String?> genre = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<int> dateAddedSec = const Value.absent(),
                Value<int> dateModifiedSec = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int?> bitrate = const Value.absent(),
                Value<bool> isVideo = const Value.absent(),
                Value<String> folderPath = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<bool> isHidden = const Value.absent(),
                Value<bool> isUserHidden = const Value.absent(),
                Value<int> playCount = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<int> favoritedAtMs = const Value.absent(),
                Value<int> lastPlayedAtMs = const Value.absent(),
                Value<int> listenedMs = const Value.absent(),
                Value<bool> isHiddenSuppressed = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
              }) => TracksCompanion.insert(
                id: id,
                title: title,
                artist: artist,
                album: album,
                albumId: albumId,
                albumArtist: albumArtist,
                durationMs: durationMs,
                trackNumber: trackNumber,
                year: year,
                genre: genre,
                sizeBytes: sizeBytes,
                dateAddedSec: dateAddedSec,
                dateModifiedSec: dateModifiedSec,
                mimeType: mimeType,
                bitrate: bitrate,
                isVideo: isVideo,
                folderPath: folderPath,
                fileName: fileName,
                isHidden: isHidden,
                isUserHidden: isUserHidden,
                playCount: playCount,
                isFavorite: isFavorite,
                favoritedAtMs: favoritedAtMs,
                lastPlayedAtMs: lastPlayedAtMs,
                listenedMs: listenedMs,
                isHiddenSuppressed: isHiddenSuppressed,
                isDeleted: isDeleted,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) =>
                    (e.readTable(table), $$TracksTableReferences(db, table, e)),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                trackLyricsRefs = false,
                resumePositionsRefs = false,
                playHistoryRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (trackLyricsRefs) db.trackLyrics,
                    if (resumePositionsRefs) db.resumePositions,
                    if (playHistoryRefs) db.playHistory,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (trackLyricsRefs)
                        await $_getPrefetchedData<
                          Track,
                          $TracksTable,
                          TrackLyric
                        >(
                          currentTable: table,
                          referencedTable: $$TracksTableReferences
                              ._trackLyricsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$TracksTableReferences(
                                db,
                                table,
                                p0,
                              ).trackLyricsRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.trackId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (resumePositionsRefs)
                        await $_getPrefetchedData<
                          Track,
                          $TracksTable,
                          ResumePosition
                        >(
                          currentTable: table,
                          referencedTable: $$TracksTableReferences
                              ._resumePositionsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$TracksTableReferences(
                                db,
                                table,
                                p0,
                              ).resumePositionsRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.trackId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (playHistoryRefs)
                        await $_getPrefetchedData<
                          Track,
                          $TracksTable,
                          PlayHistoryData
                        >(
                          currentTable: table,
                          referencedTable: $$TracksTableReferences
                              ._playHistoryRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$TracksTableReferences(
                                db,
                                table,
                                p0,
                              ).playHistoryRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.trackId == item.id,
                              ),
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$TracksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TracksTable,
      Track,
      $$TracksTableFilterComposer,
      $$TracksTableOrderingComposer,
      $$TracksTableAnnotationComposer,
      $$TracksTableCreateCompanionBuilder,
      $$TracksTableUpdateCompanionBuilder,
      (Track, $$TracksTableReferences),
      Track,
      PrefetchHooks Function({
        bool trackLyricsRefs,
        bool resumePositionsRefs,
        bool playHistoryRefs,
      })
    >;
typedef $$AppSettingsTableCreateCompanionBuilder =
    AppSettingsCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$AppSettingsTableUpdateCompanionBuilder =
    AppSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$AppSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AppSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$AppSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AppSettingsTable,
          AppSetting,
          $$AppSettingsTableFilterComposer,
          $$AppSettingsTableOrderingComposer,
          $$AppSettingsTableAnnotationComposer,
          $$AppSettingsTableCreateCompanionBuilder,
          $$AppSettingsTableUpdateCompanionBuilder,
          (
            AppSetting,
            BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
          ),
          AppSetting,
          PrefetchHooks Function()
        > {
  $$AppSettingsTableTableManager(_$AppDatabase db, $AppSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AppSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AppSettingsTable,
      AppSetting,
      $$AppSettingsTableFilterComposer,
      $$AppSettingsTableOrderingComposer,
      $$AppSettingsTableAnnotationComposer,
      $$AppSettingsTableCreateCompanionBuilder,
      $$AppSettingsTableUpdateCompanionBuilder,
      (
        AppSetting,
        BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
      ),
      AppSetting,
      PrefetchHooks Function()
    >;
typedef $$PlaylistsTableCreateCompanionBuilder =
    PlaylistsCompanion Function({
      Value<int> id,
      required String name,
      Value<int> createdAtMs,
      Value<String?> coverPath,
      Value<String?> sourceUrl,
    });
typedef $$PlaylistsTableUpdateCompanionBuilder =
    PlaylistsCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<int> createdAtMs,
      Value<String?> coverPath,
      Value<String?> sourceUrl,
    });

class $$PlaylistsTableFilterComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistsTableOrderingComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverPath =>
      $composableBuilder(column: $table.coverPath, builder: (column) => column);

  GeneratedColumn<String> get sourceUrl =>
      $composableBuilder(column: $table.sourceUrl, builder: (column) => column);
}

class $$PlaylistsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlaylistsTable,
          Playlist,
          $$PlaylistsTableFilterComposer,
          $$PlaylistsTableOrderingComposer,
          $$PlaylistsTableAnnotationComposer,
          $$PlaylistsTableCreateCompanionBuilder,
          $$PlaylistsTableUpdateCompanionBuilder,
          (Playlist, BaseReferences<_$AppDatabase, $PlaylistsTable, Playlist>),
          Playlist,
          PrefetchHooks Function()
        > {
  $$PlaylistsTableTableManager(_$AppDatabase db, $PlaylistsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
              }) => PlaylistsCompanion(
                id: id,
                name: name,
                createdAtMs: createdAtMs,
                coverPath: coverPath,
                sourceUrl: sourceUrl,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<int> createdAtMs = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
              }) => PlaylistsCompanion.insert(
                id: id,
                name: name,
                createdAtMs: createdAtMs,
                coverPath: coverPath,
                sourceUrl: sourceUrl,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlaylistsTable,
      Playlist,
      $$PlaylistsTableFilterComposer,
      $$PlaylistsTableOrderingComposer,
      $$PlaylistsTableAnnotationComposer,
      $$PlaylistsTableCreateCompanionBuilder,
      $$PlaylistsTableUpdateCompanionBuilder,
      (Playlist, BaseReferences<_$AppDatabase, $PlaylistsTable, Playlist>),
      Playlist,
      PrefetchHooks Function()
    >;
typedef $$PlaylistEntriesTableCreateCompanionBuilder =
    PlaylistEntriesCompanion Function({
      Value<int> id,
      required int playlistId,
      Value<int> position,
      required String sourceKey,
      Value<int?> trackId,
      Value<String?> videoId,
      Value<String> title,
      Value<String> uploader,
      Value<int> durationMs,
      Value<String?> thumbnailUrl,
    });
typedef $$PlaylistEntriesTableUpdateCompanionBuilder =
    PlaylistEntriesCompanion Function({
      Value<int> id,
      Value<int> playlistId,
      Value<int> position,
      Value<String> sourceKey,
      Value<int?> trackId,
      Value<String?> videoId,
      Value<String> title,
      Value<String> uploader,
      Value<int> durationMs,
      Value<String?> thumbnailUrl,
    });

class $$PlaylistEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $PlaylistEntriesTable> {
  $$PlaylistEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uploader => $composableBuilder(
    column: $table.uploader,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get thumbnailUrl => $composableBuilder(
    column: $table.thumbnailUrl,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $PlaylistEntriesTable> {
  $$PlaylistEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get videoId => $composableBuilder(
    column: $table.videoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uploader => $composableBuilder(
    column: $table.uploader,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get thumbnailUrl => $composableBuilder(
    column: $table.thumbnailUrl,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlaylistEntriesTable> {
  $$PlaylistEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<int> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get videoId =>
      $composableBuilder(column: $table.videoId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get uploader =>
      $composableBuilder(column: $table.uploader, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get thumbnailUrl => $composableBuilder(
    column: $table.thumbnailUrl,
    builder: (column) => column,
  );
}

class $$PlaylistEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlaylistEntriesTable,
          PlaylistEntryRow,
          $$PlaylistEntriesTableFilterComposer,
          $$PlaylistEntriesTableOrderingComposer,
          $$PlaylistEntriesTableAnnotationComposer,
          $$PlaylistEntriesTableCreateCompanionBuilder,
          $$PlaylistEntriesTableUpdateCompanionBuilder,
          (
            PlaylistEntryRow,
            BaseReferences<
              _$AppDatabase,
              $PlaylistEntriesTable,
              PlaylistEntryRow
            >,
          ),
          PlaylistEntryRow,
          PrefetchHooks Function()
        > {
  $$PlaylistEntriesTableTableManager(
    _$AppDatabase db,
    $PlaylistEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> playlistId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<int?> trackId = const Value.absent(),
                Value<String?> videoId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> uploader = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<String?> thumbnailUrl = const Value.absent(),
              }) => PlaylistEntriesCompanion(
                id: id,
                playlistId: playlistId,
                position: position,
                sourceKey: sourceKey,
                trackId: trackId,
                videoId: videoId,
                title: title,
                uploader: uploader,
                durationMs: durationMs,
                thumbnailUrl: thumbnailUrl,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int playlistId,
                Value<int> position = const Value.absent(),
                required String sourceKey,
                Value<int?> trackId = const Value.absent(),
                Value<String?> videoId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> uploader = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<String?> thumbnailUrl = const Value.absent(),
              }) => PlaylistEntriesCompanion.insert(
                id: id,
                playlistId: playlistId,
                position: position,
                sourceKey: sourceKey,
                trackId: trackId,
                videoId: videoId,
                title: title,
                uploader: uploader,
                durationMs: durationMs,
                thumbnailUrl: thumbnailUrl,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlaylistEntriesTable,
      PlaylistEntryRow,
      $$PlaylistEntriesTableFilterComposer,
      $$PlaylistEntriesTableOrderingComposer,
      $$PlaylistEntriesTableAnnotationComposer,
      $$PlaylistEntriesTableCreateCompanionBuilder,
      $$PlaylistEntriesTableUpdateCompanionBuilder,
      (
        PlaylistEntryRow,
        BaseReferences<_$AppDatabase, $PlaylistEntriesTable, PlaylistEntryRow>,
      ),
      PlaylistEntryRow,
      PrefetchHooks Function()
    >;
typedef $$TrackLyricsTableCreateCompanionBuilder =
    TrackLyricsCompanion Function({
      Value<int> trackId,
      required String content,
      Value<String> source,
      Value<int> updatedAtMs,
    });
typedef $$TrackLyricsTableUpdateCompanionBuilder =
    TrackLyricsCompanion Function({
      Value<int> trackId,
      Value<String> content,
      Value<String> source,
      Value<int> updatedAtMs,
    });

final class $$TrackLyricsTableReferences
    extends BaseReferences<_$AppDatabase, $TrackLyricsTable, TrackLyric> {
  $$TrackLyricsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $TracksTable _trackIdTable(_$AppDatabase db) => db.tracks.createAlias(
    $_aliasNameGenerator(db.trackLyrics.trackId, db.tracks.id),
  );

  $$TracksTableProcessedTableManager get trackId {
    final $_column = $_itemColumn<int>('track_id')!;

    final manager = $$TracksTableTableManager(
      $_db,
      $_db.tracks,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_trackIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TrackLyricsTableFilterComposer
    extends Composer<_$AppDatabase, $TrackLyricsTable> {
  $$TrackLyricsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$TracksTableFilterComposer get trackId {
    final $$TracksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableFilterComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackLyricsTableOrderingComposer
    extends Composer<_$AppDatabase, $TrackLyricsTable> {
  $$TrackLyricsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$TracksTableOrderingComposer get trackId {
    final $$TracksTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableOrderingComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackLyricsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TrackLyricsTable> {
  $$TrackLyricsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  $$TracksTableAnnotationComposer get trackId {
    final $$TracksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableAnnotationComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackLyricsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TrackLyricsTable,
          TrackLyric,
          $$TrackLyricsTableFilterComposer,
          $$TrackLyricsTableOrderingComposer,
          $$TrackLyricsTableAnnotationComposer,
          $$TrackLyricsTableCreateCompanionBuilder,
          $$TrackLyricsTableUpdateCompanionBuilder,
          (TrackLyric, $$TrackLyricsTableReferences),
          TrackLyric,
          PrefetchHooks Function({bool trackId})
        > {
  $$TrackLyricsTableTableManager(_$AppDatabase db, $TrackLyricsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TrackLyricsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TrackLyricsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TrackLyricsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> trackId = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
              }) => TrackLyricsCompanion(
                trackId: trackId,
                content: content,
                source: source,
                updatedAtMs: updatedAtMs,
              ),
          createCompanionCallback:
              ({
                Value<int> trackId = const Value.absent(),
                required String content,
                Value<String> source = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
              }) => TrackLyricsCompanion.insert(
                trackId: trackId,
                content: content,
                source: source,
                updatedAtMs: updatedAtMs,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$TrackLyricsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({trackId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (trackId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.trackId,
                                referencedTable: $$TrackLyricsTableReferences
                                    ._trackIdTable(db),
                                referencedColumn: $$TrackLyricsTableReferences
                                    ._trackIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TrackLyricsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TrackLyricsTable,
      TrackLyric,
      $$TrackLyricsTableFilterComposer,
      $$TrackLyricsTableOrderingComposer,
      $$TrackLyricsTableAnnotationComposer,
      $$TrackLyricsTableCreateCompanionBuilder,
      $$TrackLyricsTableUpdateCompanionBuilder,
      (TrackLyric, $$TrackLyricsTableReferences),
      TrackLyric,
      PrefetchHooks Function({bool trackId})
    >;
typedef $$ResumePositionsTableCreateCompanionBuilder =
    ResumePositionsCompanion Function({
      Value<int> trackId,
      required int positionMs,
      Value<int> updatedAtMs,
    });
typedef $$ResumePositionsTableUpdateCompanionBuilder =
    ResumePositionsCompanion Function({
      Value<int> trackId,
      Value<int> positionMs,
      Value<int> updatedAtMs,
    });

final class $$ResumePositionsTableReferences
    extends
        BaseReferences<_$AppDatabase, $ResumePositionsTable, ResumePosition> {
  $$ResumePositionsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $TracksTable _trackIdTable(_$AppDatabase db) => db.tracks.createAlias(
    $_aliasNameGenerator(db.resumePositions.trackId, db.tracks.id),
  );

  $$TracksTableProcessedTableManager get trackId {
    final $_column = $_itemColumn<int>('track_id')!;

    final manager = $$TracksTableTableManager(
      $_db,
      $_db.tracks,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_trackIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ResumePositionsTableFilterComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$TracksTableFilterComposer get trackId {
    final $$TracksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableFilterComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ResumePositionsTableOrderingComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$TracksTableOrderingComposer get trackId {
    final $$TracksTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableOrderingComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ResumePositionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  $$TracksTableAnnotationComposer get trackId {
    final $$TracksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableAnnotationComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ResumePositionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ResumePositionsTable,
          ResumePosition,
          $$ResumePositionsTableFilterComposer,
          $$ResumePositionsTableOrderingComposer,
          $$ResumePositionsTableAnnotationComposer,
          $$ResumePositionsTableCreateCompanionBuilder,
          $$ResumePositionsTableUpdateCompanionBuilder,
          (ResumePosition, $$ResumePositionsTableReferences),
          ResumePosition,
          PrefetchHooks Function({bool trackId})
        > {
  $$ResumePositionsTableTableManager(
    _$AppDatabase db,
    $ResumePositionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ResumePositionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ResumePositionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ResumePositionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> trackId = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
              }) => ResumePositionsCompanion(
                trackId: trackId,
                positionMs: positionMs,
                updatedAtMs: updatedAtMs,
              ),
          createCompanionCallback:
              ({
                Value<int> trackId = const Value.absent(),
                required int positionMs,
                Value<int> updatedAtMs = const Value.absent(),
              }) => ResumePositionsCompanion.insert(
                trackId: trackId,
                positionMs: positionMs,
                updatedAtMs: updatedAtMs,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ResumePositionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({trackId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (trackId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.trackId,
                                referencedTable:
                                    $$ResumePositionsTableReferences
                                        ._trackIdTable(db),
                                referencedColumn:
                                    $$ResumePositionsTableReferences
                                        ._trackIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ResumePositionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ResumePositionsTable,
      ResumePosition,
      $$ResumePositionsTableFilterComposer,
      $$ResumePositionsTableOrderingComposer,
      $$ResumePositionsTableAnnotationComposer,
      $$ResumePositionsTableCreateCompanionBuilder,
      $$ResumePositionsTableUpdateCompanionBuilder,
      (ResumePosition, $$ResumePositionsTableReferences),
      ResumePosition,
      PrefetchHooks Function({bool trackId})
    >;
typedef $$RecognitionsTableCreateCompanionBuilder =
    RecognitionsCompanion Function({
      Value<int> id,
      Value<String> shazamKey,
      required String title,
      Value<String> artist,
      Value<String> album,
      Value<String?> artworkUrl,
      Value<double> score,
      Value<int?> matchedTrackId,
      Value<String> deviceLabel,
      Value<int> clipMs,
      required int createdAtMs,
    });
typedef $$RecognitionsTableUpdateCompanionBuilder =
    RecognitionsCompanion Function({
      Value<int> id,
      Value<String> shazamKey,
      Value<String> title,
      Value<String> artist,
      Value<String> album,
      Value<String?> artworkUrl,
      Value<double> score,
      Value<int?> matchedTrackId,
      Value<String> deviceLabel,
      Value<int> clipMs,
      Value<int> createdAtMs,
    });

class $$RecognitionsTableFilterComposer
    extends Composer<_$AppDatabase, $RecognitionsTable> {
  $$RecognitionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get shazamKey => $composableBuilder(
    column: $table.shazamKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get matchedTrackId => $composableBuilder(
    column: $table.matchedTrackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceLabel => $composableBuilder(
    column: $table.deviceLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get clipMs => $composableBuilder(
    column: $table.clipMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecognitionsTableOrderingComposer
    extends Composer<_$AppDatabase, $RecognitionsTable> {
  $$RecognitionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get shazamKey => $composableBuilder(
    column: $table.shazamKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get matchedTrackId => $composableBuilder(
    column: $table.matchedTrackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceLabel => $composableBuilder(
    column: $table.deviceLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get clipMs => $composableBuilder(
    column: $table.clipMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecognitionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecognitionsTable> {
  $$RecognitionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get shazamKey =>
      $composableBuilder(column: $table.shazamKey, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artist =>
      $composableBuilder(column: $table.artist, builder: (column) => column);

  GeneratedColumn<String> get album =>
      $composableBuilder(column: $table.album, builder: (column) => column);

  GeneratedColumn<String> get artworkUrl => $composableBuilder(
    column: $table.artworkUrl,
    builder: (column) => column,
  );

  GeneratedColumn<double> get score =>
      $composableBuilder(column: $table.score, builder: (column) => column);

  GeneratedColumn<int> get matchedTrackId => $composableBuilder(
    column: $table.matchedTrackId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get deviceLabel => $composableBuilder(
    column: $table.deviceLabel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get clipMs =>
      $composableBuilder(column: $table.clipMs, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$RecognitionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecognitionsTable,
          Recognition,
          $$RecognitionsTableFilterComposer,
          $$RecognitionsTableOrderingComposer,
          $$RecognitionsTableAnnotationComposer,
          $$RecognitionsTableCreateCompanionBuilder,
          $$RecognitionsTableUpdateCompanionBuilder,
          (
            Recognition,
            BaseReferences<_$AppDatabase, $RecognitionsTable, Recognition>,
          ),
          Recognition,
          PrefetchHooks Function()
        > {
  $$RecognitionsTableTableManager(_$AppDatabase db, $RecognitionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecognitionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecognitionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecognitionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> shazamKey = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> artist = const Value.absent(),
                Value<String> album = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<double> score = const Value.absent(),
                Value<int?> matchedTrackId = const Value.absent(),
                Value<String> deviceLabel = const Value.absent(),
                Value<int> clipMs = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
              }) => RecognitionsCompanion(
                id: id,
                shazamKey: shazamKey,
                title: title,
                artist: artist,
                album: album,
                artworkUrl: artworkUrl,
                score: score,
                matchedTrackId: matchedTrackId,
                deviceLabel: deviceLabel,
                clipMs: clipMs,
                createdAtMs: createdAtMs,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> shazamKey = const Value.absent(),
                required String title,
                Value<String> artist = const Value.absent(),
                Value<String> album = const Value.absent(),
                Value<String?> artworkUrl = const Value.absent(),
                Value<double> score = const Value.absent(),
                Value<int?> matchedTrackId = const Value.absent(),
                Value<String> deviceLabel = const Value.absent(),
                Value<int> clipMs = const Value.absent(),
                required int createdAtMs,
              }) => RecognitionsCompanion.insert(
                id: id,
                shazamKey: shazamKey,
                title: title,
                artist: artist,
                album: album,
                artworkUrl: artworkUrl,
                score: score,
                matchedTrackId: matchedTrackId,
                deviceLabel: deviceLabel,
                clipMs: clipMs,
                createdAtMs: createdAtMs,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecognitionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecognitionsTable,
      Recognition,
      $$RecognitionsTableFilterComposer,
      $$RecognitionsTableOrderingComposer,
      $$RecognitionsTableAnnotationComposer,
      $$RecognitionsTableCreateCompanionBuilder,
      $$RecognitionsTableUpdateCompanionBuilder,
      (
        Recognition,
        BaseReferences<_$AppDatabase, $RecognitionsTable, Recognition>,
      ),
      Recognition,
      PrefetchHooks Function()
    >;
typedef $$PlayHistoryTableCreateCompanionBuilder =
    PlayHistoryCompanion Function({
      Value<int> id,
      required int trackId,
      required int playedAtMs,
      Value<int> listenedMs,
      Value<String> ctxKind,
      Value<String> ctxId,
      Value<String> ctxTitle,
      Value<String> ctxThumb,
    });
typedef $$PlayHistoryTableUpdateCompanionBuilder =
    PlayHistoryCompanion Function({
      Value<int> id,
      Value<int> trackId,
      Value<int> playedAtMs,
      Value<int> listenedMs,
      Value<String> ctxKind,
      Value<String> ctxId,
      Value<String> ctxTitle,
      Value<String> ctxThumb,
    });

final class $$PlayHistoryTableReferences
    extends BaseReferences<_$AppDatabase, $PlayHistoryTable, PlayHistoryData> {
  $$PlayHistoryTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $TracksTable _trackIdTable(_$AppDatabase db) => db.tracks.createAlias(
    $_aliasNameGenerator(db.playHistory.trackId, db.tracks.id),
  );

  $$TracksTableProcessedTableManager get trackId {
    final $_column = $_itemColumn<int>('track_id')!;

    final manager = $$TracksTableTableManager(
      $_db,
      $_db.tracks,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_trackIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PlayHistoryTableFilterComposer
    extends Composer<_$AppDatabase, $PlayHistoryTable> {
  $$PlayHistoryTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get playedAtMs => $composableBuilder(
    column: $table.playedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ctxKind => $composableBuilder(
    column: $table.ctxKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ctxId => $composableBuilder(
    column: $table.ctxId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ctxTitle => $composableBuilder(
    column: $table.ctxTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ctxThumb => $composableBuilder(
    column: $table.ctxThumb,
    builder: (column) => ColumnFilters(column),
  );

  $$TracksTableFilterComposer get trackId {
    final $$TracksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableFilterComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayHistoryTableOrderingComposer
    extends Composer<_$AppDatabase, $PlayHistoryTable> {
  $$PlayHistoryTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get playedAtMs => $composableBuilder(
    column: $table.playedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ctxKind => $composableBuilder(
    column: $table.ctxKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ctxId => $composableBuilder(
    column: $table.ctxId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ctxTitle => $composableBuilder(
    column: $table.ctxTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ctxThumb => $composableBuilder(
    column: $table.ctxThumb,
    builder: (column) => ColumnOrderings(column),
  );

  $$TracksTableOrderingComposer get trackId {
    final $$TracksTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableOrderingComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayHistoryTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlayHistoryTable> {
  $$PlayHistoryTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get playedAtMs => $composableBuilder(
    column: $table.playedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get listenedMs => $composableBuilder(
    column: $table.listenedMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ctxKind =>
      $composableBuilder(column: $table.ctxKind, builder: (column) => column);

  GeneratedColumn<String> get ctxId =>
      $composableBuilder(column: $table.ctxId, builder: (column) => column);

  GeneratedColumn<String> get ctxTitle =>
      $composableBuilder(column: $table.ctxTitle, builder: (column) => column);

  GeneratedColumn<String> get ctxThumb =>
      $composableBuilder(column: $table.ctxThumb, builder: (column) => column);

  $$TracksTableAnnotationComposer get trackId {
    final $$TracksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: $db.tracks,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TracksTableAnnotationComposer(
            $db: $db,
            $table: $db.tracks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayHistoryTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlayHistoryTable,
          PlayHistoryData,
          $$PlayHistoryTableFilterComposer,
          $$PlayHistoryTableOrderingComposer,
          $$PlayHistoryTableAnnotationComposer,
          $$PlayHistoryTableCreateCompanionBuilder,
          $$PlayHistoryTableUpdateCompanionBuilder,
          (PlayHistoryData, $$PlayHistoryTableReferences),
          PlayHistoryData,
          PrefetchHooks Function({bool trackId})
        > {
  $$PlayHistoryTableTableManager(_$AppDatabase db, $PlayHistoryTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlayHistoryTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlayHistoryTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlayHistoryTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> trackId = const Value.absent(),
                Value<int> playedAtMs = const Value.absent(),
                Value<int> listenedMs = const Value.absent(),
                Value<String> ctxKind = const Value.absent(),
                Value<String> ctxId = const Value.absent(),
                Value<String> ctxTitle = const Value.absent(),
                Value<String> ctxThumb = const Value.absent(),
              }) => PlayHistoryCompanion(
                id: id,
                trackId: trackId,
                playedAtMs: playedAtMs,
                listenedMs: listenedMs,
                ctxKind: ctxKind,
                ctxId: ctxId,
                ctxTitle: ctxTitle,
                ctxThumb: ctxThumb,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int trackId,
                required int playedAtMs,
                Value<int> listenedMs = const Value.absent(),
                Value<String> ctxKind = const Value.absent(),
                Value<String> ctxId = const Value.absent(),
                Value<String> ctxTitle = const Value.absent(),
                Value<String> ctxThumb = const Value.absent(),
              }) => PlayHistoryCompanion.insert(
                id: id,
                trackId: trackId,
                playedAtMs: playedAtMs,
                listenedMs: listenedMs,
                ctxKind: ctxKind,
                ctxId: ctxId,
                ctxTitle: ctxTitle,
                ctxThumb: ctxThumb,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$PlayHistoryTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({trackId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (trackId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.trackId,
                                referencedTable: $$PlayHistoryTableReferences
                                    ._trackIdTable(db),
                                referencedColumn: $$PlayHistoryTableReferences
                                    ._trackIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PlayHistoryTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlayHistoryTable,
      PlayHistoryData,
      $$PlayHistoryTableFilterComposer,
      $$PlayHistoryTableOrderingComposer,
      $$PlayHistoryTableAnnotationComposer,
      $$PlayHistoryTableCreateCompanionBuilder,
      $$PlayHistoryTableUpdateCompanionBuilder,
      (PlayHistoryData, $$PlayHistoryTableReferences),
      PlayHistoryData,
      PrefetchHooks Function({bool trackId})
    >;
typedef $$FeedbackReportsTableCreateCompanionBuilder =
    FeedbackReportsCompanion Function({
      Value<int> id,
      required String clientId,
      required String kind,
      Value<String> title,
      required String details,
      Value<String?> contact,
      Value<String> appVersion,
      Value<String> buildNumber,
      Value<String> platform,
      Value<String> imagePaths,
      Value<String> status,
      required int createdAtMs,
      Value<int?> syncedAtMs,
      Value<String?> lastError,
    });
typedef $$FeedbackReportsTableUpdateCompanionBuilder =
    FeedbackReportsCompanion Function({
      Value<int> id,
      Value<String> clientId,
      Value<String> kind,
      Value<String> title,
      Value<String> details,
      Value<String?> contact,
      Value<String> appVersion,
      Value<String> buildNumber,
      Value<String> platform,
      Value<String> imagePaths,
      Value<String> status,
      Value<int> createdAtMs,
      Value<int?> syncedAtMs,
      Value<String?> lastError,
    });

class $$FeedbackReportsTableFilterComposer
    extends Composer<_$AppDatabase, $FeedbackReportsTable> {
  $$FeedbackReportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contact => $composableBuilder(
    column: $table.contact,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get buildNumber => $composableBuilder(
    column: $table.buildNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get imagePaths => $composableBuilder(
    column: $table.imagePaths,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FeedbackReportsTableOrderingComposer
    extends Composer<_$AppDatabase, $FeedbackReportsTable> {
  $$FeedbackReportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contact => $composableBuilder(
    column: $table.contact,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get buildNumber => $composableBuilder(
    column: $table.buildNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get imagePaths => $composableBuilder(
    column: $table.imagePaths,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FeedbackReportsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FeedbackReportsTable> {
  $$FeedbackReportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get details =>
      $composableBuilder(column: $table.details, builder: (column) => column);

  GeneratedColumn<String> get contact =>
      $composableBuilder(column: $table.contact, builder: (column) => column);

  GeneratedColumn<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get buildNumber => $composableBuilder(
    column: $table.buildNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get platform =>
      $composableBuilder(column: $table.platform, builder: (column) => column);

  GeneratedColumn<String> get imagePaths => $composableBuilder(
    column: $table.imagePaths,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);
}

class $$FeedbackReportsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FeedbackReportsTable,
          FeedbackReportRow,
          $$FeedbackReportsTableFilterComposer,
          $$FeedbackReportsTableOrderingComposer,
          $$FeedbackReportsTableAnnotationComposer,
          $$FeedbackReportsTableCreateCompanionBuilder,
          $$FeedbackReportsTableUpdateCompanionBuilder,
          (
            FeedbackReportRow,
            BaseReferences<
              _$AppDatabase,
              $FeedbackReportsTable,
              FeedbackReportRow
            >,
          ),
          FeedbackReportRow,
          PrefetchHooks Function()
        > {
  $$FeedbackReportsTableTableManager(
    _$AppDatabase db,
    $FeedbackReportsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FeedbackReportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FeedbackReportsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FeedbackReportsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> clientId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> details = const Value.absent(),
                Value<String?> contact = const Value.absent(),
                Value<String> appVersion = const Value.absent(),
                Value<String> buildNumber = const Value.absent(),
                Value<String> platform = const Value.absent(),
                Value<String> imagePaths = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int?> syncedAtMs = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
              }) => FeedbackReportsCompanion(
                id: id,
                clientId: clientId,
                kind: kind,
                title: title,
                details: details,
                contact: contact,
                appVersion: appVersion,
                buildNumber: buildNumber,
                platform: platform,
                imagePaths: imagePaths,
                status: status,
                createdAtMs: createdAtMs,
                syncedAtMs: syncedAtMs,
                lastError: lastError,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String clientId,
                required String kind,
                Value<String> title = const Value.absent(),
                required String details,
                Value<String?> contact = const Value.absent(),
                Value<String> appVersion = const Value.absent(),
                Value<String> buildNumber = const Value.absent(),
                Value<String> platform = const Value.absent(),
                Value<String> imagePaths = const Value.absent(),
                Value<String> status = const Value.absent(),
                required int createdAtMs,
                Value<int?> syncedAtMs = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
              }) => FeedbackReportsCompanion.insert(
                id: id,
                clientId: clientId,
                kind: kind,
                title: title,
                details: details,
                contact: contact,
                appVersion: appVersion,
                buildNumber: buildNumber,
                platform: platform,
                imagePaths: imagePaths,
                status: status,
                createdAtMs: createdAtMs,
                syncedAtMs: syncedAtMs,
                lastError: lastError,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FeedbackReportsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FeedbackReportsTable,
      FeedbackReportRow,
      $$FeedbackReportsTableFilterComposer,
      $$FeedbackReportsTableOrderingComposer,
      $$FeedbackReportsTableAnnotationComposer,
      $$FeedbackReportsTableCreateCompanionBuilder,
      $$FeedbackReportsTableUpdateCompanionBuilder,
      (
        FeedbackReportRow,
        BaseReferences<_$AppDatabase, $FeedbackReportsTable, FeedbackReportRow>,
      ),
      FeedbackReportRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$TracksTableTableManager get tracks =>
      $$TracksTableTableManager(_db, _db.tracks);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
  $$PlaylistsTableTableManager get playlists =>
      $$PlaylistsTableTableManager(_db, _db.playlists);
  $$PlaylistEntriesTableTableManager get playlistEntries =>
      $$PlaylistEntriesTableTableManager(_db, _db.playlistEntries);
  $$TrackLyricsTableTableManager get trackLyrics =>
      $$TrackLyricsTableTableManager(_db, _db.trackLyrics);
  $$ResumePositionsTableTableManager get resumePositions =>
      $$ResumePositionsTableTableManager(_db, _db.resumePositions);
  $$RecognitionsTableTableManager get recognitions =>
      $$RecognitionsTableTableManager(_db, _db.recognitions);
  $$PlayHistoryTableTableManager get playHistory =>
      $$PlayHistoryTableTableManager(_db, _db.playHistory);
  $$FeedbackReportsTableTableManager get feedbackReports =>
      $$FeedbackReportsTableTableManager(_db, _db.feedbackReports);
}
