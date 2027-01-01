import 'dart:async';
import 'dart:collection';
import 'package:cloud_firestore/cloud_firestore.dart';


import 'package:flutter/material.dart';

import 'cosmetic_effect_widgets.dart';
import 'legendary_gift_visual.dart';

/// Presentation only. Entitlements and selection are decided by the existing
/// server-side entrance event, never by a filename or the viewer.
bool isVehicleEntranceAsset({required String assetKey, String imageUrl = ''}) {
  final key = assetKey.trim().toLowerCase();
  if (key == 'mysterious.vehicle' || key.endsWith('.vehicle')) return true;
  final path = Uri.tryParse(imageUrl)?.path.toLowerCase() ?? '';
  final fileName = path.split('/').last;
  return fileName.contains('_vehicle.') ||
      fileName.startsWith('vehicle_');
}

class RoomVisualEffect {
  const RoomVisualEffect({
    required this.eventId,
    required this.kind,
    required this.mode,
    required this.assetKey,
    required this.imageUrl,
    this.fallbackAssetKey = '',
    required this.durationMs,
    required this.recipientUids,
    this.size = 0,
    this.quantity = 1,
    this.comboCount = 1,
    this.displayName = '',
    this.profileImageUrl = '',
    this.badgeLabel = '',
    this.levelLabel = '',
  });

  final String eventId;
  final String kind;
  final String mode;
  final String assetKey;
  final String imageUrl;
  final String fallbackAssetKey;
  final int durationMs;
  final List<String> recipientUids;
  final int size;
  final int quantity;
  final int comboCount;
  final String displayName;
  final String profileImageUrl;
  final String badgeLabel;
  final String levelLabel;

  bool get isVehicleEntrance =>
      kind == 'entrance' &&
      isVehicleEntranceAsset(assetKey: assetKey, imageUrl: imageUrl);
}

class RoomEffectCoordinator extends ChangeNotifier {
  RoomEffectCoordinator({
    Future<void> Function(String assetKey)? playEffectSound,
    Future<void> Function()? stopEffectSounds,
  })  : _playEffectSound = playEffectSound,
        _stopEffectSounds = stopEffectSounds;

  static const int maxCinematicQueue = 8;
  static const int maxParallelSeatEffects = 8;
  static const int maxSeenEvents = 96;

  final Queue<RoomVisualEffect> _cinematicQueue =
      Queue<RoomVisualEffect>();
  final LinkedHashMap<String, RoomVisualEffect> _seatEffects =
      LinkedHashMap<String, RoomVisualEffect>();
  final Map<String, int> _seatExpiresAtMs = <String, int>{};
  final LinkedHashSet<String> _seenEventIds = LinkedHashSet<String>();

  RoomVisualEffect? _currentCinematic;
  RoomVisualEffect? _currentRoomJoin;
  Timer? _roomJoinTimer;
  Timer? _cinematicTimer;
  Timer? _seatCleanupTimer;
    final Map<String, int> _giftComboCounts = <String, int>{};
  final Map<String, int> _giftComboUpdatedAtMs = <String, int>{};
  RoomVisualEffect? _activeComboBanner;
  Timer? _comboBannerTimer;
  RoomVisualEffect? get activeComboBanner => _activeComboBanner;
  bool _visualEnabled = true;
  bool _effectSoundEnabled = true;
  final Future<void> Function(String assetKey)? _playEffectSound;
  final Future<void> Function()? _stopEffectSounds;

  RoomVisualEffect? get currentCinematic => _currentCinematic;
  RoomVisualEffect? get currentRoomJoin => _currentRoomJoin;
  bool get visualEnabled => _visualEnabled;
  bool get effectSoundEnabled => _effectSoundEnabled;

  RoomVisualEffect? seatEffectFor(String uid) =>
      _visualEnabled ? _seatEffects[uid.trim()] : null;

  void setPreferences({
    required bool visualEnabled,
    required bool effectSoundEnabled,
  }) {
    final visualChanged = _visualEnabled != visualEnabled;
    final soundChanged = _effectSoundEnabled != effectSoundEnabled;
    _visualEnabled = visualEnabled;
    _effectSoundEnabled = effectSoundEnabled;
    if (visualChanged && !visualEnabled) {
      _clearVisualState();
    }
    if (soundChanged && !effectSoundEnabled) {
      final stop = _stopEffectSounds;
      if (stop != null) unawaited(stop());
    }
  }

  bool _markSeen(String eventId) {
    final id = eventId.trim();
    if (id.isEmpty || _seenEventIds.contains(id)) return false;
    _seenEventIds.add(id);
    while (_seenEventIds.length > maxSeenEvents) {
      _seenEventIds.remove(_seenEventIds.first);
    }
    return true;
  }

  void ingestRoomJoin(Map<String, dynamic>? raw) {
    if (raw == null) return;
    final id = (raw['id'] ?? '').toString().trim();
    if (id.isEmpty || !_markSeen('join:$id')) return;
    if (!_visualEnabled) return;

    final joinedAtMs = (raw['joinedAtMs'] as num?)?.toInt() ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (joinedAtMs > 0 &&
        (nowMs - joinedAtMs).abs() > 10000) {
      return;
    }
    final mysterious = raw['mysteriousMode'] == true;
    final vipLevel = mysterious ? 0 : (raw['vipLevel'] as num?)?.toInt() ?? 0;
    _roomJoinTimer?.cancel();
    _currentRoomJoin = RoomVisualEffect(
      eventId: id,
      kind: 'room_join',
      mode: 'strip',
      assetKey: '',
      imageUrl: '',
      durationMs: 2800,
      recipientUids: [
        if ((raw['senderUid'] ?? '').toString().trim().isNotEmpty)
          (raw['senderUid'] ?? '').toString().trim(),
      ],
      displayName: mysterious
          ? 'الشخص الغامض'
          : (raw['displayName'] ?? 'مستخدم MEMO LIVE').toString(),
      profileImageUrl: mysterious
          ? ''
          : (raw['profileImageUrl'] ?? '').toString(),
      badgeLabel: 'دخل الغرفة',
      levelLabel: vipLevel > 0 ? 'VIP $vipLevel' : '',
    );
        notifyListeners();
    _roomJoinTimer = Timer(const Duration(milliseconds: 2800), () {
      _roomJoinTimer = null;
      _currentRoomJoin = null;
      notifyListeners();
    });
    final senderUid = (raw['senderUid'] ?? '').toString().trim();
    if (!mysterious && senderUid.isNotEmpty) {
      unawaited(_triggerUserJoinCosmetics(
        eventId: id,
        uid: senderUid,
        displayName: (raw['displayName'] ?? 'مستخدم MEMO LIVE').toString(),
        profileImageUrl: (raw['profileImageUrl'] ?? '').toString(),
        vipLevel: vipLevel,
        rawPromo: (raw['promotionBannerAssetKey'] ??
                raw['equippedPromotionBannerKey'] ??
                '')
            .toString()
            .trim(),
        rawEntry: (raw['equippedEntryKey'] ?? '').toString().trim(),
      ));
    }
  }

  Future<void> _triggerUserJoinCosmetics({
    required String eventId,
    required String uid,
    required String displayName,
    required String profileImageUrl,
    required int vipLevel,
    required String rawPromo,
    required String rawEntry,
  }) async {
    String promoKey = rawPromo;
    String entryKey = rawEntry;
    if (promoKey.isEmpty || entryKey.isEmpty) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('public_profiles')
            .doc(uid)
            .get();
        final d = snap.data() ?? const <String, dynamic>{};
        if (promoKey.isEmpty) {
          promoKey =
              (d['equippedPromotionBannerKey'] ?? '').toString().trim();
        }
        if (entryKey.isEmpty) {
          entryKey = (d['equippedEntryKey'] ?? '').toString().trim();
        }
      } catch (_) {}
    }
    if (promoKey.isNotEmpty) {
      _enqueueCinematic(
        RoomVisualEffect(
          eventId: 'promo:$eventId',
          kind: 'entrance',
          mode: 'cinematic',
          assetKey: promoKey,
          imageUrl: '',
          durationMs: 4200,
          recipientUids: <String>[uid],
          displayName: displayName,
          profileImageUrl: profileImageUrl,
          badgeLabel: 'إعلان الترقية',
          levelLabel: vipLevel > 0 ? 'VIP $vipLevel' : '',
        ),
      );
    } else if (entryKey.isNotEmpty) {
      _enqueueCinematic(
        RoomVisualEffect(
          eventId: 'entry:$eventId',
          kind: 'entrance',
          mode: 'cinematic',
          assetKey: entryKey,
          imageUrl: '',
          durationMs: 4200,
          recipientUids: <String>[uid],
          displayName: displayName,
          profileImageUrl: profileImageUrl,
          badgeLabel: 'دخل الغرفة',
          levelLabel: vipLevel > 0 ? 'VIP $vipLevel' : '',
        ),
      );
    }
  }

  void ingestEntrance(Map<String, dynamic>? raw) {
    if (raw == null) return;
    final eventId = (raw['eventId'] ?? '').toString().trim();
    if (!_markSeen('entrance:$eventId')) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final eventAtMs = (raw['eventAtMs'] as num?)?.toInt() ?? 0;
    final rewardExpiresAtMs =
        (raw['rewardExpiresAtMs'] as num?)?.toInt() ?? 0;
    if (eventAtMs <= 0 || nowMs - eventAtMs > 12000) return;
    if (rewardExpiresAtMs > 0 && rewardExpiresAtMs <= nowMs) return;

    final soundAssetKey =
        (raw['soundAssetKey'] ?? '').toString().trim();
    _playSound(soundAssetKey);
    if (!_visualEnabled) return;

    final assetKey = (raw['assetKey'] ?? '').toString().trim();
    final imageUrl = (raw['imageUrl'] ?? '').toString().trim();
    if (assetKey.isEmpty && imageUrl.isEmpty) return;
    final vipLevel = (raw['vipLevel'] as num?)?.toInt() ?? 0;

    _enqueueCinematic(
      RoomVisualEffect(
        eventId: eventId,
        kind: 'entrance',
        mode: 'cinematic',
        assetKey: assetKey,
        imageUrl: imageUrl,
        durationMs: 5000,
        recipientUids: [
          if ((raw['uid'] ?? '').toString().trim().isNotEmpty)
            (raw['uid'] ?? '').toString().trim(),
        ],
        displayName:
            (raw['displayName'] ?? 'مستخدم MEMO LIVE').toString(),
        profileImageUrl: (raw['profileImageUrl'] ?? '').toString(),
        badgeLabel: (raw['badgeLabel'] ?? '').toString().trim(),
        levelLabel: vipLevel > 0 ? 'VIP $vipLevel' : '',
      ),
    );
  }

  void ingestAnimatedEmojiMessage(Map<String, dynamic> message) {
    final emojiId =
        (message['animatedEmojiId'] ?? '').toString().trim();
    final assetKey =
        (message['animatedEmojiAssetKey'] ?? '').toString().trim();
    final senderUid = (message['senderUid'] ?? '').toString().trim();
    final messageId = (message['id'] ?? '').toString().trim();
    if (
      emojiId.isEmpty ||
      assetKey.isEmpty ||
      senderUid.isEmpty ||
      messageId.isEmpty ||
      !_markSeen('emoji:$messageId')
    ) {
      return;
    }
    if (!_visualEnabled) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final createdAtMs =
        (message['createdAtMs'] as num?)?.toInt() ?? nowMs;
    if (createdAtMs <= 0 || nowMs - createdAtMs > 12000) return;

    _showSeatEffect(
      RoomVisualEffect(
        eventId: messageId,
        kind: 'animated_emoji',
        mode: 'seat',
        assetKey: assetKey,
        imageUrl: '',
        durationMs: 1800,
        recipientUids: <String>[senderUid],
        displayName: (message['displayName'] ?? '').toString(),
                profileImageUrl: (message['profileImageUrl'] ?? '').toString(),
      ),
    );
  }

  void ingestGiftMessage(Map<String, dynamic> message) {

      final eventId = 
      (message['giftEffectEventId'] ?? message['id'] ?? '').toString().trim();
    if (eventId.isEmpty || !_markSeen('gift:$eventId')) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final createdAtMs =
        (message['createdAtMs'] as num?)?.toInt() ?? nowMs;
    if (createdAtMs <= 0 || nowMs - createdAtMs > 12000) return;

    final soundAssetKey =
        (message['giftEffectSoundAssetKey'] ?? '').toString().trim();
    _playSound(soundAssetKey);
    if (!_visualEnabled) return;

    final rawMode = (message['giftEffectMode'] ?? 'none').toString().trim();
    final assetKey =
        (message['giftEffectAssetKey'] ?? message['assetKey'] ?? '')
            .toString()
            .trim();
    final imageUrl =
        (message['giftImageUrl'] ?? message['imageUrl'] ?? '')
            .toString()
            .trim();
    if (assetKey.isEmpty && imageUrl.isEmpty) return;

    final coins = ((message['giftCoins'] ?? message['coins'] ?? message['totalCoins']) as num?)?.toInt() ?? 0;
    final combinedName =
        '$assetKey $imageUrl ${message['giftName'] ?? ''}'.toLowerCase();
    final isRocketOrCinematic = rawMode == 'cinematic' ||
        rawMode == 'legendary' ||
        coins >= 5000 ||
        combinedName.contains('rocket') ||
        combinedName.contains('صاروخ') ||
        combinedName.contains('dragon') ||
        combinedName.contains('تنين') ||
        combinedName.contains('ذهبي') ||
        combinedName.contains('car') ||
        combinedName.contains('سيارة') ||
        combinedName.contains('plane') ||
        combinedName.contains('طائرة') ||
        combinedName.contains('يخت') ||
        combinedName.contains('تاج') ||
        combinedName.contains('اسد');

    final mode = isRocketOrCinematic ? 'legendary' : 'seat';


    final durationMs = ((message['giftEffectDurationMs'] as num?)?.toInt() ??
            (isRocketOrCinematic ? 4800 : 2200))
        .clamp(1200, 12000)
        .toInt();
    final size = ((message['giftEffectSize'] as num?)?.toInt() ?? 0)
        .clamp(0, 420)
        .toInt();
    final rawRecipients =
        message['giftEffectRecipientUids'] ?? message['recipientUids'];
    final recipients = rawRecipients is List
        ? rawRecipients
            .map((value) => value.toString().trim())
            .where((value) => value.isNotEmpty)
            .toSet()
            .take(maxParallelSeatEffects)
            .toList(growable: false)
        : (message['recipientUid'] != null &&
                message['recipientUid'].toString().trim().isNotEmpty)
            ? <String>[message['recipientUid'].toString().trim()]
            : const <String>[];

    final quantity = ((message['quantity'] as num?)?.toInt() ?? 1).clamp(1, 1000000);
    final senderUidForCombo = (message['senderUid'] ?? '').toString().trim();
    final giftKey = (message['giftId'] ?? assetKey).toString().trim();
    final comboKey = '$senderUidForCombo|$giftKey';
    final lastComboMs = _giftComboUpdatedAtMs[comboKey] ?? 0;
    final nextCombo = (nowMs - lastComboMs) <= 5000
        ? (_giftComboCounts[comboKey] ?? 0) + quantity
        : quantity;
    _giftComboCounts[comboKey] = nextCombo;
    _giftComboUpdatedAtMs[comboKey] = nowMs;

    final event = RoomVisualEffect(
      eventId: eventId,
      kind: 'gift',
      mode: mode,
      assetKey: assetKey,
      imageUrl: imageUrl,
      fallbackAssetKey: (message['assetKey'] ?? '').toString().trim(),
      durationMs: durationMs,
      recipientUids: recipients,
      size: size,
      quantity: quantity,
      comboCount: nextCombo,
      displayName: (message['displayName'] ?? '').toString(),
      profileImageUrl: (message['profileImageUrl'] ?? '').toString(),
    );

    _comboBannerTimer?.cancel();
    _activeComboBanner = event;
    _comboBannerTimer = Timer(const Duration(milliseconds: 3800), () {
      _comboBannerTimer = null;
      _activeComboBanner = null;
      notifyListeners();
    });

    if (recipients.isNotEmpty) {
      _showSeatEffect(event);
    }
    if (mode == 'legendary' || mode == 'cinematic' || recipients.isEmpty) {
      _enqueueCinematic(event);
    }
    final senderUid = (message['senderUid'] ?? '').toString().trim();
    if (senderUid.isNotEmpty) {
      unawaited(_triggerSenderGiftCosmetics(
        eventId: eventId,
        senderUid: senderUid,
        displayName: (message['displayName'] ?? '').toString(),
        profileImageUrl: (message['profileImageUrl'] ?? '').toString(),
        rawSendEffect: (message['giftSendEffectAssetKey'] ??
                message['equippedGiftSendEffectKey'] ??
                '')
            .toString()
            .trim(),
        rawSupportStrip: (message['supportStripAssetKey'] ??
                message['equippedSupportStripKey'] ??
                '')
            .toString()
            .trim(),
      ));
    }
  }

  Future<void> _triggerSenderGiftCosmetics({
    required String eventId,
    required String senderUid,
    required String displayName,
    required String profileImageUrl,
    required String rawSendEffect,
    required String rawSupportStrip,
  }) async {
    String sendKey = rawSendEffect;
    String supportKey = rawSupportStrip;
    if (sendKey.isEmpty || supportKey.isEmpty) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('public_profiles')
            .doc(senderUid)
            .get();
        final d = snap.data() ?? const <String, dynamic>{};
        if (sendKey.isEmpty) {
          sendKey =
              (d['equippedGiftSendEffectKey'] ?? '').toString().trim();
        }
        if (supportKey.isEmpty) {
          supportKey =
              (d['equippedSupportStripKey'] ?? '').toString().trim();
        }
      } catch (_) {}
    }
    if (sendKey.isNotEmpty) {
      _showSeatEffect(
        RoomVisualEffect(
          eventId: '$eventId:sender',
          kind: 'gift_send_effect',
          mode: 'seat',
          assetKey: sendKey,
          imageUrl: '',
          durationMs: 2600,
          recipientUids: <String>[senderUid],
          displayName: displayName,
          profileImageUrl: profileImageUrl,
        ),
      );
    }
    if (supportKey.isNotEmpty) {
      _enqueueCinematic(
        RoomVisualEffect(
          eventId: '$eventId:support',
          kind: 'entrance',
          mode: 'cinematic',
          assetKey: supportKey,
          imageUrl: '',
          durationMs: 3600,
          recipientUids: <String>[senderUid],
          displayName: displayName,
          profileImageUrl: profileImageUrl,
          badgeLabel: 'دعم الغرفة',
        ),
      );
    }
  }

  void _playSound(String assetKey) {
    final key = assetKey.trim();
    final play = _playEffectSound;
    if (!_effectSoundEnabled || key.isEmpty || play == null) return;
    unawaited(play(key));
  }

  void _enqueueCinematic(RoomVisualEffect event) {
    if (_currentCinematic == null) {
      _startCinematic(event);
      return;
    }
    if (_cinematicQueue.length >= maxCinematicQueue) {
      _cinematicQueue.removeFirst();
    }
    _cinematicQueue.addLast(event);
  }

  void _startCinematic(RoomVisualEffect event) {
    _cinematicTimer?.cancel();
    _currentCinematic = event;
    notifyListeners();
    _cinematicTimer = Timer(
      Duration(milliseconds: event.durationMs),
      _finishCinematic,
    );
  }

  void _finishCinematic() {
    _cinematicTimer?.cancel();
    _cinematicTimer = null;
    _currentCinematic = null;
    if (!_visualEnabled || _cinematicQueue.isEmpty) {
      notifyListeners();
      return;
    }
    final next = _cinematicQueue.removeFirst();
    _startCinematic(next);
  }

  void _showSeatEffect(RoomVisualEffect event) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final uid in event.recipientUids) {
      if (!_seatEffects.containsKey(uid) &&
          _seatEffects.length >= maxParallelSeatEffects) {
        final oldest = _seatEffects.keys.first;
        _seatEffects.remove(oldest);
        _seatExpiresAtMs.remove(oldest);
      }
      _seatEffects[uid] = event;
      _seatExpiresAtMs[uid] = nowMs + event.durationMs;
    }
    _scheduleSeatCleanup();
    notifyListeners();
  }

  void _scheduleSeatCleanup() {
    _seatCleanupTimer?.cancel();
    if (_seatExpiresAtMs.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final nextExpiry = _seatExpiresAtMs.values.reduce(
      (left, right) => left < right ? left : right,
    );
    _seatCleanupTimer = Timer(
      Duration(
        milliseconds: (nextExpiry - nowMs).clamp(20, 12000).toInt(),
      ),
      _cleanupSeatEffects,
    );
  }

  void _cleanupSeatEffects() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expired = _seatExpiresAtMs.entries
        .where((entry) => entry.value <= nowMs)
        .map((entry) => entry.key)
        .toList(growable: false);
    for (final uid in expired) {
      _seatExpiresAtMs.remove(uid);
      _seatEffects.remove(uid);
    }
    if (expired.isNotEmpty) notifyListeners();
    _scheduleSeatCleanup();
  }

  void _clearVisualState() {
    _cinematicTimer?.cancel();
    _cinematicTimer = null;
    _roomJoinTimer?.cancel();
    _roomJoinTimer = null;
    _currentRoomJoin = null;
    _seatCleanupTimer?.cancel();
    _seatCleanupTimer = null;
    _cinematicQueue.clear();
    _currentCinematic = null;
    _seatEffects.clear();
    _seatExpiresAtMs.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _cinematicTimer?.cancel();
    _roomJoinTimer?.cancel();
    _seatCleanupTimer?.cancel();
    final stop = _stopEffectSounds;
    if (stop != null) unawaited(stop());
    super.dispose();
  }
}

class RoomEffectCoordinatorHost extends StatelessWidget {
  const RoomEffectCoordinatorHost({
    super.key,
    required this.coordinator,
    this.entranceTop = 100,
    this.effectTop = 245,
    this.joinTop,
    this.joinBottom = 96,
  });

  final RoomEffectCoordinator coordinator;
  final double entranceTop;
  final double effectTop;
  final double? joinTop;
  final double joinBottom;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: coordinator,
      builder: (context, _) {
        if (!coordinator.visualEnabled) return const SizedBox.shrink();
        final event = coordinator.currentCinematic;
        final roomJoin = coordinator.currentRoomJoin;
        final duplicateEntrance = event != null &&
            event.kind == 'entrance' &&
            roomJoin != null &&
            event.recipientUids.any(roomJoin.recipientUids.contains);
        if (event == null && roomJoin == null) {
          return const SizedBox.shrink();
        }

        return IgnorePointer(
          ignoring: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (event != null && event.isVehicleEntrance)
                Positioned.fill(
                  child: _AnimatedVehicleEntrance(
                    key: ValueKey('vehicle-${event.eventId}'),
                    event: event,
                  ),
                ),
              if (event != null &&
                  event.kind == 'entrance' &&
                  !event.isVehicleEntrance)
                Positioned(
                  top: entranceTop,
                  left: 0,
                  right: 0,
                  child: _AnimatedEntranceBanner(
                    key: ValueKey('entrance-banner-${event.eventId}'),
                    event: event,
                  ),
                ),
              if (event != null &&
                  event.kind == 'entrance' &&
                  !event.isVehicleEntrance)
                Positioned(
                  top: effectTop,
                  left: 0,
                  right: 0,
                  height: 118,
                  child: _AnimatedEntranceChatEffect(
                    key: ValueKey('entrance-chat-effect-${event.eventId}'),
                    event: event,
                  ),
                ),
              if (event != null &&
                  event.kind == 'gift' &&
                  (event.mode == 'legendary' || event.mode == 'cinematic'))
                Positioned.fill(
                  child: LegendaryGiftVisual(
                    key: ValueKey('legendary-${event.eventId}'),
                    assetKey: event.assetKey,
                    imageUrl: event.imageUrl,
                    fallbackAssetKey: event.fallbackAssetKey,
                    durationMs: event.durationMs,
                    size: event.size,
                  ),
                ),
              if (event != null &&
                  event.kind != 'entrance' &&
                  !(event.kind == 'gift' &&
                      (event.mode == 'legendary' || event.mode == 'cinematic')))
                Center(
                  child: SizedBox(
                    width: event.size > 0 ? event.size.toDouble() : 150,
                    height: event.size > 0 ? event.size.toDouble() : 150,
                    child: CosmeticAssetVisual(
                      assetKey: event.assetKey,
                      imageUrl: event.imageUrl,
                      fallbackAssetKey: event.fallbackAssetKey,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              if (roomJoin != null && !duplicateEntrance)
                Positioned(
                  left: 14,
                  right: 14,
                  top: joinTop,
                  bottom: joinTop == null ? joinBottom : null,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: _EntranceWelcomeStrip(event: roomJoin),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _AnimatedEntranceBanner extends StatelessWidget {
  const _AnimatedEntranceBanner({
    super.key,
    required this.event,
  });

  final RoomVisualEffect event;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final visual = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 244),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xDD140E20),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xAAFFD54A)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CircleAvatar(
                  backgroundColor: const Color(0xFF322449),
                  backgroundImage: event.profileImageUrl.trim().isEmpty
                      ? null
                      : NetworkImage(event.profileImageUrl),
                  child: event.profileImageUrl.trim().isEmpty
                      ? const Icon(Icons.person_rounded,
                          size: 17, color: Colors.white70)
                      : null,
                ),
              ),
              Flexible(
                child: _EntranceWelcomeStrip(
                  event: event,
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (reduceMotion) return Center(child: visual);
    return LayoutBuilder(
            builder: (context, bounds) {
        final travel = bounds.maxWidth + 244;
        return TweenAnimationBuilder<double>(
          key: ValueKey('room-entry-banner-motion-${event.eventId}'),
          tween: Tween<double>(begin: 0, end: 1),
          duration: Duration(milliseconds: event.durationMs),
          curve: Curves.easeInOutCubic,
          child: Center(child: visual),
          builder: (context, progress, child) {
            final opacity = progress < .12
                ? (progress / .12).clamp(0.0, 1.0)
                : progress > .88
                    ? ((1 - progress) / .12).clamp(0.0, 1.0)
                    : 1.0;
            return Opacity(
              opacity: opacity.toDouble(),
              child: Transform.translate(
                offset: Offset((progress - .5) * travel, 0),
                child: child,
              ),
            );
          },
        );
      },
    );
  }
}

class _AnimatedEntranceChatEffect extends StatelessWidget {
  const _AnimatedEntranceChatEffect({
    super.key,
    required this.event,
  });

  final RoomVisualEffect event;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final artwork = SizedBox(
      width: 190,
      height: 108,
      child: CosmeticAssetVisual(
        assetKey: event.assetKey,
        imageUrl: event.imageUrl,
        fit: BoxFit.contain,
      ),
    );
    if (reduceMotion) return Center(child: artwork);
    return LayoutBuilder(
      builder: (context, bounds) {
        final travel = bounds.maxWidth + 190;
        return TweenAnimationBuilder<double>(
          key: ValueKey('room-entry-chat-motion-${event.eventId}'),
          tween: Tween<double>(begin: 0, end: 1),
          duration: Duration(milliseconds: event.durationMs),
          curve: Curves.easeInOut,
          child: Center(child: artwork),
          builder: (context, progress, child) {
            final alpha = progress < .10
                ? (progress / .10).clamp(0.0, 1.0)
                : progress > .90
                    ? ((1 - progress) / .10).clamp(0.0, 1.0)
                    : 1.0;
            return Opacity(
              opacity: alpha.toDouble(),
              child: Transform.translate(
                offset: Offset((progress - .5) * travel, 0),
                child: child,
              ),
            );
          },
        );
      },
    );
  }
}

class _AnimatedVehicleEntrance extends StatefulWidget {
  const _AnimatedVehicleEntrance({super.key, required this.event});

  final RoomVisualEffect event;

  @override
  State<_AnimatedVehicleEntrance> createState() =>
      _AnimatedVehicleEntranceState();
}

class _AnimatedVehicleEntranceState extends State<_AnimatedVehicleEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.event.durationMs),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant _AnimatedVehicleEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.eventId != widget.event.eventId) {
      _controller
        ..duration = Duration(milliseconds: widget.event.durationMs)
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = (bounds.maxWidth * 0.82).clamp(180.0, 370.0).toDouble();
        final imageHeight =
            (bounds.maxHeight * 0.36).clamp(155.0, 300.0).toDouble();
        final travel = (bounds.maxWidth + width) / 2;
        final content = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: width,
                height: imageHeight,
                child: CosmeticAssetVisual(
                  assetKey: widget.event.assetKey,
                  imageUrl: widget.event.imageUrl,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 8),
              _EntranceWelcomeStrip(event: widget.event),
            ],
          ),
        );
        if (reduceMotion) return content;
        return AnimatedBuilder(
          key: const Key('room-cinematic-vehicle'),
          animation: _controller,
          child: content,
          builder: (context, child) {
            final progress = _controller.value;
            final opacity = progress < .12
                ? (progress / .12).clamp(0.0, 1.0)
                : progress > .88
                    ? ((1 - progress) / .12).clamp(0.0, 1.0)
                    : 1.0;
            return Opacity(
              opacity: opacity.toDouble(),
              child: Transform.translate(
                offset: Offset(-travel + 2 * travel * progress, 0),
                child: child,
              ),
            );
          },
        );
      },
    );
  }
}

class _EntranceWelcomeStrip extends StatelessWidget {
  const _EntranceWelcomeStrip({
    required this.event,
    this.compact = false,
  });

  final RoomVisualEffect event;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final badge = [
      event.badgeLabel,
      event.levelLabel,
    ].where((value) => value.trim().isNotEmpty).join(' • ');
    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              event.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            event.levelLabel.isEmpty ? event.badgeLabel : event.levelLabel,
            maxLines: 1,
            style: const TextStyle(
              color: Color(0xFFFFD54A),
              fontSize: 9,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 4),
        ],
      );
    }
    return Container(
      constraints: const BoxConstraints(maxWidth: 330),
      margin: compact
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 18),
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: compact ? Colors.transparent : const Color(0xDD171020),
        borderRadius: BorderRadius.circular(16),
        border: compact ? null : Border.all(color: const Color(0x99FFD54A)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: compact ? 12 : 18,
            backgroundColor: const Color(0xFF2A2038),
            backgroundImage: event.profileImageUrl.trim().isEmpty
                ? null
                : NetworkImage(event.profileImageUrl),
            child: event.profileImageUrl.trim().isEmpty
                ? Icon(
                    Icons.person_rounded,
                    color: Colors.white70,
                    size: compact ? 15 : 20,
                  )
                : null,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: compact ? 12 : 14,
                  ),
                ),
                Text(
                  badge.isEmpty ? 'أهلاً بك في الغرفة' : badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFFFFD54A),
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

