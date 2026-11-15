// App configuration — reads all secrets from .env via flutter_dotenv
// Keys are NEVER hardcoded here. Add new keys to .env and .env.example.
// ADD DON'T DELETE

import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  // ─── SUPABASE ─────────────────────────────────────────────────────────────
  static String get supabaseUrl =>
      dotenv.env['SUPABASE_URL'] ?? _missing('SUPABASE_URL');

  static String get supabaseAnonKey =>
      dotenv.env['SUPABASE_ANON_KEY'] ?? _missing('SUPABASE_ANON_KEY');

  // ─── RENDER API ───────────────────────────────────────────────────────────
  static String get cloudApiBase =>
      dotenv.env['CLOUD_API_BASE'] ?? 'https://spotilark-api.onrender.com';

  // ─── CLOUDFLARE WORKER ────────────────────────────────────────────────────
  static String get cloudflareProxy =>
      dotenv.env['CLOUDFLARE_PROXY'] ?? 'https://spotilark-proxy.ryanmuhia22.workers.dev';

  // ─── YOUTUBE ──────────────────────────────────────────────────────────────
  static String get youtubeApiKey =>
      dotenv.env['YOUTUBE_API_KEY'] ?? '';

  static String get youtubeApiKey2 =>
      dotenv.env['YOUTUBE_API_KEY_2'] ?? '';

  // ─── TELEGRAM ─────────────────────────────────────────────────────────────
  static String get telegramBotToken =>
      dotenv.env['TELEGRAM_BOT_TOKEN'] ?? '';

  static String get telegramChannelId =>
      dotenv.env['TELEGRAM_CHANNEL_ID'] ?? '';

  // ─── GENIUS (lyrics fallback) ─────────────────────────────────────────────
  static String get geniusAccessToken =>
      dotenv.env['GENIUS_ACCESS_TOKEN'] ?? '';

  static String get geniusClientId =>
      dotenv.env['GENIUS_CLIENT_ID'] ?? '';

  static String get geniusClientSecret =>
      dotenv.env['GENIUS_CLIENT_SECRET'] ?? '';

  // ─── CLOUDINARY ───────────────────────────────────────────────────────────
  static String get cloudinaryCloudName =>
      dotenv.env['CLOUDINARY_CLOUD_NAME'] ?? '';

  static String get cloudinaryApiKey =>
      dotenv.env['CLOUDINARY_API_KEY'] ?? '';

  // ─── APP INFO ─────────────────────────────────────────────────────────────
  static const String appName = 'Spotilark';
  static const String appVersion = '1.0.0';
  static const String appPackage = 'com.spotilark.app';

  // ─── LOCAL STORAGE KEYS ───────────────────────────────────────────────────
  static const String keyLikedSongs = 'likedSongs';
  static const String keyVolume = 'spotilark-volume';
  static const String keySettings = 'spotilark-settings';
  static const String keyLocalLibrary = 'spotilark-local-library';
  static const String keyQueue = 'spotilark-queue';

  // ─── HELPERS ──────────────────────────────────────────────────────────────

  /// Throws a clear error if a required env var is missing.
  static String _missing(String key) {
    throw StateError(
      'Missing required environment variable: $key\n'
      'Make sure .env exists in the project root and contains $key.\n'
      'See .env.example for the full list of required variables.',
    );
  }
}