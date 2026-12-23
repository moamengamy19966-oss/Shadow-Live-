import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RoomLudoBoard extends StatefulWidget {
  const RoomLudoBoard({
    super.key,
    required this.roomId,
    required this.onBack,
  });

  final String roomId;
  final VoidCallback onBack;

  @override
  State<RoomLudoBoard> createState() => _RoomLudoBoardState();
}

class _RoomLudoBoardState extends State<RoomLudoBoard> {
  final Random _rng = Random.secure();
  bool _busy = false;
  bool _rollingAnim = false;
  int _animDice = 1;

  static const _colors = <Color>[
    Color(0xFFFF4D6D), // 0: أحمر
    Color(0xFF2EC4B6), // 1: أخضر
    Color(0xFFFFC84A), // 2: أصفر
    Color(0xFF4CC9F0), // 3: أزرق
  ];

  static const _colorNames = <String>[
    'الأحمر',
    'الأخضر',
    'الأصفر',
    'الأزرق',
  ];

  // مسار اللودو الخارجي (52 خلية) بإحداثيات (row, col) على شبكة 15×15
  static const List<(int, int)> _mainTrack = [
    // مسار الأحمر السفلي الصاعد
    (13, 6), (12, 6), (11, 6), (10, 6), (9, 6),
    (8, 5), (8, 4), (8, 3), (8, 2), (8, 1), (8, 0),
    (7, 0),
    (6, 0), (6, 1), (6, 2), (6, 3), (6, 4), (6, 5),
    // مسار الأخضر العلوي الصاعد
    (5, 6), (4, 6), (3, 6), (2, 6), (1, 6), (0, 6),
    (0, 7),
    (0, 8), (1, 8), (2, 8), (3, 8), (4, 8), (5, 8),
    // مسار الأصفر الأيمن
    (6, 9), (6, 10), (6, 11), (6, 12), (6, 13), (6, 14),
    (7, 14),
    (8, 14), (8, 13), (8, 12), (8, 11), (8, 10), (8, 9),
    // مسار الأزرق السفلي
    (9, 8), (10, 8), (11, 8), (12, 8), (13, 8), (14, 8),
    (14, 7),
    (14, 6),
  ];

  // مسارات النهاية الملونة (6 خطوات لكل لون: 51..56 -> 57 = وصل للنهاية)
  static const List<List<(int, int)>> _homeColumns = [
    [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7), (8, 7)], // أحمر
    [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5), (7, 6)],     // أخضر
    [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7), (6, 7)],     // أصفر
    [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9), (7, 8)], // أزرق
  ];

  // قواعد الانطلاق لكل لون في _mainTrack
    static const List<int> _startOffsets = <int>[0, 13, 26, 39];

  // الخانات الآمنة (Safe Squares)
  static const Set<int> _safeTrackIndices = {0, 8, 13, 21, 26, 34, 39, 47};

  // مواضع البيوت الأربعة لكل لون على الشبكة 15×15
  static const List<List<(int, int)>> _yardCoords = [
    [(10, 2), (10, 3), (11, 2), (11, 3)], // أحمر
    [(2, 2), (2, 3), (3, 2), (3, 3)],     // أخضر
    [(2, 11), (2, 12), (3, 11), (3, 12)], // أصفر
    [(10, 11), (10, 12), (11, 11), (11, 12)], // أزرق
  ];

  DocumentReference<Map<String, dynamic>> get _docRef => FirebaseFirestore
      .instance
      .collection('rooms')
      .doc(widget.roomId)
      .collection('party_games')
      .doc('ludo');

  String get _myUid => FirebaseAuth.instance.currentUser?.uid ?? '';

  Future<Map<String, dynamic>> _myProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return {'uid': '', 'name': 'لاعب', 'photoUrl': ''};
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('public_profiles')
          .doc(user.uid)
          .get();
      final d = snap.data() ?? const <String, dynamic>{};
      final name = (d['displayName'] ?? d['username'] ?? user.displayName ?? 'لاعب')
          .toString()
          .trim();
      final photo = (d['profileImageUrl'] ?? user.photoURL ?? '').toString();
      return {
        'uid': user.uid,
        'name': name.isEmpty ? 'لاعب' : name,
        'photoUrl': photo,
      };
    } catch (_) {
      return {
        'uid': user.uid,
        'name': user.displayName ?? 'لاعب',
        'photoUrl': user.photoURL ?? '',
      };
    }
  }

  Future<void> _joinSeat(int seatIndex) async {
    if (_busy || _myUid.isEmpty) return;
    setState(() => _busy = true);
    try {
      final profile = await _myProfile();
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data() ?? <String, dynamic>{};
        final status = (data['status'] ?? 'lobby').toString();
        if (status != 'lobby') return;

        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const {},
        );
        // إزالة اللاعب من أي مقعد آخر أولاً
        seats.removeWhere((_, val) => val is Map && val['uid'] == _myUid);
        final key = '$seatIndex';
        if (seats[key] != null) return;

        seats[key] = {
          'uid': _myUid,
          'name': profile['name'],
          'photoUrl': profile['photoUrl'],
          'pieces': [-1, -1, -1, -1],
        };

        tx.set(
          _docRef,
          {
            'status': 'lobby',
            'seats': seats,
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          },
          SetOptions(merge: true),
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leaveSeat() async {
    if (_busy || _myUid.isEmpty) return;
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data();
        if (data == null) return;
        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const {},
        );
        seats.removeWhere((_, val) => val is Map && val['uid'] == _myUid);
        tx.set(
          _docRef,
          {
            'seats': seats,
            'status': seats.length < 2 ? 'lobby' : (data['status'] ?? 'lobby'),
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          },
          SetOptions(merge: true),
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startGame() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data();
        if (data == null) return;
        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const {},
        );
        final activeIndices = [0, 1, 2, 3]
            .where((i) => seats['$i'] is Map)
            .toList(growable: false);
        if (activeIndices.length < 2) return;

        for (final idx in activeIndices) {
          final seat = Map<String, dynamic>.from(seats['$idx'] as Map);
          seat['pieces'] = [-1, -1, -1, -1];
          seats['$idx'] = seat;
        }

        tx.set(_docRef, {
          'status': 'playing',
          'seats': seats,
          'turnSeat': activeIndices.first,
          'dice': null,
          'awaitingMove': false,
          'winnerSeat': null,
          'winnerName': null,
          'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
        });
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetToLobby() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _docRef.set({
        'status': 'lobby',
        'seats': <String, dynamic>{},
        'turnSeat': 0,
        'dice': null,
        'awaitingMove': false,
        'winnerSeat': null,
        'winnerName': null,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<int> _movablePieces(List<int> pieces, int dice) {
    final valid = <int>[];
    for (int i = 0; i < pieces.length; i++) {
      final pos = pieces[i];
      if (pos == -1 && dice == 6) {
        valid.add(i);
      } else if (pos >= 0 && pos + dice <= 56) {
        valid.add(i);
      }
    }
    return valid;
  }

  int _nextSeat(Map<String, dynamic> seats, int currentSeat) {
    for (int step = 1; step <= 4; step++) {
      final candidate = (currentSeat + step) % 4;
      if (seats['$candidate'] is Map) return candidate;
    }
    return currentSeat;
  }

  Future<void> _rollDice() async {
    if (_busy || _rollingAnim) return;
    setState(() {
      _busy = true;
      _rollingAnim = true;
    });

    for (int i = 0; i < 6; i++) {
      if (!mounted) break;
      setState(() => _animDice = _rng.nextInt(6) + 1);
      await Future<void>.delayed(const Duration(milliseconds: 65));
    }

    final rolled = _rng.nextInt(6) + 1;
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data();
        if (data == null || data['status'] != 'playing') return;
        if (data['awaitingMove'] == true) return;

        final turnSeat = (data['turnSeat'] as num?)?.toInt() ?? 0;
        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const {},
        );
        final currentSeatMap = seats['$turnSeat'];
        if (currentSeatMap is! Map || currentSeatMap['uid'] != _myUid) return;

        final pieces = ((currentSeatMap['pieces'] as List?) ?? [-1, -1, -1, -1])
            .map((e) => (e as num).toInt())
            .toList();
        final movable = _movablePieces(pieces, rolled);

        if (movable.isEmpty) {
          tx.update(_docRef, {
            'dice': rolled,
            'awaitingMove': false,
            'turnSeat': _nextSeat(seats, turnSeat),
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          });
        } else if (movable.length == 1) {
          // تحريك تلقائي إذا كانت هناك قطعة واحدة فقط متاحة للتحرك
          _applyMoveInTransaction(
            tx: tx,
            seats: seats,
            turnSeat: turnSeat,
            pieceIndex: movable.first,
            dice: rolled,
          );
        } else {
          tx.update(_docRef, {
            'dice': rolled,
            'awaitingMove': true,
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          });
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _rollingAnim = false;
        });
      }
    }
  }

  Future<void> _movePiece(int seatIndex, int pieceIndex) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data();
        if (data == null || data['status'] != 'playing') return;
        if (data['awaitingMove'] != true) return;

        final turnSeat = (data['turnSeat'] as num?)?.toInt() ?? 0;
        if (turnSeat != seatIndex) return;
        final dice = (data['dice'] as num?)?.toInt() ?? 0;
        if (dice < 1 || dice > 6) return;

        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const {},
        );
        final seatMap = seats['$turnSeat'];
        if (seatMap is! Map || seatMap['uid'] != _myUid) return;

        _applyMoveInTransaction(
          tx: tx,
          seats: seats,
          turnSeat: turnSeat,
          pieceIndex: pieceIndex,
          dice: dice,
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyMoveInTransaction({
    required Transaction tx,
    required Map<String, dynamic> seats,
    required int turnSeat,
    required int pieceIndex,
    required int dice,
  }) {
    final seatMap = Map<String, dynamic>.from(seats['$turnSeat'] as Map);
    final pieces = ((seatMap['pieces'] as List?) ?? [-1, -1, -1, -1])
        .map((e) => (e as num).toInt())
        .toList();
    if (pieceIndex < 0 || pieceIndex >= pieces.length) return;

    final oldPos = pieces[pieceIndex];
    int newPos;
    if (oldPos == -1) {
      if (dice != 6) return;
      newPos = 0;
    } else {
      if (oldPos + dice > 56) return;
      newPos = oldPos + dice;
    }
    pieces[pieceIndex] = newPos;
    seatMap['pieces'] = pieces;
    seats['$turnSeat'] = seatMap;

    const startOffsets = <int>[0, 13, 26, 39];
    bool captured = false;
    if (newPos >= 0 && newPos <= 50) {
      final globalTrack = (startOffsets[turnSeat] + newPos) % 52;
      if (!_safeTrackIndices.contains(globalTrack)) {
        for (int other = 0; other < 4; other++) {
          if (other == turnSeat || seats['$other'] is! Map) continue;
          final otherMap = Map<String, dynamic>.from(seats['$other'] as Map);
          final otherPieces =
              ((otherMap['pieces'] as List?) ?? [-1, -1, -1, -1])
                  .map((e) => (e as num).toInt())
                  .toList();
          bool changed = false;
          for (int p = 0; p < otherPieces.length; p++) {
            final op = otherPieces[p];
            if (op >= 0 && op <= 50) {
              final otherGlobal = (startOffsets[other] + op) % 52;
              if (otherGlobal == globalTrack) {
                otherPieces[p] = -1;
                changed = true;
                captured = true;
              }
            }
          }
          if (changed) {
            otherMap['pieces'] = otherPieces;
            seats['$other'] = otherMap;
          }
        }
      }
    }

    final won = pieces.every((p) => p == 56);
    final bonusTurn = !won && (dice == 6 || captured || newPos == 56);
    final nextTurn = bonusTurn ? turnSeat : _nextSeat(seats, turnSeat);

    tx.update(_docRef, {
      'seats': seats,
      'dice': dice,
      'awaitingMove': false,
      'turnSeat': nextTurn,
      if (won) 'status': 'finished',
      if (won) 'winnerSeat': turnSeat,
      if (won) 'winnerName': seatMap['name'] ?? 'لاعب',
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  (int, int) _coordForPiece(int seatIndex, int pieceIndex, int pos) {
    const startOffsets = <int>[0, 13, 26, 39];
    if (pos < 0) return _yardCoords[seatIndex][pieceIndex];
    if (pos <= 50) {
      final idx = (startOffsets[seatIndex] + pos) % 52;
      return _mainTrack[idx];
    }
    final homeStep = (pos - 51).clamp(0, 5);
    return _homeColumns[seatIndex][homeStep];
  }

  Color _cellBaseColor(int r, int c) {
    if (r >= 9 && c <= 5) return _colors[0].withValues(alpha: .28);
    if (r <= 5 && c <= 5) return _colors[1].withValues(alpha: .28);
    if (r <= 5 && c >= 9) return _colors[2].withValues(alpha: .28);
    if (r >= 9 && c >= 9) return _colors[3].withValues(alpha: .28);

    if (r >= 6 && r <= 8 && c >= 6 && c <= 8) {
      return const Color(0xFF232942);
    }

    if (c == 7 && r >= 9 && r <= 13) return _colors[0].withValues(alpha: .55);
    if (r == 7 && c >= 1 && c <= 5) return _colors[1].withValues(alpha: .55);
    if (c == 7 && r >= 1 && r <= 5) return _colors[2].withValues(alpha: .55);
    if (r == 7 && c >= 9 && c <= 13) return _colors[3].withValues(alpha: .55);

    if (r == 13 && c == 6) return _colors[0];
    if (r == 6 && c == 1) return _colors[1];
    if (r == 1 && c == 8) return _colors[2];
    if (r == 8 && c == 13) return _colors[3];

    return const Color(0xFF171D30);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _docRef.snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final status = (data['status'] ?? 'lobby').toString();
        final seats = data['seats'] is Map
            ? Map<String, dynamic>.from(data['seats'] as Map)
            : const <String, dynamic>{};
        final turnSeat = (data['turnSeat'] as num?)?.toInt() ?? 0;
        final dice = (data['dice'] as num?)?.toInt();
        final awaitingMove = data['awaitingMove'] == true;
        final winnerName = (data['winnerName'] ?? '').toString();

        int? mySeat;
        for (int i = 0; i < 4; i++) {
          final s = seats['$i'];
          if (s is Map && s['uid'] == _myUid) {
            mySeat = i;
            break;
          }
        }

        final isMyTurn =
            status == 'playing' && mySeat != null && mySeat == turnSeat;
        final myPieces = mySeat != null && seats['$mySeat'] is Map
            ? (((seats['$mySeat'] as Map)['pieces'] as List?) ?? [-1, -1, -1, -1])
                .map((e) => (e as num).toInt())
                .toList()
            : const <int>[];
        final movableSet = isMyTurn && awaitingMove && dice != null
            ? _movablePieces(myPieces, dice).toSet()
            : const <int>{};

        return Column(
          children: [
            _topBar(status, mySeat != null, seats.length),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                children: [
                  _seatsRow(seats, status, turnSeat),
                  const SizedBox(height: 10),
                  if (status == 'finished')
                    _winnerBanner(winnerName)
                  else if (status == 'playing')
                    _turnAndDiceBar(
                      seats: seats,
                      turnSeat: turnSeat,
                      isMyTurn: isMyTurn,
                      dice: _rollingAnim ? _animDice : dice,
                      awaitingMove: awaitingMove,
                    ),
                  const SizedBox(height: 10),
                  _ludoGrid(seats, mySeat, movableSet),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _topBar(String status, bool joined, int playersCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: Colors.white.withValues(alpha: .04),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('كل الألعاب'),
          ),
          const Spacer(),
          if (status == 'lobby' && joined && playersCount >= 2)
            FilledButton.icon(
              onPressed: _busy ? null : _startGame,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2EC4B6),
                foregroundColor: Colors.black,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text(
                'ابدأ اللعب',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            )
          else if (status == 'lobby' && joined)
            TextButton(
              onPressed: _busy ? null : _leaveSeat,
              child: const Text(
                'مغادرة المقعد',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            )
          else if (status != 'lobby')
            TextButton.icon(
              onPressed: _busy ? null : _resetToLobby,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text(
                'طاولة جديدة',
                style: TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _seatsRow(
    Map<String, dynamic> seats,
    String status,
    int turnSeat,
  ) {
    return Row(
      children: List.generate(4, (i) {
        final raw = seats['$i'];
        final occupied = raw is Map;
        final name = occupied ? (raw['name'] ?? 'لاعب').toString() : 'متاح';
        final isTurn = status == 'playing' && turnSeat == i;
        return Expanded(
          child: GestureDetector(
            onTap: (!occupied && status == 'lobby') ? () => _joinSeat(i) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
                            margin: EdgeInsetsDirectional.only(end: i == 3 ? 0 : 6),
                   padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              decoration: BoxDecoration(
                color: occupied
                    ? _colors[i].withValues(alpha: isTurn ? .30 : .14)
                    : const Color(0xFF121728),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isTurn
                      ? Colors.white
                      : _colors[i].withValues(alpha: occupied ? .75 : .28),
                  width: isTurn ? 2 : 1,
                ),
              ),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: _colors[i],
                    child: Icon(
                      occupied ? Icons.person_rounded : Icons.add_rounded,
                      size: 14,
                      color: Colors.black,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    occupied ? name : 'انضم (${_colorNames[i]})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: occupied ? Colors.white : Colors.white60,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _turnAndDiceBar({
    required Map<String, dynamic> seats,
    required int turnSeat,
    required bool isMyTurn,
    required int? dice,
    required bool awaitingMove,
  }) {
    final activeSeat = seats['$turnSeat'];
    final activeName =
        activeSeat is Map ? (activeSeat['name'] ?? 'لاعب').toString() : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF121728),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _colors[turnSeat].withValues(alpha: .55)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              isMyTurn
                  ? (awaitingMove
                      ? 'دورك! اختر قطعة لتحريكها'
                      : 'دورك الآن! ارمِ النرد')
                  : 'الدور الآن على: $activeName (${_colorNames[turnSeat]})',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: (isMyTurn && !awaitingMove && !_busy) ? _rollDice : null,
            borderRadius: BorderRadius.circular(14),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: (isMyTurn && !awaitingMove)
                    ? const Color(0xFFFFC84A)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(14),
                boxShadow: (isMyTurn && !awaitingMove)
                    ? [
                        BoxShadow(
                          color: const Color(0xFFFFC84A).withValues(alpha: .45),
                          blurRadius: 14,
                        ),
                      ]
                    : const <BoxShadow>[],
              ),
              alignment: Alignment.center,
              child: Text(
                dice == null ? '🎲' : '$dice',
                style: TextStyle(
                  color: (isMyTurn && !awaitingMove)
                      ? Colors.black
                      : Colors.white,
                  fontSize: dice == null ? 24 : 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _winnerBanner(String winnerName) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6B3E08), Color(0xFFB87914)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 28),
          const SizedBox(width: 10),
          Text(
            'مبروك الفوز: $winnerName!',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ludoGrid(
    Map<String, dynamic> seats,
    int? mySeat,
    Set<int> movableSet,
  ) {
    final cellPieces = <String, List<({int seat, int piece})>>{};
    for (int s = 0; s < 4; s++) {
      final seatData = seats['$s'];
      if (seatData is! Map) continue;
      final pieces = ((seatData['pieces'] as List?) ?? [-1, -1, -1, -1])
          .map((e) => (e as num).toInt())
          .toList();
      for (int p = 0; p < pieces.length; p++) {
        final (r, c) = _coordForPiece(s, p, pieces[p]);
        cellPieces
            .putIfAbsent('$r,$c', () => <({int seat, int piece})>[])
            .add((seat: s, piece: p));
      }
    }

    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1322),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 225,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 15,
            crossAxisSpacing: 1.5,
            mainAxisSpacing: 1.5,
          ),
          itemBuilder: (_, index) {
            final r = index ~/ 15;
            final c = index % 15;
            final list = cellPieces['$r,$c'] ?? const <({int seat, int piece})>[];
            final isCenter = r == 7 && c == 7;

            return Container(
              decoration: BoxDecoration(
                color: _cellBaseColor(r, c),
                borderRadius: BorderRadius.circular(3),
              ),
              alignment: Alignment.center,
              child: isCenter
                  ? const Icon(
                      Icons.emoji_events_rounded,
                      size: 14,
                      color: Color(0xFFFFC84A),
                    )
                  : list.isEmpty
                      ? null
                      : _pieceWidget(list.first, mySeat, movableSet),
            );
          },
        ),
      ),
    );
  }

  Widget _pieceWidget(
    ({int seat, int piece}) item,
    int? mySeat,
    Set<int> movableSet,
  ) {
    final canTap = mySeat == item.seat && movableSet.contains(item.piece);
    return GestureDetector(
      onTap: canTap ? () => _movePiece(item.seat, item.piece) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: canTap ? 18 : 14,
        height: canTap ? 18 : 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _colors[item.seat],
          border: Border.all(
            color: canTap ? Colors.white : Colors.black87,
            width: canTap ? 2.2 : 1.2,
          ),
          boxShadow: canTap
              ? [
                  BoxShadow(
                    color: Colors.white.withValues(alpha: .85),
                    blurRadius: 6,
                  ),
                ]
              : const <BoxShadow>[],
        ),
      ),
    );
  }
}
         
