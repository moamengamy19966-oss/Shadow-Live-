import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/compact_number.dart';
import '../../profile/screens/public_profile_screen.dart';
import '../../profile/widgets/profile_avatar_with_frame.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  int _tabIndex = 0; // 0: الداعمون, 1: المستلمون, 2: الغرف, 3: الوكالات
  int _periodIndex = 0; // 0: يومي, 1: أسبوعي, 2: شهري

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
    final periodKey = ['daily', 'weekly', 'monthly'][_periodIndex];

    if (_tabIndex == 0 || _tabIndex == 1) {
      final isSupporter = _tabIndex == 0;
      final snap = await db.collection('public_profiles').limit(120).get();
      final list = <_RankEntry>[];
      for (final doc in snap.docs) {
        final d = doc.data();
        final name = (d['displayName'] ?? d['username'] ?? 'مستخدم').toString();
        final photo = (d['profileImageUrl'] ?? '').toString();
        final num score = isSupporter
            ? _pickNum(d, [
                '${periodKey}Wealth',
                '${periodKey}Spent',
                'wealthCoins',
                'totalSpentCoins',
                'wealthXp',
              ])
            : _pickNum(d, [
                '${periodKey}Charm',
                '${periodKey}Received',
                'charmCoins',
                'totalReceivedCoins',
                'popularityXp',
              ]);
        list.add(_RankEntry(
          id: doc.id,
          name: name,
          photoUrl: photo,
          score: score.toInt(),
          isUser: true,
          isCoins: isSupporter,
        ));
      }
      list.sort((a, b) => b.score.compareTo(a.score));
      return list.take(50).toList();
    }

    if (_tabIndex == 2) {
      final snap = await db.collection('rooms').limit(100).get();
      final list = <_RankEntry>[];
      for (final doc in snap.docs) {
        final d = doc.data();
        final name = (d['title'] ?? d['name'] ?? 'غرفة صوتية').toString();
        final photo = (d['coverUrl'] ?? d['imageUrl'] ?? '').toString();
        final num score = _pickNum(d, [
          '${periodKey}Gifts',
          '${periodKey}Coins',
          'totalGiftCoins',
          'giftCoins',
          'popularity',
        ]);
        list.add(_RankEntry(
          id: doc.id,
          name: name,
          photoUrl: photo,
          score: score.toInt(),
          isUser: false,
          isCoins: true,
        ));
      }
      list.sort((a, b) => b.score.compareTo(a.score));
      return list.take(50).toList();
    }

    final snap = await db.collection('agencies').limit(100).get();
    final list = <_RankEntry>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final name = (d['name'] ?? d['title'] ?? 'وكالة').toString();
      final photo = (d['logoUrl'] ?? d['imageUrl'] ?? '').toString();
      final num score = _pickNum(d, [
        '${periodKey}Income',
        '${periodKey}Coins',
        'totalCoins',
        'monthlyCoins',
        'points',
      ]);
      list.add(_RankEntry(
        id: doc.id,
        name: name,
        photoUrl: photo,
        score: score.toInt(),
        isUser: false,
        isCoins: true,
      ));
    }
    list.sort((a, b) => b.score.compareTo(a.score));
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
