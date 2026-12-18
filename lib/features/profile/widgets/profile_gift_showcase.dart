import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/assets/shadow_asset_registry.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// The existing public gift showcase, shared by public and own profiles.
///
/// This is intentionally NOT the wallet ledger or a complete gift history:
/// only items the gift backend published in public_gift_showcases are shown.
/// One bounded Firestore listener per visible showcase; no per-gift lookups.
class ProfileGiftShowcase extends StatefulWidget {
  const ProfileGiftShowcase({
    super.key,
    required this.userId,
  });

  final String userId;

  @override
  State<ProfileGiftShowcase> createState() => _ProfileGiftShowcaseState();
}

class _ProfileGiftShowcaseState extends State<ProfileGiftShowcase> {
  late Stream<QuerySnapshot<Map<String, dynamic>>> _itemsStream;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant ProfileGiftShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) _bind();
  }

  void _bind() {
    // Same collection, order and 60-item cap used by the former public tab.
    _itemsStream = FirebaseFirestore.instance
        .collection('public_gift_showcases')
        .doc(widget.userId)
        .collection('items')
        .orderBy('updatedAt', descending: true)
        .limit(60)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      // Clear the old stream snapshot if a different account is displayed.
      // A reused profile route must never briefly show the prior user's gifts.
      key: ValueKey<String>(widget.userId),
      stream: _itemsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _ShowcaseMessage(
            icon: Icons.wifi_off_rounded,
            title: 'تعذر عرض الهدايا الآن',
            description: 'تحقق من اتصال الإنترنت وأعد فتح تبويب الهدايا.',
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFFFD54A)),
          );
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return const _ShowcaseMessage(
            icon: Icons.card_giftcard_rounded,
            title: 'لا توجد هدايا معروضة بعد',
            description: 'هنا تظهر الهدايا العامة فقط، وليس سجل محفظتك الخاص.',
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth < 350
                ? 2
                : constraints.maxWidth >= 700
                    ? 4
                    : 3;
            return GridView.builder(
              key: const Key('profile-public-gift-grid'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: .78,
              ),
              itemCount: docs.length,
              itemBuilder: (context, index) {
                final itemData = Map<String, dynamic>.from(docs[index].data());
                itemData.putIfAbsent('giftId', () => docs[index].id);
                return _GiftTile(data: itemData);

              },
            );
          },
        );
      },
    );
  }
}

class _ShowcaseMessage extends StatelessWidget {
  const _ShowcaseMessage({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
          decoration: BoxDecoration(
            color: const Color(0xFF101522),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0x44FFD54A)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: const Color(0xFFFFD54A), size: 42),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GiftTile extends StatelessWidget {
  const _GiftTile({required this.data});
  final Map<String, dynamic> data;

  static Future<Map<String, Map<String, String>>>? _catalogFuture;

    static Future<Map<String, Map<String, String>>> _loadGiftCatalogLookup() {
    return _catalogFuture ??= () async {
      final map = <String, Map<String, String>>{};
      void absorb(dynamic item, {String fallbackId = ''}) {
        if (item is! Map) return;
        final id = '${item['id'] ?? item['giftId'] ?? fallbackId}'.trim();
        final name = '${item['nameAr'] ?? item['name'] ?? item['title'] ?? ''}'.trim();
        final img = '${item['imageUrl'] ?? item['iconUrl'] ?? item['previewUrl'] ?? item['mediaUrl'] ?? ''}'.trim();
        final key = '${item['assetKey'] ?? (id.isNotEmpty ? 'gifts.$id.icon' : '')}'.trim();
        final entry = <String, String>{'imageUrl': img, 'assetKey': key};
        if (id.isNotEmpty) map[id] = entry;
        if (name.isNotEmpty) map['name:$name'] = entry;
      }

      try {
        final base = Uri.parse(
          ShadowAssetRegistry.apiBase.trim().isEmpty
              ? ShadowAssetRegistry.fallbackApiBase
              : ShadowAssetRegistry.apiBase.trim(),
        );
        final res = await http
            .get(base.resolve('/api/gifts/catalog'))
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final rawList = decoded is List
              ? decoded
              : (decoded is Map ? (decoded['gifts'] ?? decoded['items']) : null);
          if (rawList is List) {
            for (final item in rawList) {
              absorb(item);
            }
          }
        }
      } catch (_) {}

      try {
        final giftsSnap =
            await FirebaseFirestore.instance.collection('gifts').limit(150).get();
        for (final doc in giftsSnap.docs) {
          absorb(doc.data(), fallbackId: doc.id);
        }
      } catch (_) {}

      if (map.isEmpty) _catalogFuture = null;
      return map;
    }();
  }

  static String _resolveFullUrl(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '';
    final parsed = Uri.tryParse(clean);
    if (parsed == null) return '';
    if (parsed.hasScheme) return parsed.toString();
    final base = Uri.parse(
      ShadowAssetRegistry.apiBase.trim().isEmpty
          ? ShadowAssetRegistry.fallbackApiBase
          : ShadowAssetRegistry.apiBase.trim(),
    );
    return base.resolveUri(parsed).toString();
  }

  @override
  Widget build(BuildContext context) {
    final name = (data['name'] ?? data['giftName'] ?? 'هدية').toString();
    final rawCount = data['count'];
    final count = rawCount is num ? rawCount.toInt() : 1;
    final giftId = (data['giftId'] ?? data['id'] ?? '').toString().trim();
    final directImageUrl = (data['imageUrl'] ??
            data['giftImageUrl'] ??
            data['iconUrl'] ??
            data['previewUrl'] ??
            data['mediaUrl'] ??
            '')
        .toString()
        .trim();
    final directAssetKey =
        (data['assetKey'] ?? data['giftAssetKey'] ?? '').toString().trim();

    final k = '${directAssetKey.toLowerCase()} ${giftId.toLowerCase()} ${name.toLowerCase()}';
    String emoji = (data['emoji'] ?? '').toString().trim();
    if (emoji.isEmpty) {
      if (k.contains('coffee') || k.contains('قهوة')) emoji = '☕';
      else if (k.contains('rose') || k.contains('ورد')) emoji = '🌹';
      else if (k.contains('heart') || k.contains('قلب')) emoji = '❤️';
      else if (k.contains('choc') || k.contains('شوكول')) emoji = '🍫';
      else if (k.contains('crown') || k.contains('تاج')) emoji = '👑';
      else if (k.contains('ring') || k.contains('خاتم') || k.contains('ألماس')) emoji = '💍';
      else if (k.contains('dragon') || k.contains('تنين')) emoji = '🐉';
      else if (k.contains('galaxy') || k.contains('مجرة')) emoji = '🌌';
      else if (k.contains('plane') || k.contains('jet') || k.contains('طائر')) emoji = '✈️';
      else if (k.contains('castle') || k.contains('palace') || k.contains('قصر')) emoji = '🏰';
      else if (k.contains('car') || k.contains('سيار')) emoji = '🏎️';
      else if (k.contains('lion') || k.contains('أسد')) emoji = '🦁';
      else if (k.contains('rocket') || k.contains('صاروخ')) emoji = '🚀';
      else if (k.contains('yacht') || k.contains('يخت')) emoji = '🛥️';
    }

    Widget fallback() => emoji.isNotEmpty
        ? Text(emoji, style: const TextStyle(fontSize: 34))
        : const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFD54A), size: 42);

    Widget buildFromKeyOrFallback(String key) {
      if (key.isEmpty) return fallback();
      return FutureBuilder<Uri?>(
        future: ShadowAssetRegistry.remoteUrl(key),
        builder: (context, snapshot) {
          final uri = snapshot.data;
          if (uri == null) return fallback();
          final full = _resolveFullUrl(uri.toString());
          if (full.isEmpty) return fallback();
          return Image.network(
            full,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallback(),
          );
        },
      );
    }

    final Widget image = FutureBuilder<Map<String, Map<String, String>>>(
      future: _loadGiftCatalogLookup(),
      builder: (context, catSnap) {
        final catalog = catSnap.data ?? const <String, Map<String, String>>{};
        final fromCat = catalog[giftId] ?? catalog['name:$name'];
        final resolvedUrl = _resolveFullUrl(
          directImageUrl.isNotEmpty
              ? directImageUrl
              : (fromCat?['imageUrl'] ?? ''),
        );
        final resolvedKey = directAssetKey.isNotEmpty
            ? directAssetKey
            : (fromCat?['assetKey'] ??
                (giftId.isNotEmpty ? 'gifts.$giftId.icon' : ''));

        if (resolvedUrl.isNotEmpty) {
          return Image.network(
            resolvedUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => buildFromKeyOrFallback(resolvedKey),
          );
        }
        return buildFromKeyOrFallback(resolvedKey);
      },
    );

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF101522),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Expanded(child: Center(child: image)),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '×${count < 0 ? 0 : count}',
            style: const TextStyle(
              color: Color(0xFFFFD54A),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
