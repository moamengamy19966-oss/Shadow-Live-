import 'dart:convert';
import 'package:http/http.dart' as http;

class _AssetUriCacheEntry {
  const _AssetUriCacheEntry(this.future, this.expiresAt);
  final Future<Uri?> future;
  final DateTime expiresAt;
}

abstract final class ShadowAssetRegistry {
  static const apiBase = String.fromEnvironment('SHADOW_ASSET_API_BASE');
  static const fallbackApiBase = 'https://shadow-live.ashraf-business-440.workers.dev';
  static const Duration _cacheLifetime = Duration(seconds: 30);
  static final Map<String, _AssetUriCacheEntry> _cache =
      <String, _AssetUriCacheEntry>{};
  static final http.Client _sharedClient = http.Client();
  static Future<Map<String, Uri>>? _bulkCatalogFuture;
  static DateTime _bulkCatalogExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);

  static void invalidate(String key) {
    _cache.remove(key);
    _bulkCatalogExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  static void invalidateAll() {
    _cache.clear();
    _bulkCatalogFuture = null;
    _bulkCatalogExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  static Uri _resolvedBaseUri() {
    final raw = apiBase.trim().isEmpty ? fallbackApiBase : apiBase.trim();
    return Uri.parse(raw);
  }

  static Uri? _parseAssetUri(dynamic rawValue) {
    final raw = '${rawValue ?? ''}'.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    if (parsed.hasScheme) return parsed;
    return _resolvedBaseUri().resolveUri(parsed);
  }

  static String _extractRawAssetUrl(Map item) {
    return '${item['rawUrl'] ?? item['publicUrl'] ?? item['url'] ?? item['downloadUrl'] ?? item['imageUrl'] ?? ''}'
        .trim();
  }

  static Uri endpoint(String key) {
    return _resolvedBaseUri()
        .resolve('/api/app-assets?key=${Uri.encodeQueryComponent(key)}');
  }

  static Uri _catalogEndpoint() {
    return _resolvedBaseUri().resolve('/api/app-assets');
  }

  static Future<Map<String, Uri>> _ensureBulkCatalog() {
    final now = DateTime.now();
    if (_bulkCatalogFuture != null && _bulkCatalogExpiresAt.isAfter(now)) {
      return _bulkCatalogFuture!;
    }
    final future = () async {
      try {
        final response = await _sharedClient
            .get(_catalogEndpoint())
            .timeout(const Duration(seconds: 6));
        if (response.statusCode != 200) return <String, Uri>{};
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) return <String, Uri>{};
        final list = decoded['assets'];
        if (list is! List) return <String, Uri>{};
        final map = <String, Uri>{};
        for (final item in list) {
          if (item is! Map) continue;
          final k = '${item['key'] ?? ''}'.trim();
          final uri = _parseAssetUri(_extractRawAssetUrl(item));
          if (k.isNotEmpty && uri != null) {
            map[k] = uri;
          }
        }
        if (map.isNotEmpty) {
          _bulkCatalogExpiresAt = DateTime.now().add(_cacheLifetime);
        }
        return map;
      } catch (_) {
        return <String, Uri>{};
      }
    }();
    _bulkCatalogFuture = future;
    return future;
  }

  static Future<Uri?> remoteUrl(String key, {http.Client? client, bool refresh = false}) {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return Future<Uri?>.value(null);
    if (client != null) return _loadRemoteUrl(cleanKey, client: client);
    final now = DateTime.now();
    final previous = _cache[cleanKey];
    if (!refresh && previous != null && previous.expiresAt.isAfter(now)) {
      return previous.future;
    }
    final future = _loadRemoteUrl(cleanKey, refresh: refresh);
    _cache[cleanKey] = _AssetUriCacheEntry(future, now.add(_cacheLifetime));
    return future;
  }

  static Future<Uri?> _loadRemoteUrl(String key, {http.Client? client, bool refresh = false}) async {
    if (client == null && !refresh) {
      final bulk = await _ensureBulkCatalog();
      final hit = bulk[key];
      if (hit != null) return hit;
    }
    final c = client ?? _sharedClient;
    try {
      final response = await c
          .get(endpoint(key))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        _cache.remove(key);
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final asset = decoded['asset'];
      if (asset is! Map) return null;
      final uri = _parseAssetUri(_extractRawAssetUrl(asset));
      if (uri == null) _cache.remove(key);
      return uri;
    } catch (_) {
      _cache.remove(key);
      return null;
    }
  }
}

abstract final class ShadowAssetKeys {
  // Default visual for EVERY voice room when no valid equipped background exists.
  // The Asset Studio can replace this key without editing room UI code.
  static const roomDefaultBackground = 'room.background.default';
  // Offline/error fallback, published by Asset Studio at the same path.
  static const roomDefaultBackgroundBundledPath =
      'assets/images/rooms/shadow_room_default.png';

  // App-wide presentation only; room/profile custom selections keep priority.
  static const globalWallpaper = 'app.background.global';
  static const globalWallpaperBundledPath =
      'assets/images/system/shadow_live_global_wallpaper.webp';

  // Private DM conversation canvas; this must never replace room imagery.
  static const chatWallpaper = 'app.background.chat';
  static const chatWallpaperBundledPath =
      'assets/images/system/shadow_live_chat_wallpaper.png';

  // Bottom tab bar presentation only, shared across all six main tabs.
  static const bottomNavigationBackground = 'app.navigation.bottomBar';
  static const bottomNavigationBackgroundBundledPath =
      'assets/images/system/shadow_live_bottom_bar_background.png';

  static const authLoginHeader = 'auth.login.header';
  static const verifiedBadge = 'badge.verified';
  static const officialBadge = 'badge.official';
  static const supportTeamBadge = 'badge.support_team';
  static const ownerBadge = 'role.owner';
  static const adminBadge = 'role.admin';
  static const moderatorBadge = 'role.moderator';

  // Mysterious Person visual identity. These keys are presentation-only:
  // subscription, mysterious ID, permissions and voice logic stay outside
  // Asset Studio.
  static const mysteriousRoomIdentity = 'mysterious.room_identity';
  static const mysteriousIdentityCard = 'mysterious.identity_card';
  static const mysteriousIdPlate = 'mysterious.id_plate';
  static const mysteriousBadge = 'mysterious.badge';
  static const mysteriousEntrance = 'mysterious.entrance';
  static const mysteriousVehicle = 'mysterious.vehicle';
  static const mysteriousRoomPresenceSkin =
      'mysterious.room_presence_skin';
  static String mysteriousVoiceOptionIcon(String voiceId) =>
      'mysterious.voice_option_icons.${voiceId.trim()}';
  // Legacy VIP keys remain for already-published surfaces.
  static String vipBadge(int level) => 'vip.badge.$level';
  static String vipFrame(int level) => 'vip.frame.$level';

  // Official VIP1→VIP10 Asset Studio keys. Entitlement unlock is separate
  // from the selected level skin so designs can be replaced without rewriting
  // VIP business logic or Flutter surfaces.
  static String vipMainBadge(int level) => 'vip.v$level.mainBadge';
  static String vipLevelBadge(int level) => 'vip.v$level.badge';
  static String vipMiniBadge(int level) => 'vip.v$level.miniBadge';
  static String vipChatBubble(int level) => 'vip.v$level.chatBubble';
  static String vipProfileFrame(int level) => 'vip.v$level.profileFrame';
  static String vipProfileBackground(int level) => 'vip.v$level.profileBackground';
  static String vipAudioWave(int level) => 'vip.v$level.audioWave';
  static String vipEntryStrip(int level) => 'vip.v$level.entryStrip';
  static String vipDataCard(int level) => 'vip.v$level.dataCard';
  static String vipGiftVisual(int level) => 'vip.v$level.giftVisual';
  static String vipFancyIdPlate(int level) => 'vip.v$level.fancyIdPlate';
  static String vipEmojiPack(int level) => 'vip.v$level.emojiPack';
  static String vipProfileDecoration(int level) => 'vip.v$level.profileDecoration';
  static String vipNameEffect(int level) => 'vip.v$level.nameEffect';
  static String vipGlobalEntryBanner(int level) => 'vip.v$level.globalEntryBanner';
  static String vipDynamicFx(int level) => 'vip.v$level.dynamicFx';

  static String canonicalizeVipAssetKey(String raw) {
    final key = raw.trim();
    final match = RegExp(r'^vip\.vip(10|[1-9])\.([A-Za-z0-9_-]+)$')
        .firstMatch(key);
    if (match == null) return key;
    final level = match.group(1)!;
    final suffix = switch (match.group(2)!) {
      'mainEmblem' => 'mainBadge',
      'badgeMini' => 'miniBadge',
      final value => value,
    };
    return 'vip.v$level.$suffix';
  }

    static List<String> vipBatchHKeys(int level) {
    final value = level.clamp(1, 10).toInt();
    return <String>[
      vipMainBadge(value),
      vipLevelBadge(value),
      vipMiniBadge(value),
      vipChatBubble(value),
      vipProfileFrame(value),
      vipProfileBackground(value),
      vipEntryStrip(value),
      if (value >= 3) vipFancyIdPlate(value),
      if (value >= 4) vipGiftVisual(value),
      if (value >= 4) vipEmojiPack(value),
      if (value >= 5) vipDataCard(value),
      if (value >= 7) vipAudioWave(value),
      if (value >= 9) vipProfileDecoration(value),
      if (value >= 10) vipNameEffect(value),
      if (value >= 10) vipGlobalEntryBanner(value),
      if (value >= 10) vipDynamicFx(value),
    ];
  }

  static String? levelMainBadge(String metric, int level) {
    final bucket = _levelBucket(metric, level);
    if (bucket == null) return null;
    return 'levels.$metric.$bucket.mainBadge';
  }

  static String? levelMiniBadge(String metric, int level) {
    final bucket = _levelBucket(metric, level);
    if (bucket == null) return null;
    final suffix = metric == 'wealth' ? 'wealthBadge' : 'miniBadge';
    return 'levels.$metric.$bucket.$suffix';
  }

  static String? _levelBucket(String metric, int level) {
    if (level <= 0) return null;
    if (metric == 'wealth' || metric == 'attraction') {
      if (level > 35) return null;
      final start = ((level - 1) ~/ 5) * 5 + 1;
      final end = start + 4;
      return 'lv${start.toString().padLeft(2, '0')}_${end.toString().padLeft(2, '0')}';
    }
    if (metric == 'game') {
      if (level > 21) return null;
      final start = ((level - 1) ~/ 3) * 3 + 1;
      final end = start + 2;
      return 'lv${start.toString().padLeft(2, '0')}_${end.toString().padLeft(2, '0')}';
    }
    return null;
  }
}
