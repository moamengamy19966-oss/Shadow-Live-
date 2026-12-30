import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/assets/shadow_asset_registry.dart';
import '../../room/widgets/cosmetic_effect_widgets.dart';
import '../services/reward_inventory_service.dart';

class MyItemsScreen extends StatefulWidget {
  const MyItemsScreen({super.key, this.initialType});

  final String? initialType;

  @override
  State<MyItemsScreen> createState() => _MyItemsScreenState();
}

class _MyItemsScreenState extends State<MyItemsScreen>
    with SingleTickerProviderStateMixin {
  final RewardInventoryService _service = RewardInventoryService();
  late final TabController _tabs;
  Timer? _clock;

  static String? _cachedUid;
  static List<MyItemReward> _cachedItems = const <MyItemReward>[];

  late bool _loading =
      _cachedUid == null || _cachedUid != FirebaseAuth.instance.currentUser?.uid;
  String? _error;
  String? _changingDocId;
  late List<MyItemReward> _items =
      _loading ? const <MyItemReward>[] : _cachedItems;

  static const _sections = <String>[
    'frame',
    'entrance',
    'voice_wave',
    'room_background',
    'level_privileges',
  ];

  static const _labels = <String>[
    'الإطارات',
    'الدخوليات',
    'الموجات الصوتية',
    'خلفيات البروفايل',
    'امتيازات المستوى',
  ];

  static const _levelPrivilegeTypes = <String>{
    'wealth_badge',
    'upgrade_announcement',
    'chat_bubble',
    'support_bar',
    'gift_privilege',
    'entry_bar',
    'vehicle',
  };

  static int _sectionIndexForType(String? type) {
    final normalized = type?.trim() ?? '';
    if (normalized == 'profile_background') {
      return _sections.indexOf('room_background');
    }
    if (_levelPrivilegeTypes.contains(normalized)) {
      return _sections.indexOf('level_privileges');
    }
    return _sections.indexOf(normalized);
  }

  @override
  void initState() {
    super.initState();
    final initialIndex = _sectionIndexForType(widget.initialType);
    _tabs = TabController(
      length: _sections.length,
      vsync: this,
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
    );
    _load(silent: !_loading);
    _clock = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _tabs.dispose();
    _service.close();
    super.dispose();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>?> _getCachedOrServerDoc(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      final cached = await ref.get(const GetOptions(source: Source.cache));
      if (cached.exists) return cached;
    } catch (_) {}
    try {
      return await ref.get();
    } catch (_) {
      return null;
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _items.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      unawaited(ShadowAssetRegistry.preloadAll());

      final results = await Future.wait<dynamic>([
        _service.load().catchError((_) => _cachedItems),
        if (uid.isNotEmpty)
          _getCachedOrServerDoc(
            FirebaseFirestore.instance.collection('users').doc(uid),
          )
        else
          Future<DocumentSnapshot<Map<String, dynamic>>?>.value(null),
        if (uid.isNotEmpty)
          _getCachedOrServerDoc(
            FirebaseFirestore.instance.collection('public_profiles').doc(uid),
          )
        else
          Future<DocumentSnapshot<Map<String, dynamic>>?>.value(null),
      ]);

      final items = results[0] as List<MyItemReward>;
      final vipItems = <MyItemReward>[];
      try {
        int lvl = 0;
        int vipEndsAtMs = 0;
        String savedFrame = '';
        String savedEntry = '';
        String savedBubble = '';
        String savedBg = '';

        if (uid.isNotEmpty) {
          final uDoc = results[1] as DocumentSnapshot<Map<String, dynamic>>?;
          final pDoc = results[2] as DocumentSnapshot<Map<String, dynamic>>?;
          final uData = uDoc?.data() ?? const <String, dynamic>{};
          final pData = pDoc?.data() ?? const <String, dynamic>{};
          lvl = ((uData['vipLevel'] ?? pData['vipLevel'] ?? 0) as num).toInt();
          vipEndsAtMs =
              ((uData['vipExpiresAtMs'] ?? pData['vipExpiresAtMs'] ?? 0) as num)
                  .toInt();
          savedFrame = (uData['activeProfileFrameAssetKey'] ??
                  uData['equippedFrameKey'] ??
                  pData['activeProfileFrameAssetKey'] ??
                  pData['equippedFrameKey'] ??
                  '')
              .toString()
              .trim();
          savedEntry = (uData['activeEntranceAssetKey'] ??
                  uData['equippedEntryKey'] ??
                  pData['activeEntranceAssetKey'] ??
                  pData['equippedEntryKey'] ??
                  '')
              .toString()
              .trim();
          savedBubble = (uData['activeChatBubbleAssetKey'] ??
                  uData['equippedBubbleKey'] ??
                  pData['activeChatBubbleAssetKey'] ??
                  pData['equippedBubbleKey'] ??
                  '')
              .toString()
              .trim();
          savedBg = (uData['activeRoomBackgroundAssetKey'] ??
                  uData['equippedProfileBackgroundKey'] ??
                  uData['equippedBgKey'] ??
                  pData['equippedProfileBackgroundKey'] ??
                  '')
              .toString()
              .trim();
        }
        if (lvl > 0) {
          final hasExpiry =
              vipEndsAtMs > DateTime.now().millisecondsSinceEpoch;
          for (int v = lvl; v >= 1; v--) {
            final frameKey = ShadowAssetKeys.vipProfileFrame(v);
            final entryKey = ShadowAssetKeys.vipEntryStrip(v);
            final bubbleKey = ShadowAssetKeys.vipChatBubble(v);
            final bgKey = ShadowAssetKeys.vipProfileBackground(v);

            vipItems.addAll([
              MyItemReward(
                docId: 'vip_${v}_frame',
                rewardId: 'vip_${v}_frame',
                type: 'frame',
                nameAr: 'إطار VIP $v',
                assetKey: frameKey,
                imageUrl: '',
                permanent: !hasExpiry,
                expiresAtMs: hasExpiry ? vipEndsAtMs : 0,
                expired: false,
                active: savedFrame.isNotEmpty
                    ? savedFrame == frameKey
                    : (v == lvl &&
                        items.every((e) => !(e.type == 'frame' && e.active))),
              ),
              MyItemReward(
                docId: 'vip_${v}_entry',
                rewardId: 'vip_${v}_entry',
                type: 'entrance',
                nameAr: 'شريط دخول VIP $v',
                assetKey: entryKey,
                imageUrl: '',
                permanent: !hasExpiry,
                expiresAtMs: hasExpiry ? vipEndsAtMs : 0,
                expired: false,
                active: savedEntry.isNotEmpty
                    ? savedEntry == entryKey
                    : (v == lvl &&
                        items.every(
                          (e) => !(e.type == 'entrance' && e.active),
                        )),
              ),
              MyItemReward(
                docId: 'vip_${v}_bubble',
                rewardId: 'vip_${v}_bubble',
                type: 'chat_bubble',
                nameAr: 'فقاعة دردشة VIP $v',
                assetKey: bubbleKey,
                imageUrl: '',
                permanent: !hasExpiry,
                expiresAtMs: hasExpiry ? vipEndsAtMs : 0,
                expired: false,
                active: savedBubble.isNotEmpty
                    ? savedBubble == bubbleKey
                    : (v == lvl &&
                        items.every(
                          (e) => !(e.type == 'chat_bubble' && e.active),
                        )),
              ),
              MyItemReward(
                docId: 'vip_${v}_bg',
                rewardId: 'vip_${v}_bg',
                type: 'room_background',
                nameAr: 'خلفية بروفايل VIP $v',
                assetKey: bgKey,
                imageUrl: '',
                permanent: !hasExpiry,
                expiresAtMs: hasExpiry ? vipEndsAtMs : 0,
                expired: false,
                active: savedBg.isNotEmpty
                    ? savedBg == bgKey
                    : (v == lvl &&
                        items.every(
                          (e) => !(e.type == 'room_background' && e.active),
                        )),
              ),
            ]);
          }
        }
      } catch (_) {}
      if (!mounted) return;
      final existingKeys = items.map((e) => e.assetKey).toSet();
      final merged = <MyItemReward>[
        ...vipItems.where((v) => !existingKeys.contains(v.assetKey)),
        ...items,
      ];
      if (uid.isNotEmpty) {
        _cachedUid = uid;
        _cachedItems = merged;
      }
      setState(() {
        _items = merged;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items.isEmpty && !silent) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
      }
    }
  }

  String _title(MyItemReward item) {
    if (item.nameAr.trim().isNotEmpty) return item.nameAr.trim();
    switch (item.type) {
      case 'frame':
        return 'إطار';
      case 'entrance':
        return 'دخولية';
      case 'voice_wave':
        return 'موجة صوتية';
      case 'room_background':
        return 'خلفية البروفايل';
      case 'wealth_badge':
        return 'شعار الثروة';
      case 'upgrade_announcement':
        return 'إعلان الترقية';
      case 'chat_bubble':
        return 'فقاعة الدردشة';
      case 'support_bar':
        return 'شريط الدعم';
      case 'gift_privilege':
        return 'تأثير إرسال هدية الامتياز';
      case 'entry_bar':
        return 'شريط الدخول';
      case 'vehicle':
        return 'المركبة';
      default:
        return 'مقتنى';
    }
  }

  IconData _icon(String type) {
    switch (type) {
      case 'frame':
        return Icons.account_circle_rounded;
      case 'entrance':
        return Icons.auto_awesome_rounded;
      case 'voice_wave':
        return Icons.graphic_eq_rounded;
      case 'room_background':
        return Icons.portrait_rounded;
      case 'wealth_badge':
        return Icons.workspace_premium_rounded;
      case 'upgrade_announcement':
        return Icons.campaign_rounded;
      case 'chat_bubble':
        return Icons.chat_bubble_rounded;
      case 'support_bar':
        return Icons.star_rate_rounded;
      case 'gift_privilege':
        return Icons.card_giftcard_rounded;
      case 'entry_bar':
        return Icons.login_rounded;
      case 'vehicle':
        return Icons.directions_car_filled_rounded;
      case 'level_privileges':
        return Icons.auto_awesome_rounded;
      default:
        return Icons.inventory_2_rounded;
    }
  }

  String _remaining(MyItemReward item) {
    if (item.docId.startsWith('vip_')) return 'مفعّل مع VIP';
    if (item.permanent) return 'دائم';
    final seconds = item.remainingSeconds();
    if (seconds <= 0) return 'منتهية';
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (days > 0) {
      return hours > 0 ? 'متبقي $days يوم $hours ساعة' : 'متبقي $days يوم';
    }
    if (hours > 0) {
      return minutes > 0
          ? 'متبقي $hours ساعة $minutes دقيقة'
          : 'متبقي $hours ساعة';
    }
    final shownMinutes = minutes < 1 ? 1 : minutes;
    return 'متبقي $shownMinutes دقيقة';
  }

  Future<void> _saveEquippedFields(String uid, Map<String, dynamic> data) async {
    if (uid.isEmpty || data.isEmpty) return;
    await Future.wait<void>([
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set(data, SetOptions(merge: true)),
      FirebaseFirestore.instance
          .collection('public_profiles')
          .doc(uid)
          .set(data, SetOptions(merge: true)),
    ]);
  }

  void _applyLocalActiveState(MyItemReward item, bool nextActive) {
    final updated = _items
        .map(
          (e) => e.type != item.type
              ? e
              : MyItemReward(
                  docId: e.docId,
                  rewardId: e.rewardId,
                  type: e.type,
                  nameAr: e.nameAr,
                  assetKey: e.assetKey,
                  imageUrl: e.imageUrl,
                  permanent: e.permanent,
                  expiresAtMs: e.expiresAtMs,
                  expired: e.expired,
                  active: e.docId == item.docId ? nextActive : false,
                ),
        )
        .toList(growable: false);
    _cachedItems = updated;
    setState(() => _items = updated);
  }

  Map<String, dynamic> _equippedPayloadFor(MyItemReward item, bool nextActive) {
    final keyVal = nextActive ? item.assetKey : '';
    final urlVal = nextActive ? item.imageUrl : '';
    final permVal = nextActive && item.permanent;
    final expVal = nextActive ? item.expiresAtMs : 0;
    final t = item.type.toLowerCase();
    final k = item.assetKey.toLowerCase();

    if (t == 'frame' || k.contains('frame')) {
      return <String, dynamic>{
        'equippedFrameKey': keyVal,
        'activeProfileFrameAssetKey': keyVal,
        'activeProfileFrameImageUrl': urlVal,
        'activeProfileFramePermanent': permVal,
        'activeProfileFrameExpiresAtMs': expVal,
      };
    }
    if (t == 'chat_bubble' || t.contains('bubble') || k.contains('bubble')) {
      return <String, dynamic>{
        'equippedBubbleKey': keyVal,
        'activeChatBubbleAssetKey': keyVal,
        'activeChatBubbleImageUrl': urlVal,
        'activeChatBubblePermanent': permVal,
        'activeChatBubbleExpiresAtMs': expVal,
      };
    }
    if (t == 'support_bar' || t.contains('support') || k.contains('support')) {
      return <String, dynamic>{
        'equippedSupportStripKey': keyVal,
        'activeGiftBannerAssetKey': keyVal,
        'activeGiftBannerImageUrl': urlVal,
        'activeGiftBannerPermanent': permVal,
        'activeGiftBannerExpiresAtMs': expVal,
      };
    }
    if (t == 'wealth_badge' ||
        t.contains('crest') ||
        t.contains('emblem') ||
        k.contains('wealth_badge') ||
        k.contains('crest')) {
      return <String, dynamic>{
        'equippedWealthCrestKey': keyVal,
        'activeWealthBadgeAssetKey': keyVal,
        'activeWealthBadgeImageUrl': urlVal,
        'activeWealthBadgePermanent': permVal,
        'activeWealthBadgeExpiresAtMs': expVal,
      };
    }
    if (t == 'entrance' ||
        t == 'entry_bar' ||
        t == 'vehicle' ||
        t.contains('entry') ||
        t.contains('vehicle') ||
        k.contains('entry') ||
        k.contains('vehicle')) {
      return <String, dynamic>{
        'equippedEntryKey': keyVal,
        'activeEntranceAssetKey': keyVal,
        'activeEntranceImageUrl': urlVal,
        'activeEntrancePermanent': permVal,
        'activeEntranceExpiresAtMs': expVal,
      };
    }
    if (t == 'voice_wave' || k.contains('voice_wave')) {
      return <String, dynamic>{
        'activeVoiceWaveAssetKey': keyVal,
        'activeVoiceWaveImageUrl': urlVal,
        'activeVoiceWavePermanent': permVal,
        'activeVoiceWaveExpiresAtMs': expVal,
      };
    }
    if (t == 'room_background' || t == 'profile_background') {
      return <String, dynamic>{
        'equippedBgKey': keyVal,
        'equippedProfileBackgroundKey': keyVal,
        'activeRoomBackgroundAssetKey': keyVal,
        'activeRoomBackgroundImageUrl': urlVal,
        'activeRoomBackgroundPermanent': permVal,
        'activeRoomBackgroundExpiresAtMs': expVal,
      };
    }
    if (t == 'gift_privilege' || t.contains('gift') || k.contains('gift')) {
      return <String, dynamic>{
        'equippedGiftSendEffectKey': keyVal,
        'activeGiftPrivilegeAssetKey': keyVal,
        'activeGiftPrivilegeImageUrl': urlVal,
        'activeGiftPrivilegePermanent': permVal,
        'activeGiftPrivilegeExpiresAtMs': expVal,
      };
    }
    if (t == 'upgrade_announcement' ||
        t.contains('upgrade') ||
        t.contains('promo')) {
      return <String, dynamic>{
        'equippedPromotionBannerKey': keyVal,
        'activeUpgradeAnnouncementAssetKey': keyVal,
        'activeUpgradeAnnouncementImageUrl': urlVal,
        'activeUpgradeAnnouncementPermanent': permVal,
        'activeUpgradeAnnouncementExpiresAtMs': expVal,
      };
    }
    return const <String, dynamic>{};
  }
  Future<void> _toggle(MyItemReward item) async {
    if (_changingDocId != null || item.expired) return;
    final nextActive = !item.active;
    final previousItems = _items;

    _applyLocalActiveState(item, nextActive);
    setState(() => _changingDocId = item.docId);

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (!item.docId.startsWith('vip_')) {
        await _service.setActive(item, active: nextActive);
      }
      final payload = _equippedPayloadFor(item, nextActive);
      if (payload.isNotEmpty) {
        await _saveEquippedFields(uid, payload);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !nextActive
                ? 'تم إلغاء استخدام ${_title(item)}'
                : 'تم تفعيل ${_title(item)}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _cachedItems = previousItems;
      setState(() => _items = previousItems);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تغيير الحالة: $e')),
      );
    } finally {
      if (mounted) setState(() => _changingDocId = null);
    }
  }

    Widget _preview(MyItemReward item) {
    if (item.type == 'frame' &&
        usesAnimatedProfileFramePoc(item.assetKey)) {
      return AnimatedProfileFrameVisual(
        assetKey: item.assetKey,
        imageUrl: item.imageUrl,
      );
    }
    if (item.imageUrl.trim().isNotEmpty || item.assetKey.trim().isNotEmpty) {
      return Stack(
        alignment: Alignment.center,
        children: [
          _fallbackPreview(item),
          Positioned.fill(
            child: CosmeticAssetVisual(
              assetKey: item.assetKey,
              imageUrl: item.imageUrl,
              fallbackAssetKey: item.assetKey,
              fit: BoxFit.contain,
            ),
          ),
        ],
      );
    }
    return _fallbackPreview(item);
  }

  Widget _fallbackPreview(MyItemReward item) => Center(
        child: Icon(
          _icon(item.type),
          size: 68,
          color: const Color(0xFFBFA5FF),
        ),
      );

  Widget _card(MyItemReward item) {
    final changing = _changingDocId == item.docId;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF17181D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: item.active
              ? const Color(0xFF7D5CFF)
              : Colors.white.withValues(alpha: .08),
          width: item.active ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: item.expired || changing ? null : () => _toggle(item),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: _preview(item)),
                    if (item.active)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF5B2BFF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'تم الارتداء',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    if (changing)
                      const Positioned.fill(
                        child: ColoredBox(
                          color: Color(0x66000000),
                          child: Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFFFFD54A),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _title(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: item.expired ? Colors.white38 : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _remaining(item),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: item.expired
                      ? Colors.redAccent.withValues(alpha: .8)
                      : Colors.white54,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabBody(String section) {
    final items = _items
        .where(
          (item) => section == 'level_privileges'
              ? _levelPrivilegeTypes.contains(item.type)
              : item.type == section,
        )
        .toList(growable: false);
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _icon(section),
                size: 56,
                color: Colors.white24,
              ),
              const SizedBox(height: 12),
              const Text(
                'ما عندك مقتنيات بهذا القسم حاليًا',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: .78,
        ),
        itemCount: items.length,
        itemBuilder: (_, index) => _card(items[index]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF111214),
        appBar: AppBar(
          backgroundColor: const Color(0xFF111214),
          foregroundColor: Colors.white,
          title: const Text(
            'مقتنياتي',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: [
            IconButton(
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white54,
            indicatorColor: const Color(0xFF7D5CFF),
            indicatorWeight: 3,
            tabs: _labels.map((label) => Tab(text: label)).toList(),
          ),
        ),
        body: _loading
            ? const Center(
                child: CircularProgressIndicator(
                  color: Color(0xFF7D5CFF),
                ),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'تعذر تحميل مقتنياتك\n$_error',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => _load(),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    ),
                  )
                : TabBarView(
                    controller: _tabs,
                    children: _sections.map(_tabBody).toList(),
                  ),
      ),
    );
  }
}
