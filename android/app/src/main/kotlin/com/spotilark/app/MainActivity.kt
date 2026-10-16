package com.spotilark.app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MediaStore access for the library scanner (M1).
 *
 * All Android-specific scanning lives here, not in Dart (PLAN.md §2.7:
 * platform code only where unavoidable — a MediaStore scan cannot be done in
 * Dart). Dart talks to this through `spotilark/media_store`.
 *
 * M1 scans AUDIO ONLY. Video joins in M4/M7.
 */
class MainActivity : AudioServiceActivity() {

    private val channelName = "spotilark/media_store"
    private val reqAudioPermission = 4242

    /** Held while a permission dialog is on screen, resolved in the callback. */
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAudioPermission" -> result.success(hasAudioPermission())
                    "requestAudioPermission" -> requestAudioPermission(result)
                    "scanAudio" -> scanAudio(result)
                    else -> result.notImplemented()
                }
            }
    }

    // ── Permissions ────────────────────────────────────────────────────────

    private fun audioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            Manifest.permission.READ_MEDIA_AUDIO
        else
            Manifest.permission.READ_EXTERNAL_STORAGE

    private fun hasAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, audioPermission()) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestAudioPermission(result: MethodChannel.Result) {
        if (hasAudioPermission()) {
            result.success(true)
            return
        }
        // Only one permission request can be in flight at a time.
        if (pendingPermissionResult != null) {
            result.error("BUSY", "A permission request is already in progress.", null)
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(this, arrayOf(audioPermission()), reqAudioPermission)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == reqAudioPermission) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    // ── Scan ───────────────────────────────────────────────────────────────

    /**
     * Queries MediaStore for every IS_MUSIC audio file and returns a list of
     * maps. Runs the query on a background thread — a big library (5k+ files)
     * would jank the platform main thread otherwise (PLAN.md §6b risk #5).
     */
    private fun scanAudio(result: MethodChannel.Result) {
        if (!hasAudioPermission()) {
            result.error("PERMISSION", "Audio permission not granted.", null)
            return
        }

        Thread {
            try {
                val rows = ArrayList<HashMap<String, Any?>>()

                val projection = arrayOf(
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.ALBUM_ID,
                    MediaStore.Audio.Media.DURATION,
                    MediaStore.Audio.Media.TRACK,
                    MediaStore.Audio.Media.YEAR,
                    MediaStore.Audio.Media.SIZE,
                    MediaStore.Audio.Media.DATE_ADDED,
                    MediaStore.Audio.Media.DATE_MODIFIED,
                    MediaStore.Audio.Media.MIME_TYPE,
                    MediaStore.Audio.Media.BITRATE,
                    MediaStore.Audio.Media.DATA
                )

                val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
                val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"

                contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    null,
                    sortOrder
                )?.use { cursor ->
                    val idxTitle = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                    val idxArtist = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                    val idxAlbum = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                    val idxAlbumId = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
                    val idxId = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                    val idxDuration = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                    val idxTrack = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TRACK)
                    val idxYear = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.YEAR)
                    val idxSize = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
                    val idxAdded = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
                    val idxModified = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_MODIFIED)
                    val idxMime = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
                    val idxBitrate = cursor.getColumnIndex(MediaStore.Audio.Media.BITRATE)
                    val idxPath = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)

                    while (cursor.moveToNext()) {
                        val path = if (idxPath >= 0 && !cursor.isNull(idxPath))
                            cursor.getString(idxPath) else null

                        val row = HashMap<String, Any?>()
                        row["id"] = cursor.getLong(idxId)
                        row["title"] = stringOrNull(cursor, idxTitle)
                        row["artist"] = stringOrNull(cursor, idxArtist)
                        row["album"] = stringOrNull(cursor, idxAlbum)
                        row["albumId"] = longOrNull(cursor, idxAlbumId)
                        row["durationMs"] = longOrNull(cursor, idxDuration)
                        row["trackNumber"] = longOrNull(cursor, idxTrack)?.toInt()
                        row["year"] = longOrNull(cursor, idxYear)?.toInt()
                        row["sizeBytes"] = longOrNull(cursor, idxSize)
                        row["dateAddedSec"] = longOrNull(cursor, idxAdded)
                        row["dateModifiedSec"] = longOrNull(cursor, idxModified)
                        row["mimeType"] = stringOrNull(cursor, idxMime)
                        row["bitrate"] = longOrNull(cursor, idxBitrate)?.toInt()
                        row["folderPath"] = path?.let { dirOf(it) }
                        row["fileName"] = path?.let { nameOf(it) }
                        row["isHidden"] = isHiddenPath(path)
                        rows.add(row)
                    }
                }

                // Back to the platform main thread — MethodChannel results
                // must be delivered there.
                runOnUiThread { result.success(rows) }

            } catch (e: Exception) {
                runOnUiThread {
                    result.error("SCAN", e.message ?: "MediaStore scan failed.", null)
                }
            }
        }.start()
    }

    // ── Helpers ────────────────────────────────────────────────────────────

    private fun stringOrNull(cursor: android.database.Cursor, index: Int): String? =
        if (index < 0 || cursor.isNull(index)) null else cursor.getString(index)

    private fun longOrNull(cursor: android.database.Cursor, index: Int): Long? =
        if (index < 0 || cursor.isNull(index)) null else cursor.getLong(index)

    /** "/storage/emulated/0/Music/Album/song.mp3" -> "/storage/emulated/0/Music/Album" */
    private fun dirOf(path: String): String {
        val i = path.lastIndexOf('/')
        return if (i > 0) path.substring(0, i) else "/"
    }

    private fun nameOf(path: String): String {
        val i = path.lastIndexOf('/')
        return if (i >= 0 && i < path.length - 1) path.substring(i + 1) else path
    }

    /** Any path segment starting with "." marks a hidden folder (Lark's vault). */
    private fun isHiddenPath(path: String?): Boolean {
        if (path == null) return false
        return path.split('/').any { it.startsWith(".") && it.length > 1 }
    }
}
