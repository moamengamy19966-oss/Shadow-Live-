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

    final Map<String, int> senderTotals = {};
    final Map<String, int> receiverDiamonds = {};
    final Map<String, int> roomTotals = {};

    try {
      final txSnap = await db.collection('gift_transactions').limit(500).get();
      for (final doc in txSnap.docs) {
        final d = doc.data();
        final ts = d['createdAt'];
        final tsMs = d['createdAtMs'] ?? d['timestampMs'];
        if (ts is Timestamp) {
          if (ts.toDate().isBefore(cutoffDate)) continue;
        } else if (tsMs is num && tsMs > 0) {
          if (tsMs < cutoffMs) continue;
        }
        final cost =
            ((d['totalCost'] ?? d['paidCost'] ?? d['coins'] ?? 0) as num)
                .toInt();
        final diamonds =
            ((d['diamondsEarned'] ?? d['recipientShareCoins'] ?? cost) as num)
                .toInt();
        final sId = (d['senderId'] ?? d['fromUid'] ?? '').toString().trim();
        final rId = (d['receiverId'] ?? d['toUid'] ?? '').toString().trim();
        final rmId = (d['roomId'] ?? '').toString().trim();
        if (sId.isNotEmpty && cost > 0) {
          senderTotals[sId] = (senderTotals[sId] ?? 0) + cost;
        }
        if (rId.isNotEmpty && diamonds > 0) {
          receiverDiamonds[rId] = (receiverDiamonds[rId] ?? 0) + diamonds;
        }
        if (rmId.isNotEmpty && cost > 0) {
          roomTotals[rmId] = (roomTotals[rmId] ?? 0) + cost;
        }
      }
    } catch (_) {}

    if (_tabIndex == 0 || _tabIndex == 1) {
      final isSupporter = _tabIndex == 0;
      final totalsMap = isSupporter ? senderTotals : receiverDiamonds;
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
        int score = totalsMap[uid] ?? 0;
        if (score == 0) {
          score = _pickNum(
            d,
            isSupporter
                ? ['wealthPoints', 'wealthCoins', 'totalSpentCoins', 'coinsSpent']
                : ['diamonds', 'attractionPoints', 'charmCoins', 'totalDiamonds'],
          ).toInt();
        }
        if (existing != null && existing.score > score) {
          score = existing.score;
        }
        merged[uid] = _RankEntry(
          id: uid,
          name: name.isEmpty ? 'مستخدم' : name,
          photoUrl: photo,
          score: score,
          isUser: true,
          isCoins: isSupporter,
        );
      }

      try {
        final pubSnap = await db.collection('public_profiles').limit(200).get();
        for (final doc in pubSnap.docs) {
          absorbUser(doc.id, doc.data());
        }
      } catch (_) {}

      try {
        final usersSnap = await db.collection('users').limit(200).get();
        for (final doc in usersSnap.docs) {
          absorbUser(doc.id, doc.data());
        }
      } catch (_) {}

      for (final entry in totalsMap.entries) {
        if (!merged.containsKey(entry.key) && entry.value > 0) {
          merged[entry.key] = _RankEntry(
            id: entry.key,
            name: 'مستخدم',
            photoUrl: '',
            score: entry.value,
            isUser: true,
            isCoins: isSupporter,
          );
        }
      }

      final list = merged.values.toList();
      list.sort((a, b) => b.score.compareTo(a.score));
      return list.take(50).toList();
    }

    if (_tabIndex == 2) {
      final snap = await db.collection('rooms').limit(150).get();
      final list = <_RankEntry>[];
      for (final doc in snap.docs) {
        final d = doc.data();
        final name = (d['title'] ?? d['name'] ?? 'غرفة صوتية').toString();
        final photo = roomSurfaceImageUrl(d);
        int score = roomTotals[doc.id] ?? 0;
        if (score == 0) {
          score = _pickNum(d, [
            'totalGiftCoins',
            'giftCoins',
            'dailyGifts',
            'popularity',
          ]).toInt();
        }
        list.add(_RankEntry(
          id: doc.id,
          name: name,
          photoUrl: photo,
          score: score,
          isUser: false,
          isCoins: true,
        ));
      }
      list.sort((a, b) => b.score.compareTo(a.score));
      return list.take(50).toList();
    }

    final snap = await db.collection('agencies').limit(120).get();
    final list = <_RankEntry>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final status = (d['status'] ?? 'active').toString().trim();
      if (status.isNotEmpty && status != 'active') continue;
      final name = (d['name'] ?? d['title'] ?? 'وكالة').toString();
      final photo = (d['logoUrl'] ??
              d['imageUrl'] ??
              d['profileImageUrl'] ??
              d['agencyRoomImageUrl'] ??
              d['coverUrl'] ??
              '')
          .toString()
          .trim();
      final int score = _pickNum(d, [
        'publicTopValue',
        'topValue',
        'topSupportCoins',
        'supportCoins',
        'monthlyCoins',
        'totalCoins',
        'points',
      ]).toInt();
      list.add(_RankEntry(
        id: doc.id,
        name: name,
        photoUrl: photo,
        score: score,
        isUser: false,
        isCoins: true,
      ));
    }
    list.sort((a, b) => b.score.compareTo(a.score));
    return list.take(50).toList();  }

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
              future: _loadEntries(),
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
                      child: snap.connectionState == ConnectionState.waiting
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
              onTap: () => setState(() => _tabIndex = i),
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
            onTap: () => setState(() => _periodIndex = i),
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
