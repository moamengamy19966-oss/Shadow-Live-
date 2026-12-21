import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../profile/screens/public_profile_screen.dart';
import '../../profile/widgets/profile_avatar_with_frame.dart';
import '../../room/services/room_image_source.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  int _tabIndex = 0;
  int _periodIndex = 0;
  Timer? _liveTimer;
  Future<_LeaderboardBundle>? _bundleFuture;

  @override
  void initState() {
    super.initState();
    _bundleFuture = _loadAllData();
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() {
        _bundleFuture = _loadAllData();
      });
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  void _reloadLive() {
    setState(() {
      _bundleFuture = _loadAllData();
    });
  }

  static const _tabs = ['الداعمون', 'المستلمون', 'العشاق', 'الغرف', 'الوكالات'];
  static const _periods = ['يومي', 'أسبوعي', 'شهري'];

  List<Color> get _gradientColors {
    switch (_tabIndex) {
      case 0:
        return const [Color(0xFF1A3A8F), Color(0xFF0E1B3D), Color(0xFF090D18)];
      case 1:
        return const [Color(0xFF9C4B16), Color(0xFF3E1D09), Color(0xFF090D18)];
      case 2:
        return const [Color(0xFF3A133D), Color(0xFF1E0922), Color(0xFF090D18)];
      case 3:
        return const [Color(0xFF5A1E96), Color(0xFF230E3D), Color(0xFF090D18)];
      default:
        return const [Color(0xFF9E1C28), Color(0xFF3D0C12), Color(0xFF090D18)];
    }
  }

  Color get _accentColor {
    switch (_tabIndex) {
      case 0:
        return const Color(0xFF4FA3FF);
      case 1:
        return const Color(0xFFFF9F43);
      case 2:
        return const Color(0xFFFF6B9D);
      case 3:
        return const Color(0xFFB975FF);
      default:
        return const Color(0xFFFF5E6C);
    }
  }

  bool _isCpCoupleTransaction(
    Map<String, dynamic> d,
    String sUid,
    String rUid,
    Map<String, String> activeCpMap,
  ) {
    if (d['isCpCoupleGift'] == true) return true;

    final relType = (d['relationshipType'] ?? '').toString().toUpperCase().trim();
    if (relType == 'CP' && (d['relationshipId'] ?? '').toString().isNotEmpty) {
      return true;
    }

    final cat = (d['giftCategory'] ?? d['category'] ?? '').toString().toLowerCase().trim();
    final isRelationCategory =
        cat == 'relation' || cat == 'relations' || cat == 'relationship' || cat == 'علاقة';
    if (isRelationCategory && activeCpMap[sUid] == rUid) {
      return true;
    }

    return false;
  }

  Future<Map<String, String>> _fetchActiveCpPairs(
    FirebaseFirestore db,
    Map<String, Map<String, dynamic>> cachedProfiles,
  ) async {
    final Map<String, String> cpMap = {};

    void linkPair(String a, String b) {
      final u1 = a.trim();
      final u2 = b.trim();
      if (u1.isNotEmpty && u2.isNotEmpty && u1 != u2) {
        cpMap[u1] = u2;
        cpMap[u2] = u1;
      }
    }

    for (final colName in ['relationships', 'user_relationships', 'relations']) {
      try {
        final snap = await db.collection(colName).limit(200).get();
        for (final doc in snap.docs) {
          final d = doc.data();
          final type = (d['type'] ?? d['relationType'] ?? '').toString().toUpperCase().trim();
          final status = (d['status'] ?? 'active').toString().toLowerCase().trim();
          if (type != 'CP') continue;
          if (status == 'rejected' || status == 'ended' || status == 'cancelled' || status == 'broken') {
            continue;
          }
          final u1 = (d['user1Id'] ?? d['senderId'] ?? d['fromUid'] ?? d['uid1'] ?? '').toString();
          final u2 = (d['user2Id'] ?? d['receiverId'] ?? d['toUid'] ?? d['uid2'] ?? '').toString();
          if (u1.isNotEmpty && u2.isNotEmpty) {
            linkPair(u1, u2);
          } else if (d['users'] is List && (d['users'] as List).length >= 2) {
            final list = d['users'] as List;
            linkPair(list[0].toString(), list[1].toString());
          }
        }
      } catch (_) {}
    }

    cachedProfiles.forEach((uid, d) {
      final directPartner = (d['cpPartnerId'] ?? d['cpUid'] ?? d['partnerId'] ?? '').toString().trim();
      if (directPartner.isNotEmpty) {
        linkPair(uid, directPartner);
      }
      final rels = d['relationships'] ?? d['relations'];
      if (rels is Map) {
        final cpEntry = rels['CP'] ?? rels['cp'];
        if (cpEntry is String && cpEntry.isNotEmpty) {
          linkPair(uid, cpEntry);
        } else if (cpEntry is Map) {
          final pId = (cpEntry['partnerId'] ?? cpEntry['uid'] ?? cpEntry['userId'] ?? '').toString();
          if (pId.isNotEmpty) linkPair(uid, pId);
        }
      }
    });

    return cpMap;
  }

  Future<_LeaderboardBundle> _loadAllData() async {
    final db = FirebaseFirestore.instance;
    final now = DateTime.now();
    final Duration window = _periodIndex == 0
        ? const Duration(days: 1)
        : _periodIndex == 1
            ? const Duration(days: 7)
            : const Duration(days: 30);
    final cutoffDate = now.subtract(window);
    final cutoffMs = cutoffDate.millisecondsSinceEpoch;

    final Map<String, Map<String, dynamic>> profiles = {};
    try {
      final pubSnap = await db.collection('public_profiles').limit(100).get();
      for (final doc in pubSnap.docs) {
        profiles[doc.id] = Map<String, dynamic>.from(doc.data());
      }
    } catch (_) {}

    try {
      final usersSnap = await db.collection('users').limit(100).get();
      for (final doc in usersSnap.docs) {
        profiles[doc.id] = {
          ...?profiles[doc.id],
          ...doc.data(),
        };
      }
    } catch (_) {}

    final activeCpMap = await _fetchActiveCpPairs(db, profiles);

    final Map<String, int> sentByUid = {};
    final Map<String, int> receivedByUid = {};
    final Map<String, int> cpCoupleTotals = {};
    final Map<String, int> roomTotals = {};
    final Map<String, int> agencyTotals = {};

    try {
      final txSnap = await db.collection('gift_transactions').limit(400).get();
      for (final doc in txSnap.docs) {
        final d = doc.data();
        final ts = d['createdAt'];
        final tsMs = d['createdAtMs'] ?? d['timestampMs'];
        if (ts is Timestamp && ts.toDate().isBefore(cutoffDate)) continue;
        if (tsMs is num && tsMs > 0 && tsMs < cutoffMs) continue;

        final sUid = (d['senderId'] ?? d['senderUid'] ?? '').toString().trim();
        final rUid = (d['receiverId'] ?? d['recipientId'] ?? d['receiverUid'] ?? '').toString().trim();
        final rmId = (d['roomId'] ?? '').toString().trim();
        final agId = (d['agencyId'] ?? d['receiverAgencyId'] ?? '').toString().trim();

        final cost = ((d['paidCost'] ?? d['totalCost'] ?? d['coins'] ?? 0) as num).toInt();
        final recv = ((d['diamondsEarned'] ??
                    d['recipientShareDiamonds'] ??
                    d['recipientShareCoins'] ??
                    d['diamonds'] ??
                    cost) as num)
                .toInt();

        if (rmId.isNotEmpty && cost > 0) {
          roomTotals[rmId] = (roomTotals[rmId] ?? 0) + cost;
        }
        if (agId.isNotEmpty && cost > 0) {
          agencyTotals[agId] = (agencyTotals[agId] ?? 0) + cost;
        }

        if (sUid.isEmpty || rUid.isEmpty || sUid == rUid) continue;

        if (_isCpCoupleTransaction(d, sUid, rUid, activeCpMap)) {
          if (cost > 0) {
            final sortedPair = [sUid, rUid]..sort();
            final coupleKey = '${sortedPair[0]}_${sortedPair[1]}';
            cpCoupleTotals[coupleKey] = (cpCoupleTotals[coupleKey] ?? 0) + cost;
          }
        } else {
          if (cost > 0) {
            sentByUid[sUid] = (sentByUid[sUid] ?? 0) + cost;
          }
          if (recv > 0) {
            receivedByUid[rUid] = (receivedByUid[rUid] ?? 0) + recv;
          }
        }
      }
    } catch (_) {}

    if (_tabIndex == 2) {
      final Set<String> allCoupleKeys = {...cpCoupleTotals.keys};
      activeCpMap.forEach((u1, u2) {
        final pair = [u1, u2]..sort();
        allCoupleKeys.add('${pair[0]}_${pair[1]}');
      });

      final List<_CpCoupleEntry> couples = [];
      for (final key in allCoupleKeys) {
        final parts = key.split('_');
        if (parts.length != 2) continue;
        final u1 = parts[0];
        final u2 = parts[1];
        final d1 = profiles[u1] ?? const <String, dynamic>{};
        final d2 = profiles[u2] ?? const <String, dynamic>{};

                final name1 = (d1['displayName'] ?? d1['name'] ?? d1['username'] ?? 'مستخدم').toString().trim();
        final name2 = (d2['displayName'] ?? d2['name'] ?? d2['username'] ?? 'مستخدم').toString().trim();
        final photo1 = (d1['profileImageUrl'] ?? d1['photoUrl'] ?? d1['avatarUrl'] ?? '').toString().trim();
        final photo2 = (d2['profileImageUrl'] ?? d2['photoUrl'] ?? d2['avatarUrl'] ?? '').toString().trim();

        final g1 = (d1['gender'] ?? d1['sex'] ?? '').toString().toLowerCase().trim();
        final g2 = (d2['gender'] ?? d2['sex'] ?? '').toString().toLowerCase().trim();
        final isU1Female = g1 == 'female' || g1 == 'f' || g1 == 'أنثى' || g1 == 'انثى' || g1 == 'بنت';
        final isU2Female = g2 == 'female' || g2 == 'f' || g2 == 'أنثى' || g2 == 'انثى' || g2 == 'بنت';

        // تثبيت البنت يميناً (user1) والولد شمالاً (user2)
        final bool swap = isU2Female && !isU1Female;

        couples.add(_CpCoupleEntry(
          coupleKey: key,
          user1Id: swap ? u2 : u1,
          user2Id: swap ? u1 : u2,
          user1Name: swap ? (name2.isEmpty ? 'مستخدم' : name2) : (name1.isEmpty ? 'مستخدم' : name1),
          user2Name: swap ? (name1.isEmpty ? 'مستخدم' : name1) : (name2.isEmpty ? 'مستخدم' : name2),
          user1Photo: swap ? photo2 : photo1,
          user2Photo: swap ? photo1 : photo2,
          score: cpCoupleTotals[key] ?? 0,
        ));
      }

      couples.sort((a, b) => b.score.compareTo(a.score));
      return _LeaderboardBundle(
        entries: const <_RankEntry>[],
        couples: couples.take(10).toList(),
        allCouplesForMyRank: couples,
      );
    }

    if (_tabIndex == 0 || _tabIndex == 1) {
      final isSupporter = _tabIndex == 0;
      final Map<String, _RankEntry> merged = {};

            profiles.forEach((uid, d) {
        final name = (d['displayName'] ?? d['name'] ?? d['username'] ?? 'مستخدم').toString().trim();
        final photo = (d['profileImageUrl'] ?? d['photoUrl'] ?? d['avatarUrl'] ?? '').toString().trim();
        final int score = isSupporter ? (sentByUid[uid] ?? 0) : (receivedByUid[uid] ?? 0);

        merged[uid] = _RankEntry(
          id: uid,
          name: name.isEmpty ? 'مستخدم' : name,
          photoUrl: photo,
          score: score,
          isUser: true,
          isCoins: isSupporter,
        );
      });

      final list = merged.values.where((e) => e.score > 0).toList();
      list.sort((a, b) => b.score.compareTo(a.score));
      return _LeaderboardBundle(
        entries: list.take(50).toList(),
        couples: const <_CpCoupleEntry>[],
      );
    }

    if (_tabIndex == 3) {
      final utcNow = DateTime.now().toUtc();
      final dayKey = utcNow.toIso8601String().substring(0, 10);
      final monthKey = dayKey.substring(0, 7);
      final thursday = utcNow.add(Duration(days: 4 - utcNow.weekday));
      final yearStart = DateTime.utc(thursday.year, 1, 1);
      final weekNum = (((thursday.difference(yearStart).inDays) + 1) / 7).ceil();
      final weekKey = '${thursday.year}-W${weekNum.toString().padLeft(2, '0')}';

      final colName = _periodIndex == 0
          ? 'support_daily'
          : _periodIndex == 1
              ? 'support_weekly'
              : 'support_monthly';
      final docKey = _periodIndex == 0
          ? dayKey
          : _periodIndex == 1
              ? weekKey
              : monthKey;

      final snap = await db.collection('rooms').limit(40).get();
      final list = await Future.wait(snap.docs.map((doc) async {
        final d = doc.data();
        final name = (d['title'] ?? d['name'] ?? 'غرفة صوتية').toString();
        final photo = roomSurfaceImageUrl(d);
        int score = roomTotals[doc.id] ?? 0;
        try {
          final supDoc = await doc.reference.collection(colName).doc(docKey).get();
          final sCoins = ((supDoc.data()?['supportCoins'] ?? 0) as num).toInt();
          if (sCoins > score) score = sCoins;
        } catch (_) {}
        if (score == 0) {
          score = _pickNum(d, [
            'dailyGiftCoins',
            'activityScore',
            'totalGiftCoins',
            'giftCoins',
            'dailyGifts',
            'popularity',
          ]).toInt();
        }
        return _RankEntry(
          id: doc.id,
          name: name,
          photoUrl: photo,
          score: score,
          isUser: false,
          isCoins: true,
        );
      }));
      list.sort((a, b) => b.score.compareTo(a.score));
      return _LeaderboardBundle(
        entries: list.take(50).toList(),
        couples: const <_CpCoupleEntry>[],
      );
    }

    final riyadhNow = DateTime.now().toUtc().add(const Duration(hours: 3));
    final rDay = riyadhNow.toIso8601String().substring(0, 10);
    final rMonth = rDay.substring(0, 7);
    final rThu = riyadhNow.add(Duration(days: 4 - riyadhNow.weekday));
    final rYearStart = DateTime.utc(rThu.year, 1, 1);
    final rWeekNum = (((rThu.difference(rYearStart).inDays) + 1) / 7).ceil();
    final rWeek = '${rThu.year}-W${rWeekNum.toString().padLeft(2, '0')}';

    final list = <_RankEntry>[];
    final seenAgencies = <String>{};
    try {
      final snap = await db.collection('agencies').limit(40).get();
      await Future.wait(snap.docs.map((doc) async {
        final d = doc.data();
        final status = (d['status'] ?? '').toString().trim().toLowerCase();
        if (status == 'rejected' || status == 'banned' || status == 'suspended') return;
        seenAgencies.add(doc.id);
        final name = (d['name'] ?? d['title'] ?? 'وكالة').toString();
        final photo = (d['logoUrl'] ??
                d['imageUrl'] ??
                d['profileImageUrl'] ??
                d['agencyRoomImageUrl'] ??
                d['coverUrl'] ??
                '')
            .toString()
            .trim();
        int score = _pickNum(d, [
          'publicTopValue',
          'topValue',
          'topSupportCoins',
          'supportCoins',
          'monthlyCoins',
          'totalCoins',
          'points',
        ]).toInt();
        final agTx = agencyTotals[doc.id] ?? 0;
        if (agTx > score) score = agTx;
        try {
          final col = _periodIndex == 0
              ? 'daily'
              : _periodIndex == 1
                  ? 'weekly'
                  : 'monthly';
          final key = _periodIndex == 0
              ? rDay
              : _periodIndex == 1
                  ? rWeek
                  : rMonth;
          final agSnap = await db
              .collection('agency_support_stats')
              .doc(doc.id)
              .collection(col)
              .doc(key)
              .get();
          final sCoins = ((agSnap.data()?['supportCoins'] ?? 0) as num).toInt();
          if (sCoins > score) score = sCoins;
        } catch (_) {}
        list.add(_RankEntry(
          id: doc.id,
          name: name,
          photoUrl: photo,
          score: score,
          isUser: false,
          isCoins: true,
        ));
      }));
    } catch (_) {}

    for (final entry in agencyTotals.entries) {
      if (seenAgencies.contains(entry.key)) continue;
      list.add(_RankEntry(
        id: entry.key,
        name: 'وكالة ${entry.key}',
        photoUrl: '',
        score: entry.value,
        isUser: false,
        isCoins: true,
      ));
    }
    list.sort((a, b) => b.score.compareTo(a.score));
    return _LeaderboardBundle(
      entries: list.take(50).toList(),
      couples: const <_CpCoupleEntry>[],
    );
  }

  num _pickNum(Map<String, dynamic> d, List<String> keys) {
    for (final k in keys) {
      final v = d[k];
      if (v is num && v > 0) return v;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: _gradientColors,
            ),
          ),
          child: SafeArea(
            child: FutureBuilder<_LeaderboardBundle>(
              future: _bundleFuture ??= _loadAllData(),
              builder: (context, snap) {
                final bundle = snap.data ??
                    const _LeaderboardBundle(
                      entries: <_RankEntry>[],
                      couples: <_CpCoupleEntry>[],
                    );
                final items = bundle.entries;
                final couples = bundle.couples;

                final myIndex = items.indexWhere((e) => e.id == myUid);
                final myEntry = myIndex >= 0 ? items[myIndex] : null;

                final myCoupleIndex = bundle.allCouplesForMyRank
                    .indexWhere((c) => c.user1Id == myUid || c.user2Id == myUid);
                final myCoupleEntry =
                    myCoupleIndex >= 0 ? bundle.allCouplesForMyRank[myCoupleIndex] : null;

                return Column(
                  children: [
                    _buildHeader(context),
                    _buildCategoryTabs(),
                    const SizedBox(height: 10),
                    _buildPeriodFilters(),
                    const SizedBox(height: 8),
                    Expanded(
                      child: snap.connectionState == ConnectionState.waiting && !snap.hasData
                          ? const Center(
                              child: CircularProgressIndicator(
                                color: Color(0xFFFFD54A),
                              ),
                            )
                          : _tabIndex == 2
                              ? _buildCpTabContent(couples)
                              : items.isEmpty
                                  ? const Center(
                                      child: Text(
                                        'لا توجد بيانات ترتيب حالياً',
                                        style: TextStyle(color: Colors.white70),
                                      ),
                                    )
                                  : ListView(
                                      padding: const EdgeInsets.only(bottom: 16),
                                      children: [
                                        _buildPodium(items),
                                        const SizedBox(height: 12),
                                        for (int i = 3; i < items.length; i++)
                                          _buildRankTile(i + 1, items[i]),
                                      ],
                                    ),
                    ),
                    if (_tabIndex == 0 || _tabIndex == 1)
                      _buildMyRankBar(myIndex, myEntry),
                    if (_tabIndex == 2)
                      _buildMyCpRankBar(myCoupleIndex, myCoupleEntry),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCpTabContent(List<_CpCoupleEntry> couples) {
    if (couples.isEmpty) {
      return const Center(
        child: Text(
          'لا توجد علاقات CP مسجلة في الترتيب حالياً',
          style: TextStyle(color: Colors.white70, fontSize: 15),
        ),
      );
    }

    final top1 = couples.isNotEmpty ? couples[0] : null;
    final top2 = couples.length > 1 ? couples[1] : null;
    final top3 = couples.length > 2 ? couples[2] : null;
    final ranks4To10 = couples.length > 3 ? couples.sublist(3) : <_CpCoupleEntry>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        if (top1 != null) _buildCpTop1Card(top1),
        if (top2 != null || top3 != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              if (top2 != null) Expanded(child: _buildCpSubTopCard(top2, 2)),
              if (top2 != null && top3 != null) const SizedBox(width: 10),
              if (top3 != null) Expanded(child: _buildCpSubTopCard(top3, 3)),
            ],
          ),
        ],
        const SizedBox(height: 14),
        for (int i = 0; i < ranks4To10.length; i++)
          _buildCpRankRowCard(ranks4To10[i], i + 4),
      ],
    );
  }

  Widget _buildCpTop1Card(_CpCoupleEntry couple) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFF85A1), Color(0xFFFBB1BD), Color(0xFFC94A76)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFFFD54A), width: 2.2),
            boxShadow: [
              BoxShadow(
                color: Colors.pinkAccent.withOpacity(0.35),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _cpPartnerAvatar(couple.user1Id, 68, const Color(0xFFFFD54A)),
                  Column(
                    children: [
                      const Icon(Icons.favorite_rounded, color: Color(0xFFD81B60), size: 36),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _fmtScore(couple.score),
                          style: const TextStyle(
                            color: Color(0xFFFFD54A),
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  _cpPartnerAvatar(couple.user2Id, 68, const Color(0xFFFFD54A)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _goldNamePlate(couple.user1Name)),
                  const SizedBox(width: 10),
                  Expanded(child: _goldNamePlate(couple.user2Name)),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          top: -6,
          right: 14,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFE53935), Color(0xFFB71C1C)]),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFFD54A), width: 1.2),
            ),
            child: const Text(
              'Top 1',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCpSubTopCard(_CpCoupleEntry couple, int rank) {
    final badgeColor = rank == 2 ? const Color(0xFFE53935) : const Color(0xFFD84315);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFD54F), Color(0xFFF06292), Color(0xFF880E4F)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFD54A), width: 1.5),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _cpPartnerAvatar(couple.user1Id, 44, Colors.white),
                  const Icon(Icons.favorite_rounded, color: Color(0xFF880E4F), size: 22),
                  _cpPartnerAvatar(couple.user2Id, 44, Colors.white),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _fmtScore(couple.score),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: _goldNamePlate(couple.user1Name, fontSize: 10.5)),
                  const SizedBox(width: 4),
                  Expanded(child: _goldNamePlate(couple.user2Name, fontSize: 10.5)),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          top: -5,
          right: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFFD54A), width: 1),
            ),
            child: Text(
              '$rank',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCpRankRowCard(_CpCoupleEntry couple, int rank) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6A0D25), Color(0xFF3E0616), Color(0xFF6A0D25)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFD54A), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _cpPartnerAvatar(couple.user1Id, 48, const Color(0xFFFFD54A)),
                    Positioned(
                      top: -4,
                      right: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD32F2F),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFFD54A), width: 0.8),
                        ),
                        child: Text(
                          '$rank',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  couple.user1Name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Icon(Icons.favorite_rounded, color: Color(0xFFFF1744), size: 36),
          ),
          Expanded(
            child: Column(
              children: [
                _cpPartnerAvatar(couple.user2Id, 48, const Color(0xFFFFD54A)),
                const SizedBox(height: 6),
                Text(
                  couple.user2Name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFFFE082), Color(0xFFFFB300)]),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white, width: 0.8),
            ),
            child: Text(
              _fmtScore(couple.score),
              style: const TextStyle(
                color: Color(0xFF3E0616),
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _cpPartnerAvatar(String uid, double diameter, Color ringColor) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PublicProfileScreen(userId: uid)),
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ringColor, width: 2),
        ),
        child: ProfileAvatarWithFrame(diameter: diameter, userId: uid),
      ),
    );
  }

  Widget _goldNamePlate(String name, {double fontSize = 12}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF4A2511), Color(0xFF2B1408)]),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFFD54A), width: 1.2),
      ),
      child: Text(
        name,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: const Color(0xFFFFE082),
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildMyCpRankBar(int myCoupleIndex, _CpCoupleEntry? myCouple) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1F0A24),
        border: Border(top: BorderSide(color: Colors.pinkAccent.withOpacity(0.3))),
      ),
      child: Row(
        children: [
          Text(
            myCoupleIndex >= 0 ? '#${myCoupleIndex + 1}' : 'لا يوجد CP',
            style: const TextStyle(
              color: Color(0xFFFFD54A),
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              myCouple != null
                  ? '${myCouple.user1Name} & ${myCouple.user2Name}'
                  : 'ترتيب العشاق الخاص بك',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
          ),
          _scoreChip(myCouple?.score ?? 0, true),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          const Expanded(
            child: Center(
              child: Text(
                'لوحة المتصدرين',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildCategoryTabs() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: List.generate(_tabs.length, (i) {
          final selected = _tabIndex == i;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                _tabIndex = i;
                _reloadLive();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: selected ? _accentColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _tabs[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? Colors.black : Colors.white70,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildPeriodFilters() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_periods.length, (i) {
        final selected = _periodIndex == i;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: GestureDetector(
            onTap: () {
              _periodIndex = i;
              _reloadLive();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xFFFFD54A)
                    : Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? const Color(0xFFFFD54A) : Colors.white24,
                ),
              ),
              child: Text(
                _periods[i],
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildPodium(List<_RankEntry> items) {
    final first = items.isNotEmpty ? items[0] : null;
    final second = items.length > 1 ? items[1] : null;
    final third = items.length > 2 ? items[2] : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: second == null
                ? const SizedBox.shrink()
                : _podiumSlot(
                    entry: second,
                    rank: 2,
                    pedestalHeight: 82,
                    ringColor: const Color(0xFFD0D7E2),
                    avatarSize: 60,
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: first == null
                ? const SizedBox.shrink()
                : _podiumSlot(
                    entry: first,
                    rank: 1,
                    pedestalHeight: 108,
                    ringColor: const Color(0xFFFFD54A),
                    avatarSize: 74,
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: third == null
                ? const SizedBox.shrink()
                : _podiumSlot(
                    entry: third,
                    rank: 3,
                    pedestalHeight: 68,
                    ringColor: const Color(0xFFCD7F32),
                    avatarSize: 56,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _podiumSlot({
    required _RankEntry entry,
    required int rank,
    required double pedestalHeight,
    required Color ringColor,
    required double avatarSize,
  }) {
    return GestureDetector(
      onTap: entry.isUser
          ? () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PublicProfileScreen(userId: entry.id),
                ),
              )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rank == 1)
            const Icon(Icons.workspace_premium_rounded,
                color: Color(0xFFFFD54A), size: 28),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 3),
              boxShadow: [
                BoxShadow(
                  color: ringColor.withOpacity(0.45),
                  blurRadius: 12,
                ),
              ],
            ),
            child: entry.isUser
                ? ProfileAvatarWithFrame(
                    diameter: avatarSize,
                    userId: entry.id,
                  )
                : CircleAvatar(
                    radius: avatarSize / 2,
                    backgroundColor: Colors.white12,
                    backgroundImage: entry.photoUrl.isNotEmpty
                        ? NetworkImage(entry.photoUrl)
                        : null,
                    child: entry.photoUrl.isEmpty
                        ? Icon(
                            _tabIndex == 3
                                ? Icons.mic_rounded
                                : Icons.apartment_rounded,
                            color: ringColor,
                            size: 28,
                          )
                        : null,
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            entry.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 3),
          _scoreChip(entry.score, entry.isCoins, compact: true),
          const SizedBox(height: 8),
          Container(
            height: pedestalHeight,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  ringColor.withOpacity(0.35),
                  ringColor.withOpacity(0.08),
                ],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border.all(color: ringColor.withOpacity(0.5)),
            ),
            alignment: Alignment.center,
            child: Text(
              '$rank',
              style: TextStyle(
                color: ringColor,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRankTile(int rank, _RankEntry entry) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: InkWell(
        onTap: entry.isUser
            ? () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PublicProfileScreen(userId: entry.id),
                  ),
                )
            : null,
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            entry.isUser
                ? ProfileAvatarWithFrame(diameter: 44, userId: entry.id)
                : CircleAvatar(
                    radius: 22,
                    backgroundColor: Colors.white12,
                    backgroundImage: entry.photoUrl.isNotEmpty
                        ? NetworkImage(entry.photoUrl)
                        : null,
                    child: entry.photoUrl.isEmpty
                        ? Icon(
                            _tabIndex == 3
                                ? Icons.mic_rounded
                                : Icons.apartment_rounded,
                            color: Colors.white70,
                          )
                        : null,
                  ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
            _scoreChip(entry.score, entry.isCoins),
          ],
        ),
      ),
    );
  }

  Widget _scoreChip(int score, bool isCoins, {bool compact = false}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isCoins ? Icons.monetization_on_rounded : Icons.diamond_rounded,
            color: isCoins ? const Color(0xFFFFD54A) : const Color(0xFF4FE3FF),
            size: compact ? 14 : 16,
          ),
          const SizedBox(width: 4),
          Text(
            _fmtScore(score),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: compact ? 11 : 12,
            ),
          ),
        ],
      ),
    );
  }

  String _fmtScore(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  Widget _buildMyRankBar(int myIndex, _RankEntry? myEntry) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141928),
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.12))),
      ),
      child: Row(
        children: [
          Text(
            myIndex >= 0 ? '#${myIndex + 1}' : 'خارج القائمة',
            style: const TextStyle(
              color: Color(0xFFFFD54A),
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'ترتيبك الحالي',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          _scoreChip(myEntry?.score ?? 0, _tabIndex == 0),
        ],
      ),
    );
  }
}

class _LeaderboardBundle {
  const _LeaderboardBundle({
    required this.entries,
    required this.couples,
    this.allCouplesForMyRank = const <_CpCoupleEntry>[],
  });

  final List<_RankEntry> entries;
  final List<_CpCoupleEntry> couples;
  final List<_CpCoupleEntry> allCouplesForMyRank;
}

class _CpCoupleEntry {
  const _CpCoupleEntry({
    required this.coupleKey,
    required this.user1Id,
    required this.user2Id,
    required this.user1Name,
    required this.user2Name,
    required this.user1Photo,
    required this.user2Photo,
    required this.score,
  });

  final String coupleKey;
  final String user1Id;
  final String user2Id;
  final String user1Name;
  final String user2Name;
  final String user1Photo;
  final String user2Photo;
  final int score;
}

class _RankEntry {
  const _RankEntry({
    required this.id,
    required this.name,
    required this.photoUrl,
    required this.score,
    required this.isUser,
    required this.isCoins,
  });

  final String id;
  final String name;
  final String photoUrl;
  final int score;
  final bool isUser;
  final bool isCoins;
}


