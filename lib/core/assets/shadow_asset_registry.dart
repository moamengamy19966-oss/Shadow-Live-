import 'dart:convert';
import 'package:http/http.dart' as http;

class _AssetUriCacheEntry {
  const _AssetUriCacheEntry(this.future, this.expiresAt);
  final Future<Uri?> future;
  final DateTime expiresAt;
}

abstract final class ShadowAssetRegistry {
  static const apiBase = String.fromEnvironment('SHADOW_ASSET_API_BASE');
  static const fallbackApiBase = 'https://shadow-live.moamengamy19966.workers.dev';
  static const Duration _cacheLifetime = Duration(minutes: 15);
  static final Map<String, _AssetUriCacheEntry> _cache =
      <String, _AssetUriCacheEntry>{};
  static final http.Client _sharedClient = http.Client();
  static Future<Map<String, Uri>>? _bulkCatalogFuture;
  static DateTime _bulkCatalogExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);

    static void invalidate(String key) {
    _cache.remove(key);
    _resolvedMem.remove(key);
  }

  static void invalidateAll() {
    _cache.clear();
    _resolvedMem.clear();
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

      static final Map<String, Uri> _resolvedMem = <String, Uri>{};
  static Future<void>? _bulkLoadFuture;
  static DateTime _bulkLoadedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static Uri? cachedSync(String key) {
    final k = key.trim();
    return _resolvedMem[k] ??
        _resolvedMem[ShadowAssetKeys.canonicalizeVipAssetKey(k)];
  }

  static Future<void> preloadAll({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        _resolvedMem.isNotEmpty &&
        now.difference(_bulkLoadedAt) < const Duration(minutes: 15)) {
      return Future<void>.value();
    }
    return _bulkLoadFuture ??= () async {
      try {
        final response = await _sharedClient
            .get(_resolvedBaseUri().resolve('/api/app-assets'))
            .timeout(const Duration(seconds: 6));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          final list = decoded is Map ? decoded['assets'] : null;
          if (list is List) {
            for (final entry in list) {
              if (entry is! Map) continue;
              final k = '${entry['assetKey'] ?? entry['key'] ?? ''}'.trim();
              final uri = _parseAssetUri(_extractRawAssetUrl(entry));
              if (k.isNotEmpty && uri != null) {
                _resolvedMem[k] = uri;
                final canon = ShadowAssetKeys.canonicalizeVipAssetKey(k);
                if (canon.isNotEmpty) _resolvedMem[canon] = uri;
              }
            }
            _bulkLoadedAt = DateTime.now();
          }
        }
      } catch (_) {
      } finally {
        _bulkLoadFuture = null;
      }
    }();
  }

  static Future<Uri?> remoteUrl(
    String key, {
    http.Client? client,
    bool refresh = false,
  }) async {
    final cleanKey = key.trim();
    if (cleanKey.isEmpty) return null;
    if (client == null) {
      await preloadAll(force: refresh);
      for (final candidate in _candidateKeys(cleanKey)) {
        final hit = _resolvedMem[candidate];
        if (hit != null) return hit;
      }
    }
    final now = DateTime.now();
    final previous = _cache[cleanKey];
    if (!refresh &&
        client == null &&
        previous != null &&
        previous.expiresAt.isAfter(now)) {
      return previous.future;
    }
    final future = _loadRemoteUrl(cleanKey, client: client);
    if (client == null) {
      _cache[cleanKey] = _AssetUriCacheEntry(future, now.add(_cacheLifetime));
    }
    return future;
  }

  static List<String> _candidateKeys(String key) {
    final out = <String>[key];
    final canon = ShadowAssetKeys.canonicalizeVipAssetKey(key);
    if (canon != key) out.add(canon);

    final vipMatch =
        RegExp(r'^vip\.v([1-9]|10)\.([A-Za-z0-9_-]+)$').firstMatch(canon);
    if (vipMatch != null) {
      final lvl = vipMatch.group(1)!;
      final suf = vipMatch.group(2)!;
      if (suf == 'badge') out.add('vip.badge.$lvl');
      if (suf == 'profileFrame') out.add('vip.frame.$lvl');
      if (suf == 'mainBadge') out.add('vip.mainBadge.$lvl');
    }

    if (key.startsWith('gifts.') && key.endsWith('.icon')) {
      final id = key.substring(6, key.length - 5);
      if (id.isNotEmpty) {
        out.add('gifts.$id');
        out.add('gift.$id.icon');
        out.add('gift.$id');
      }
    } else if (key.startsWith('gifts.')) {
      final id = key.substring(6);
      if (id.isNotEmpty) {
        out.add('gifts.$id.icon');
        out.add('gift.$id');
      }
    }
    return out.toSet().toList(growable: false);
  }

   static String get _githubRawBase => Uri.https(
        '${'raw'}.githubusercontent.com',
        '/moamengamy19966-oss/Shadow-Live-/main/assets/images',
      ).toString();

  static List<Uri> _githubFallbackUris(String key) {
    final k = key.trim();
    final out = <Uri>[];
    final vipMatch =
        RegExp(r'^vip\.v([1-9]|10)\.([A-Za-z0-9_-]+)$').firstMatch(k);
    if (vipMatch != null) {
      final lvl = vipMatch.group(1)!;
      final slot = vipMatch.group(2)!;
      final snake = slot == 'profileBackground'
          ? 'profile_bg'
          : slot == 'profileFrame'
              ? 'profile_frame'
              : slot == 'chatBubble'
                  ? 'chat_bubble'
                  : slot == 'entryStrip'
                      ? 'entry_strip'
                      : slot == 'mainBadge'
                          ? 'main_badge'
                          : slot;
      for (final name in <String>{
        'vip_v${lvl}_$snake',
        'vip_v${lvl}_$slot',
        'vip_${lvl}_$snake',
        'vip_${lvl}_$slot',
      }) {
        out.add(Uri.parse('$_githubRawBase/vip/$name.webp'));
        out.add(Uri.parse('$_githubRawBase/vip/$name.png'));
      }
    } else if (k.startsWith('gifts.')) {
      final parts = k.split('.');
      final id = parts.length >= 2 ? parts[1] : '';
      if (id.isNotEmpty) {
        out.add(Uri.parse('$_githubRawBase/gifts/gift_${id}_icon.webp'));
        out.add(Uri.parse('$_githubRawBase/gifts/gift_${id}_icon.png'));
        out.add(Uri.parse('$_githubRawBase/gifts/$id.webp'));
        out.add(Uri.parse('$_githubRawBase/gifts/$id.png'));
      }
    }
    return out;
  }

  static Future<Uri?> _loadRemoteUrl(String key, {http.Client? client}) async {
    final c = client ?? _sharedClient;
    for (final candidate in _candidateKeys(key)) {
      final mem = _resolvedMem[candidate];
      if (mem != null) return mem;
      try {
        final response = await c
            .get(endpoint(candidate))
            .timeout(const Duration(seconds: 4));
        if (response.statusCode != 200) continue;
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) continue;
        final asset = decoded['asset'];
        if (asset is! Map) continue;
        final uri = _parseAssetUri(_extractRawAssetUrl(asset));
        if (uri != null) {
          _resolvedMem[key] = uri;
          _resolvedMem[candidate] = uri;
          return uri;
        }
      } catch (_) {}
    }
    for (final ghUri in _githubFallbackUris(key)) {
      try {
                final head = await c.head(ghUri).timeout(const Duration(milliseconds: 1200));
        if (head.statusCode == 200) {
          _resolvedMem[key] = ghUri;
          return ghUri;
        }
      } catch (_) {}
    }
    _cache.remove(key);
    return null;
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

    static String levelMainBadge(String metric, int level) {
    final bucket = _levelBucket(metric, level) ?? '1';
    return 'levels.$metric.$bucket.mainBadge';
  }

  static String levelMiniBadge(String metric, int level) {
    final bucket = _levelBucket(metric, level) ?? '1';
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
