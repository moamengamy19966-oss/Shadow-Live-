import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../profile/widgets/profile_avatar_with_frame.dart';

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
    Color(0xFFE52521), // 0: أحمر (أعلى يسار)
    Color(0xFF1E9E49), // 1: أخضر (أعلى يمين)
    Color(0xFFF7C616), // 2: أصفر (أسفل يمين)
    Color(0xFF1982D8), // 3: أزرق (أسفل يسار)
  ];

  static const _colorNames = <String>[
    'الأحمر',
    'الأخضر',
    'الأصفر',
    'الأزرق',
  ];

  static const List<(int, int)> _mainTrack = [
    (6, 1), (6, 2), (6, 3), (6, 4), (6, 5),
    (5, 6), (4, 6), (3, 6), (2, 6), (1, 6), (0, 6),
    (0, 7),
    (0, 8), (1, 8), (2, 8), (3, 8), (4, 8), (5, 8),
    (6, 9), (6, 10), (6, 11), (6, 12), (6, 13), (6, 14),
    (7, 14),
    (8, 14), (8, 13), (8, 12), (8, 11), (8, 10), (8, 9),
    (9, 8), (10, 8), (11, 8), (12, 8), (13, 8), (14, 8),
    (14, 7),
    (14, 6), (13, 6), (12, 6), (11, 6), (10, 6), (9, 6),
    (8, 5), (8, 4), (8, 3), (8, 2), (8, 1), (8, 0),
    (7, 0),
    (6, 0),
  ];

  static const List<List<(int, int)>> _homeColumns = [
    [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5), (7, 6)],
    [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7), (6, 7)],
    [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9), (7, 8)],
    [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7), (8, 7)],
  ];

  static const List<int> _startOffsets = <int>[0, 13, 26, 39];
  static const Set<int> _safeTrackIndices = <int>{0, 8, 13, 21, 26, 34, 39, 47};

  static const List<List<(double, double)>> _yardCenters = [
    [(2.15, 2.15), (2.15, 3.85), (3.85, 2.15), (3.85, 3.85)],
    [(2.15, 11.15), (2.15, 12.85), (3.85, 11.15), (3.85, 12.85)],
    [(10.15, 11.15), (10.15, 12.85), (11.85, 11.15), (11.85, 12.85)],
    [(10.15, 2.15), (10.15, 3.85), (11.85, 2.15), (11.85, 3.85)],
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
      return {'uid': '', 'name': 'GUEST', 'photoUrl': '', 'frameKey': ''};
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('public_profiles')
          .doc(user.uid)
          .get();
      final d = snap.data() ?? const <String, dynamic>{};
      final name =
          (d['displayName'] ?? d['username'] ?? user.displayName ?? 'GUEST')
              .toString()
              .trim();
      final photo = (d['profileImageUrl'] ?? user.photoURL ?? '').toString();
      final frameKey = (d['activeProfileFrameAssetKey'] ??
              d['equippedFrameKey'] ??
              '')
          .toString();
      return {
        'uid': user.uid,
        'name': name.isEmpty ? 'GUEST' : name,
        'photoUrl': photo,
        'frameKey': frameKey,
      };
    } catch (_) {
      return {
        'uid': user.uid,
        'name': user.displayName ?? 'GUEST',
        'photoUrl': user.photoURL ?? '',
        'frameKey': '',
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

        final rawSeats = data['seats'];
        final seats = rawSeats is Map
            ? Map<String, dynamic>.from(rawSeats)
            : <String, dynamic>{};

        for (int i = 0; i < 4; i++) {
          final existing = seats['$i'];
          if (existing is Map && existing['uid'] == _myUid) {
            return;
          }
        }

        final key = '$seatIndex';
        if (seats[key] is Map) return;

        seats[key] = {
          'uid': _myUid,
          'name': profile['name'],
          'photoUrl': profile['photoUrl'],
          'frameKey': profile['frameKey'],
          'pieces': <int>[-1, -1, -1, -1],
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
          data['seats'] is Map ? data['seats'] as Map : const <String, dynamic>{},
        );
        for (int i = 0; i < 4; i++) {
          final s = seats['$i'];
          if (s is Map && s['uid'] == _myUid) {
            seats.remove('$i');
          }
        }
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
          data['seats'] is Map ? data['seats'] as Map : const <String, dynamic>{},
        );
        final activeIndices = <int>[0, 1, 2, 3]
            .where((i) => seats['$i'] is Map)
            .toList(growable: false);
        if (activeIndices.length < 2) return;

        for (final idx in activeIndices) {
          final seat = Map<String, dynamic>.from(seats['$idx'] as Map);
          seat['pieces'] = <int>[-1, -1, -1, -1];
          seats['$idx'] = seat;
        }

        tx.set(_docRef, {
          'status': 'playing',
          'seats': seats,
          'rankings': <Map<String, dynamic>>[],
          'turnSeat': activeIndices.first,
          'dice': null,
          'consecutiveSixes': 0,
          'awaitingMove': false,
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
        'rankings': <Map<String, dynamic>>[],
        'turnSeat': 0,
        'dice': null,
        'consecutiveSixes': 0,
        'awaitingMove': false,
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
      final seatData = seats['$candidate'];
      if (seatData is Map) {
        final pieces =
            ((seatData['pieces'] as List?) ?? <int>[-1, -1, -1, -1])
                .map((e) => (e as num).toInt())
                .toList();
        if (!pieces.every((p) => p == 56)) {
          return candidate;
        }
      }
    }
    return currentSeat;
  }

  List<Map<String, dynamic>> _readRankings(Map<String, dynamic> data) {
    if (data['rankings'] is! List) return <Map<String, dynamic>>[];
    return (data['rankings'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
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
      await Future<void>.delayed(const Duration(milliseconds: 55));
    }

    final rolled = _rng.nextInt(6) + 1;
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(_docRef);
        final data = snap.data();
        if (data == null || data['status'] != 'playing') return;
        if (data['awaitingMove'] == true) return;

        final turnSeat = (data['turnSeat'] as num?)?.toInt() ?? 0;
        final prevSixes = (data['consecutiveSixes'] as num?)?.toInt() ?? 0;
        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const <String, dynamic>{},
        );
        final currentSeatMap = seats['$turnSeat'];
        if (currentSeatMap is! Map || currentSeatMap['uid'] != _myUid) return;

        final nextSixes = rolled == 6 ? prevSixes + 1 : 0;
        if (nextSixes >= 3) {
          tx.update(_docRef, {
            'dice': rolled,
            'consecutiveSixes': 0,
            'awaitingMove': false,
            'turnSeat': _nextSeat(seats, turnSeat),
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          });
          return;
        }

        final pieces =
            ((currentSeatMap['pieces'] as List?) ?? <int>[-1, -1, -1, -1])
                .map((e) => (e as num).toInt())
                .toList();
        final movable = _movablePieces(pieces, rolled);

        if (movable.isEmpty) {
          tx.update(_docRef, {
            'dice': rolled,
            'consecutiveSixes': 0,
            'awaitingMove': false,
            'turnSeat': _nextSeat(seats, turnSeat),
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          });
        } else if (movable.length == 1) {
          _applyMoveInTransaction(
            tx: tx,
            seats: seats,
            currentRankings: _readRankings(data),
            turnSeat: turnSeat,
            pieceIndex: movable.first,
            dice: rolled,
            sixesCount: nextSixes,
          );
        } else {
          tx.update(_docRef, {
            'dice': rolled,
            'consecutiveSixes': nextSixes,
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
        final sixesCount = (data['consecutiveSixes'] as num?)?.toInt() ?? 0;
        if (dice < 1 || dice > 6) return;

        final seats = Map<String, dynamic>.from(
          data['seats'] is Map ? data['seats'] as Map : const <String, dynamic>{},
        );
        final seatMap = seats['$turnSeat'];
        if (seatMap is! Map || seatMap['uid'] != _myUid) return;

        _applyMoveInTransaction(
          tx: tx,
          seats: seats,
          currentRankings: _readRankings(data),
          turnSeat: turnSeat,
          pieceIndex: pieceIndex,
          dice: dice,
          sixesCount: sixesCount,
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyMoveInTransaction({
    required Transaction tx,
    required Map<String, dynamic> seats,
    required List<Map<String, dynamic>> currentRankings,
    required int turnSeat,
    required int pieceIndex,
    required int dice,
    required int sixesCount,
  }) {
    final seatMap = Map<String, dynamic>.from(seats['$turnSeat'] as Map);
    final pieces = ((seatMap['pieces'] as List?) ?? <int>[-1, -1, -1, -1])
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

    bool captured = false;
    if (newPos >= 0 && newPos <= 50) {
      final globalTrack = (_startOffsets[turnSeat] + newPos) % 52;
      if (!_safeTrackIndices.contains(globalTrack)) {
        for (int other = 0; other < 4; other++) {
          if (other == turnSeat || seats['$other'] is! Map) continue;
          final otherMap = Map<String, dynamic>.from(seats['$other'] as Map);
          final otherPieces =
              ((otherMap['pieces'] as List?) ?? <int>[-1, -1, -1, -1])
                  .map((e) => (e as num).toInt())
                  .toList();
          bool changed = false;
          for (int p = 0; p < otherPieces.length; p++) {
            final op = otherPieces[p];
            if (op >= 0 && op <= 50) {
              final otherGlobal = (_startOffsets[other] + op) % 52;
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

    final rankings = List<Map<String, dynamic>>.from(currentRankings);
    final finishedNow = pieces.every((p) => p == 56);
    if (finishedNow && !rankings.any((r) => r['seat'] == turnSeat)) {
      rankings.add(<String, dynamic>{
        'rank': rankings.length + 1,
        'seat': turnSeat,
        'uid': seatMap['uid'] ?? '',
        'name': seatMap['name'] ?? 'لاعب',
        'photoUrl': seatMap['photoUrl'] ?? '',
        'frameKey': seatMap['frameKey'] ?? '',
      });
    }

    final remainingSeats = <int>[];
    for (int s = 0; s < 4; s++) {
      if (seats['$s'] is Map && !rankings.any((r) => r['seat'] == s)) {
        remainingSeats.add(s);
      }
    }

    final gameEnded = remainingSeats.length <= 1;
    if (gameEnded && remainingSeats.length == 1) {
      final lastSeat = remainingSeats.first;
      final lastMap = Map<String, dynamic>.from(seats['$lastSeat'] as Map);
      rankings.add(<String, dynamic>{
        'rank': rankings.length + 1,
        'seat': lastSeat,
        'uid': lastMap['uid'] ?? '',
        'name': lastMap['name'] ?? 'لاعب',
        'photoUrl': lastMap['photoUrl'] ?? '',
        'frameKey': lastMap['frameKey'] ?? '',
      });
    }

    final bonusTurn = !finishedNow && (dice == 6 || captured || newPos == 56);
    final nextTurn = gameEnded
        ? turnSeat
        : (bonusTurn ? turnSeat : _nextSeat(seats, turnSeat));

    tx.update(_docRef, {
      'seats': seats,
      'rankings': rankings,
      'dice': dice,
      'consecutiveSixes': bonusTurn ? sixesCount : 0,
      'awaitingMove': false,
      'turnSeat': nextTurn,
      if (gameEnded) 'status': 'finished',
      if (gameEnded && rankings.isNotEmpty)
        'winnerName': rankings.first['name'] ?? 'لاعب',
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  (double, double) _coordForPiece(int seatIndex, int pieceIndex, int pos) {
    if (pos < 0) return _yardCenters[seatIndex][pieceIndex];
    if (pos <= 50) {
      final idx = (_startOffsets[seatIndex] + pos) % 52;
      final (r, c) = _mainTrack[idx];
      return (r + 0.5, c + 0.5);
    }
    final homeStep = (pos - 51).clamp(0, 5);
    final (r, c) = _homeColumns[seatIndex][homeStep];
    return (r + 0.5, c + 0.5);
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
        final rankings = _readRankings(data);
        final turnSeat = (data['turnSeat'] as num?)?.toInt() ?? 0;
        final dice = (data['dice'] as num?)?.toInt();
        final sixesCount = (data['consecutiveSixes'] as num?)?.toInt() ?? 0;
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
            ? (((seats['$mySeat'] as Map)['pieces'] as List?) ??
                    <int>[-1, -1, -1, -1])
                .map((e) => (e as num).toInt())
                .toList()
            : const <int>[];
        final movableSet = isMyTurn && awaitingMove && dice != null
            ? _movablePieces(myPieces, dice).toSet()
            : const <int>{};

        return Directionality(
          textDirection: TextDirection.ltr,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A2E63), Color(0xFF061B3D)],
              ),
            ),
            child: Column(
              children: [
                _topBar(status, mySeat != null, seats.length),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _masterPlayerPod(
                            seatIndex: 0,
                            seats: seats,
                            status: status,
                            turnSeat: turnSeat,
                            mySeat: mySeat,
                            dice: _rollingAnim ? _animDice : dice,
                            sixesCount: sixesCount,
                            awaitingMove: awaitingMove,
                            avatarLeft: true,
                          ),
                          _masterPlayerPod(
                            seatIndex: 1,
                            seats: seats,
                            status: status,
                            turnSeat: turnSeat,
                            mySeat: mySeat,
                            dice: _rollingAnim ? _animDice : dice,
                            sixesCount: sixesCount,
                            awaitingMove: awaitingMove,
                            avatarLeft: false,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (status == 'finished')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _podiumWinnersCard(rankings, winnerName),
                        ),
                      _masterLudoBoard(seats, mySeat, movableSet),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _masterPlayerPod(
                            seatIndex: 3,
                            seats: seats,
                            status: status,
                            turnSeat: turnSeat,
                            mySeat: mySeat,
                            dice: _rollingAnim ? _animDice : dice,
                            sixesCount: sixesCount,
                            awaitingMove: awaitingMove,
                            avatarLeft: true,
                          ),
                          _masterPlayerPod(
                            seatIndex: 2,
                            seats: seats,
                            status: status,
                            turnSeat: turnSeat,
                            mySeat: mySeat,
                            dice: _rollingAnim ? _animDice : dice,
                            sixesCount: sixesCount,
                            awaitingMove: awaitingMove,
                            avatarLeft: false,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _topBar(String status, bool joined, int playersCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      color: Colors.black26,
      child: Row(
        children: [
          if (status == 'lobby' && joined && playersCount >= 2)
            FilledButton.icon(
              onPressed: _busy ? null : _startGame,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC84A),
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
              label: const Text('طاولة جديدة', style: TextStyle(fontSize: 12)),
            ),
          const Spacer(),
          TextButton.icon(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('كل الألعاب'),
          ),
        ],
      ),
    );
  }

  Widget _masterPlayerPod({
    required int seatIndex,
    required Map<String, dynamic> seats,
    required String status,
    required int turnSeat,
    required int? mySeat,
    required int? dice,
    required int sixesCount,
    required bool awaitingMove,
    required bool avatarLeft,
  }) {
    final raw = seats['$seatIndex'];
    final occupied = raw is Map;
    final seatUid = occupied ? (raw['uid'] ?? '').toString() : '';
    final photoUrl = occupied ? (raw['photoUrl'] ?? '').toString() : '';
    final frameKey = occupied ? (raw['frameKey'] ?? '').toString() : '';
    final isTurn = status == 'playing' && turnSeat == seatIndex;
    final canRoll = isTurn && mySeat == seatIndex && !awaitingMove && !_busy;
    final canJoin = !occupied && status == 'lobby' && mySeat == null;

    final avatarFrame = Container(
      width: 50,
      height: 50,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1D3B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _colors[seatIndex],
          width: 2.5,
        ),
        boxShadow: isTurn
            ? <BoxShadow>[
                BoxShadow(
                  color: _colors[seatIndex].withValues(alpha: .8),
                  blurRadius: 10,
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: occupied && seatUid.isNotEmpty
          ? ProfileAvatarWithFrame(
              diameter: 42,
              userId: seatUid,
              backgroundColor: _colors[seatIndex],
              placeholderColor: Colors.white,
              fallbackProfile: <String, dynamic>{
                if (photoUrl.isNotEmpty) 'profileImageUrl': photoUrl,
                if (frameKey.isNotEmpty) 'activeProfileFrameAssetKey': frameKey,
                if (frameKey.isNotEmpty) 'equippedFrameKey': frameKey,
              },
            )
          : Center(
              child: Icon(
                Icons.person_add_alt_1_rounded,
                color: _colors[seatIndex],
                size: 24,
              ),
            ),
    );

    final dicePod = GestureDetector(
      onTap: canRoll ? _rollDice : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
        decoration: BoxDecoration(
          color: const Color(0xFF0A1730),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isTurn ? const Color(0xFF49D7FF) : Colors.white24,
            width: isTurn ? 1.8 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _classicDiceCube(
              value: isTurn ? (dice ?? 6) : 5,
              active: isTurn,
              highlight: canRoll,
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (dot) {
                final lit = isTurn && dot < sixesCount;
                return Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: lit ? const Color(0xFFFFC84A) : Colors.white24,
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );

    return GestureDetector(
      onTap: canJoin ? () => _joinSeat(seatIndex) : null,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: const Color(0xFF0E264D).withValues(alpha: .88),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _colors[seatIndex].withValues(alpha: .75),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: avatarLeft
              ? <Widget>[avatarFrame, const SizedBox(width: 6), dicePod]
              : <Widget>[dicePod, const SizedBox(width: 6), avatarFrame],
        ),
      ),
    );
  }

  Widget _classicDiceCube({
    required int value,
    required bool active,
    required bool highlight,
  }) {
    final pips = <int, List<int>>{
      1: <int>[4],
      2: <int>[2, 6],
      3: <int>[2, 4, 6],
      4: <int>[0, 2, 6, 8],
      5: <int>[0, 2, 4, 6, 8],
      6: <int>[0, 2, 3, 5, 6, 8],
    }[value.clamp(1, 6)]!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 38,
      height: 38,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFF5F5F5) : const Color(0xFF4A5362),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: highlight ? const Color(0xFFFFC84A) : Colors.black38,
          width: highlight ? 2 : 1,
        ),
        boxShadow: highlight
            ? <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFFFFC84A).withValues(alpha: .75),
                  blurRadius: 10,
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: GridView.count(
        crossAxisCount: 3,
        physics: const NeverScrollableScrollPhysics(),
        children: List.generate(9, (idx) {
          if (!pips.contains(idx)) return const SizedBox.shrink();
          final isRedPip = value == 1 || value == 4;
          return Center(
            child: Container(
              width: value == 1 ? 9 : 6,
              height: value == 1 ? 9 : 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? (isRedPip
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFF1A1A1A))
                    : const Color(0xFF232730),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _podiumWinnersCard(
    List<Map<String, dynamic>> rankings,
    String fallbackWinner,
  ) {
    const rankThemes = <({
      Color border,
      List<Color> bg,
      Color badgeColor,
      String title,
      String crown,
    })>[
      (
        border: Color(0xFFFFD54F),
        bg: [Color(0xFF4E3406), Color(0xFF8C5E0A)],
        badgeColor: Color(0xFFFFD54F),
        title: 'المركز الأول',
        crown: '👑',
      ),
      (
        border: Color(0xFFE0E0E0),
        bg: [Color(0xFF263238), Color(0xFF455A64)],
        badgeColor: Color(0xFFE0E0E0),
        title: 'المركز الثاني',
        crown: '🥈',
      ),
      (
        border: Color(0xFFFFAB76),
        bg: [Color(0xFF3E2215), Color(0xFF6D3B24)],
        badgeColor: Color(0xFFFFAB76),
        title: 'المركز الثالث',
        crown: '🥉',
      ),
      (
        border: Color(0xFF64B5F6),
        bg: [Color(0xFF102542), Color(0xFF1B3B6F)],
        badgeColor: Color(0xFF90CAF9),
        title: 'المركز الرابع',
        crown: '🎖️',
      ),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF161D35), Color(0xFF0C1224)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFFD54F), width: 2),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Colors.black54, blurRadius: 16),
          ],
        ),
        child: Column(
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('🎉', style: TextStyle(fontSize: 22)),
                SizedBox(width: 6),
                Text(
                  'مبروك الفوز!',
                  style: TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(width: 6),
                Text('👑', style: TextStyle(fontSize: 22)),
              ],
            ),
            const SizedBox(height: 10),
            if (rankings.isEmpty)
              Text(
                'مبروك: $fallbackWinner',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              )
            else
              ...List.generate(rankings.length, (i) {
                final item = rankings[i];
                final theme = rankThemes[i.clamp(0, 3)];
                final uid = (item['uid'] ?? '').toString();
                final name = (item['name'] ?? 'لاعب').toString();
                final photoUrl = (item['photoUrl'] ?? '').toString();
                final frameKey = (item['frameKey'] ?? '').toString();
                final seatIdx =
                    ((item['seat'] as num?)?.toInt() ?? 0).clamp(0, 3);

                return Container(
                  margin:
                      EdgeInsets.only(bottom: i == rankings.length - 1 ? 0 : 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: theme.bg),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.border,
                      width: i == 0 ? 2.2 : 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: theme.badgeColor,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (uid.isNotEmpty)
                        ProfileAvatarWithFrame(
                          diameter: i == 0 ? 42 : 36,
                          userId: uid,
                          backgroundColor: _colors[seatIdx],
                          placeholderColor: Colors.white,
                          fallbackProfile: <String, dynamic>{
                            if (photoUrl.isNotEmpty)
                              'profileImageUrl': photoUrl,
                            if (frameKey.isNotEmpty)
                              'activeProfileFrameAssetKey': frameKey,
                            if (frameKey.isNotEmpty)
                              'equippedFrameKey': frameKey,
                          },
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              theme.title,
                              style: TextStyle(
                                color: theme.badgeColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        theme.crown,
                        style: TextStyle(fontSize: i == 0 ? 26 : 21),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _masterLudoBoard(
    Map<String, dynamic> seats,
    int? mySeat,
    Set<int> movableSet,
  ) {
    String seatLabel(int idx) {
      final s = seats['$idx'];
      if (s is Map) {
        final n = (s['name'] ?? '').toString().trim();
        if (n.isNotEmpty) return n.toUpperCase();
      }
      return 'انضم (${_colorNames[idx]})';
    }

    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFF0A1B38), width: 2),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Colors.black54, blurRadius: 14),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.maxWidth;
            final cell = size / 15.0;

            final pawnWidgets = <Widget>[];
            for (int s = 0; s < 4; s++) {
              final seatData = seats['$s'];
              if (seatData is! Map) continue;
              final pieces =
                  ((seatData['pieces'] as List?) ?? <int>[-1, -1, -1, -1])
                      .map((e) => (e as num).toInt())
                      .toList();
              for (int p = 0; p < pieces.length; p++) {
                final (rowF, colF) = _coordForPiece(s, p, pieces[p]);
                final canTap = mySeat == s && movableSet.contains(p);
                final pawnSize = cell * 0.92;
                pawnWidgets.add(
                  AnimatedPositioned(
                    key: ValueKey<String>('pawn_${s}_$p'),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    left: colF * cell - pawnSize / 2,
                    top: rowF * cell - pawnSize * 0.65,
                    child: GestureDetector(
                      onTap: canTap ? () => _movePiece(s, p) : null,
                      child: _MasterLudoPawn(
                        color: _colors[s],
                        size: pawnSize,
                        playable: canTap,
                      ),
                    ),
                  ),
                );
              }
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _MasterLudoPainter(colors: _colors),
                  ),
                ),
                _yardNameLabel(
                  text: seatLabel(0),
                  left: 0,
                  top: cell * 0.12,
                  width: cell * 6,
                  height: cell * 0.85,
                ),
                _yardNameLabel(
                  text: seatLabel(1),
                  left: cell * 9,
                  top: cell * 0.12,
                  width: cell * 6,
                  height: cell * 0.85,
                ),
                _yardNameLabel(
                  text: seatLabel(3),
                  left: 0,
                  top: cell * 14.03,
                  width: cell * 6,
                  height: cell * 0.85,
                ),
                _yardNameLabel(
                  text: seatLabel(2),
                  left: cell * 9,
                  top: cell * 14.03,
                  width: cell * 6,
                  height: cell * 0.85,
                ),
                ...pawnWidgets,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _yardNameLabel({
    required String text,
    required double left,
    required double top,
    required double width,
    required double height,
  }) {
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: 0.6,
              shadows: <Shadow>[
                Shadow(
                  color: Colors.black54,
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MasterLudoPawn extends StatelessWidget {
  const _MasterLudoPawn({
    required this.color,
    required this.size,
    required this.playable,
  });

  final Color color;
  final double size;
  final bool playable;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 1.15,
      child: CustomPaint(
        painter: _PawnPainter(color: color, playable: playable),
      ),
    );
  }
}

class _PawnPainter extends CustomPainter {
  _PawnPainter({required this.color, required this.playable});

  final Color color;
  final bool playable;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (playable) {
      final glowPaint = Paint()
        ..color = Colors.amberAccent.withValues(alpha: .85)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawCircle(Offset(w * 0.5, h * 0.65), w * 0.48, glowPaint);
    }

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.88),
        width: w * 0.78,
        height: h * 0.22,
      ),
      Paint()..color = Colors.black38,
    );

    final bodyPath = Path()
      ..moveTo(w * 0.20, h * 0.84)
      ..quadraticBezierTo(w * 0.24, h * 0.52, w * 0.42, h * 0.42)
      ..lineTo(w * 0.58, h * 0.42)
      ..quadraticBezierTo(w * 0.76, h * 0.52, w * 0.80, h * 0.84)
      ..close();

    final bodyRect = Rect.fromLTWH(0, 0, w, h);
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(color, Colors.white, 0.35)!,
          color,
          Color.lerp(color, Colors.black, 0.35)!,
        ],
      ).createShader(bodyRect);

    canvas.drawPath(bodyPath, bodyPaint);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = playable ? Colors.white : Colors.black87,
    );

    final headCenter = Offset(w * 0.5, h * 0.30);
    final headRadius = w * 0.25;
    final headPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        colors: [
          Colors.white,
          color,
          Color.lerp(color, Colors.black, 0.3)!,
        ],
        stops: const <double>[0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: headCenter, radius: headRadius));

    canvas.drawCircle(headCenter, headRadius, headPaint);
    canvas.drawCircle(
      headCenter,
      headRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = playable ? Colors.white : Colors.black87,
    );
  }

  @override
  bool shouldRepaint(covariant _PawnPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.playable != playable;
}

class _MasterLudoPainter extends CustomPainter {
  _MasterLudoPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15.0;
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = const Color(0xFF455A64);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = Colors.white,
    );

    void fillCell(int r, int c, Color color) {
      canvas.drawRect(
        Rect.fromLTWH(c * cell, r * cell, cell, cell),
        Paint()..color = color,
      );
    }

    for (int i = 1; i <= 5; i++) {
      fillCell(7, i, colors[0]);
      fillCell(i, 7, colors[1]);
      fillCell(7, 14 - i, colors[2]);
      fillCell(14 - i, 7, colors[3]);
    }
    fillCell(6, 1, colors[0]);
    fillCell(1, 8, colors[1]);
    fillCell(8, 13, colors[2]);
    fillCell(13, 6, colors[3]);

    for (int r = 0; r < 15; r++) {
      for (int c = 0; c < 15; c++) {
        final inYard = (r < 6 && c < 6) ||
            (r < 6 && c > 8) ||
            (r > 8 && c < 6) ||
            (r > 8 && c > 8);
        final inCenter = r >= 6 && r <= 8 && c >= 6 && c <= 8;
        if (!inYard && !inCenter) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell, cell),
            borderPaint,
          );
        }
      }
    }

    void drawYard({
      required double left,
      required double top,
      required double innerTopOffset,
      required Color color,
    }) {
      final outer = Rect.fromLTWH(left, top, cell * 6, cell * 6);
      canvas.drawRect(outer, Paint()..color = color);
      canvas.drawRect(outer, borderPaint);

      final inner = Rect.fromLTWH(
        left + cell * 1.0,
        top + cell * innerTopOffset,
        cell * 4.0,
        cell * 4.0,
      );
      canvas.drawRect(inner, Paint()..color = Colors.white);
      canvas.drawRect(inner, borderPaint);

      final spotOffsets = <Offset>[
        Offset(inner.left + cell * 1.15, inner.top + cell * 1.15),
        Offset(inner.left + cell * 2.85, inner.top + cell * 1.15),
        Offset(inner.left + cell * 1.15, inner.top + cell * 2.85),
        Offset(inner.left + cell * 2.85, inner.top + cell * 2.85),
      ];
      for (final o in spotOffsets) {
        canvas.drawCircle(o, cell * 0.62, Paint()..color = color);
      }
    }

    drawYard(left: 0, top: 0, innerTopOffset: 1.0, color: colors[0]);
    drawYard(left: cell * 9, top: 0, innerTopOffset: 1.0, color: colors[1]);
    drawYard(left: cell * 9, top: cell * 9, innerTopOffset: 0.7, color: colors[2]);
    drawYard(left: 0, top: cell * 9, innerTopOffset: 0.7, color: colors[3]);

    final cLeft = cell * 6;
    final cTop = cell * 6;
    final cRight = cell * 9;
    final cBottom = cell * 9;
    final center = Offset(cell * 7.5, cell * 7.5);

    void drawTriangle(Offset p1, Offset p2, Color color) {
      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(center.dx, center.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(path, borderPaint);
    }

    drawTriangle(Offset(cLeft, cTop), Offset(cLeft, cBottom), colors[0]);
    drawTriangle(Offset(cLeft, cTop), Offset(cRight, cTop), colors[1]);
    drawTriangle(Offset(cRight, cTop), Offset(cRight, cBottom), colors[2]);
    drawTriangle(Offset(cLeft, cBottom), Offset(cRight, cBottom), colors[3]);

    const starCells = <(int, int)>[
      (6, 1), (2, 6), (1, 8), (6, 12),
      (8, 13), (12, 8), (13, 6), (8, 2),
    ];
    for (final (r, c) in starCells) {
      _drawStar(
        canvas,
        Offset((c + 0.5) * cell, (r + 0.5) * cell),
        cell * 0.34,
        (r == 6 && c == 1) ||
                (r == 1 && c == 8) ||
                (r == 8 && c == 13) ||
                (r == 13 && c == 6)
            ? Colors.white
            : const Color(0xFF78909C),
      );
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = -pi / 2 + i * pi / 5;
      final x = center.dx + r * cos(angle);
      final y = center.dy + r * sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _MasterLudoPainter oldDelegate) => false;
}
