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
  Future<List<_RankEntry>>? _entriesFuture;

  @override
  void initState() {
    super.initState();
    _entriesFuture = _loadEntries();
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() {
        _entriesFuture = _loadEntries();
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
      _entriesFuture = _loadEntries();
    });
  }

  static const _tabs = ['الداعمون', 'المستلمون', 'الغرف', 'الوكالات'];
  static const _periods = ['يومي', 'أسبوعي', 'شهري'];

  List<Color> get _gradientColors {
    switch (_tabIndex) {
      case 0:
        return const [Color(0xFF1A3A8F), Color(0xFF0E1B3D), Color(0xFF090D18)];
      case 1:
        return const [Color(0xFF9C4B16), Color(0xFF3E1D09), Color(0xFF090D18)];
      case 2:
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
        return const Color(0xFFB975FF);
      default:
        return const Color(0xFFFF5E6C);
    }
  }

      Future<List<_RankEntry>> _loadEntries() async {
    final db = FirebaseFirestore.instance;
    final now = DateTime.now();
    final Duration window = _periodIndex == 0
        ? const Duration(days: 1)
        : _periodIndex == 1
            ? const Duration(days: 7)
            : const Duration(days: 30);
    final cutoffDate = now.subtract(window);
    final cutoffMs = cutoffDate.millisecondsSinceEpoch;

        final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    int mySentWindow = 0;
    int myReceivedWindow = 0;
    final Map<String, int> roomTotals = {};

        final Map<String, int> sentByUid = {};
    final Map<String, int> receivedByUid = {};
    final Map<String, int> agencyTotals = {};
        try {
      final txSnap = await db.collection('gift_transactions').limit(300).get();
      for (final doc in txSnap.docs) {
        final d = doc.data();
        final ts = d['createdAt'];
        final tsMs = d['createdAtMs'] ?? d['timestampMs'];
        if (ts is Timestamp && ts.toDate().isBefore(cutoffDate)) continue;
        if (tsMs is num && tsMs > 0 && tsMs < cutoffMs) continue;

        final sUid = (d['senderId'] ?? d['senderUid'] ?? '').toString().trim();
        final rUid =
            (d['receiverId'] ?? d['recipientId'] ?? d['receiverUid'] ?? '')
                .toString()
                .trim();
        final rmId = (d['roomId'] ?? '').toString().trim();
        final agId =
            (d['agencyId'] ?? d['receiverAgencyId'] ?? '').toString().trim();

        final cost =
            ((d['totalCost'] ?? d['paidCost'] ?? d['coins'] ?? 0) as num)
                .toInt();
        final recv = ((d['diamondsEarned'] ??
                    d['recipientShareDiamonds'] ??
                    d['recipientShareCoins'] ??
                    d['diamonds'] ??
                    cost) as num)
                .toInt();

        if (sUid.isNotEmpty && cost > 0) {
          sentByUid[sUid] = (sentByUid[sUid] ?? 0) + cost;
        }
        if (rUid.isNotEmpty && recv > 0) {
          receivedByUid[rUid] = (receivedByUid[rUid] ?? 0) + recv;
        }
        if (rmId.isNotEmpty && cost > 0) {
          roomTotals[rmId] = (roomTotals[rmId] ?? 0) + cost;
        }
        if (agId.isNotEmpty && cost > 0) {
          agencyTotals[agId] = (agencyTotals[agId] ?? 0) + cost;
        }
      }
    } catch (_) {}

    try {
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
      final rSnap = await db.collection('rooms').limit(40).get();
      for (final rDoc in rSnap.docs) {
        final rd = rDoc.data();
        final ownerId = (rd['ownerId'] ?? rd['hostId'] ?? '').toString().trim();
        final agId = (rd['agencyId'] ?? '').toString().trim();
        final supDoc =
            await rDoc.reference.collection(colName).doc(docKey).get();
        final sd = supDoc.data() ?? const <String, dynamic>{};
        final sCoins = ((sd['supportCoins'] ?? 0) as num).toInt();
        if (sCoins > (roomTotals[rDoc.id] ?? 0)) {
          roomTotals[rDoc.id] = sCoins;
        }
        if (ownerId.isNotEmpty && sCoins > (receivedByUid[ownerId] ?? 0)) {
          receivedByUid[ownerId] = sCoins;
        }
        if (agId.isNotEmpty && sCoins > 0) {
          agencyTotals[agId] = (agencyTotals[agId] ?? 0) + sCoins;
        }
               final topSup = sd['supporters'] ??
            sd['topSupporters'] ??
            sd['bySender'] ??
            sd['senders'] ??
            sd['donors'];
        if (topSup is Map) {
          topSup.forEach((k, v) {
            final u = k.toString().trim();
            final val = v is num
                ? v.toInt()
                : (v is Map ? ((v['coins'] ?? v['amount'] ?? v['total'] ?? 0) as num).toInt() : 0);
            if (u.isNotEmpty && val > (sentByUid[u] ?? 0)) {
              sentByUid[u] = val;
            }
          });
        } else if (topSup is List) {
          for (final item in topSup) {
            if (item is Map) {
              final u = (item['uid'] ?? item['userId'] ?? item['senderId'] ?? '').toString().trim();
              final val = ((item['coins'] ?? item['amount'] ?? item['supportCoins'] ?? 0) as num).toInt();
              if (u.isNotEmpty && val > (sentByUid[u] ?? 0)) {
                sentByUid[u] = val;
              }
            }
          }
        }
        try {
          final subSup = await supDoc.reference.collection('supporters').limit(20).get();
          for (final sDoc in subSup.docs) {
            final val = ((sDoc.data()['coins'] ?? sDoc.data()['supportCoins'] ?? sDoc.data()['amount'] ?? 0) as num).toInt();
            if (val > (sentByUid[sDoc.id] ?? 0)) {
              sentByUid[sDoc.id] = val;
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
    mySentWindow = sentByUid[myUid] ?? 0;
    myReceivedWindow = receivedByUid[myUid] ?? 0;

    if (_tabIndex == 0 || _tabIndex == 1) {
      final isSupporter = _tabIndex == 0;
      final Map<String, _RankEntry> merged = {};

      void absorbUser(String uid, Map<String, dynamic> d) {
        if (uid.isEmpty) return;
        final existing = merged[uid];
        final name = (d['displayName'] ??
                d['name'] ??
                d['username'] ??
                existing?.name ??
                'مستخدم')
            .toString()
            .trim();
        final photo = (d['profileImageUrl'] ??
                d['photoUrl'] ??
                d['avatarUrl'] ??
                existing?.photoUrl ??
                '')
            .toString()
            .trim();
                     int score = _pickNum(
          d,
          isSupporter
                                    ? [
                          'dailyCoinsSpent',
                          'weeklyCoinsSpent',
                          'monthlyCoinsSpent',
                          'totalCoinsSpent',
                          'coinsSpent',
                          'spentCoins',
                          'dailySupportCoins',
                          'weeklySupportCoins',
                          'monthlySupportCoins',
                          'totalSupportCoins',
                          'wealthExp',
                          'wealthPoints',
                          'totalSpentCoins',
                        ]
              : [
                  'dailyDiamonds',
                  'weeklyDiamonds',
                  'monthlyDiamonds',
                  'diamondsEarned',
                  'totalDiamondsEarned',
                  'receivedDiamonds',
                  'diamondsBalance',
                  'diamondBalance',
                  'diamonds',
                  'attractionPoints',
                  'charmCoins',
                  'totalDiamonds',
                ],
        ).toInt();
        final txVal =
            isSupporter ? (sentByUid[uid] ?? 0) : (receivedByUid[uid] ?? 0);
        if (txVal > score) score = txVal;
        if (existing != null && existing.score > score) score = existing.score;
        merged[uid] = _RankEntry(
          id: uid,
          name: name.isEmpty ? 'مستخدم' : name,
          photoUrl: photo,
          score: score,
          isUser: true,
          isCoins: true,
        );
      }

          try {
      final pubSnap = await db.collection('public_profiles').limit(60).get();
      for (final doc in pubSnap.docs) {
        absorbUser(doc.id, doc.data());
      }
    } catch (_) {}

    try {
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
      final usersSnap = await db.collection('users').limit(60).get();
      for (final doc in usersSnap.docs) {
        final uData = doc.data();
        if (isSupporter) {
          try {
            final uSup = await doc.reference.collection(colName).doc(docKey).get();
            final ud = uSup.data() ?? const <String, dynamic>{};
            final spent = ((ud['spentCoins'] ??
                        ud['coinsSpent'] ??
                        ud['supportCoins'] ??
                        ud['coins'] ??
                        0) as num)
                    .toInt();
            if (spent > (sentByUid[doc.id] ?? 0)) {
              sentByUid[doc.id] = spent;
            }
          } catch (_) {}
          try {
            final wSup = await doc.reference
                .collection('wealth_daily')
                .doc(docKey)
                .get();
            final wd = wSup.data() ?? const <String, dynamic>{};
            final wCoins = ((wd['coins'] ?? wd['spentCoins'] ?? wd['exp'] ?? 0) as num)
                .toInt();
            if (wCoins > (sentByUid[doc.id] ?? 0)) {
              sentByUid[doc.id] = wCoins;
            }
          } catch (_) {}
        }
        absorbUser(doc.id, uData);
      }
    } catch (_) {}
      
      final list = merged.values.toList();
      list.sort((a, b) => b.score.compareTo(a.score));
      return list.take(50).toList();
    }

        if (_tabIndex == 2) {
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
          final supDoc =
              await doc.reference.collection(colName).doc(docKey).get();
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
      return list.take(50).toList();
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
    return list.take(50).toList();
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
            child: FutureBuilder<List<_RankEntry>>(
              future: _entriesFuture ??= _loadEntries(),
              builder: (context, snap) {
                final items = snap.data ?? const <_RankEntry>[];
                final myIndex = items.indexWhere((e) => e.id == myUid);
                final myEntry = myIndex >= 0 ? items[myIndex] : null;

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
                  ],
                );
              },
            ),
          ),
        ),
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
      margin: const EdgeInsets.symmetric(horizontal: 14),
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
                    fontSize: 13,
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
                            _tabIndex == 2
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
                            _tabIndex == 2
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
