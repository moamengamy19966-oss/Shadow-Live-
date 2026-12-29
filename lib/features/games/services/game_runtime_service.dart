import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

bool isInstantCoinsGame(String gameId) {
  return gameId == 'slot' ||
      gameId == 'turbo_race' ||
      gameId == 'treasure_box' ||
      gameId == 'lucky_wheel' ||
      gameId == 'rps_coins';
}

class GameCatalogEntry {
  const GameCatalogEntry({
    required this.key,
    required this.gameId,
    required this.mode,
    required this.label,
    required this.targetRtpBps,
    required this.bets,
  });

  final String key;
  final String gameId;
  final String mode;
  final String label;
  final int targetRtpBps;
  final List<int> bets;

  bool get isInstant => isInstantCoinsGame(gameId);

  factory GameCatalogEntry.fromJson(Map<String, dynamic> json) =>
      GameCatalogEntry(
        key: (json['key'] ?? '').toString(),
        gameId: (json['gameId'] ?? '').toString(),
        mode: (json['mode'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        targetRtpBps: (json['targetRtpBps'] as num?)?.toInt() ?? 0,
        bets: json['bets'] is List
            ? (json['bets'] as List)
                .map((value) => (value as num).toInt())
                .toList(growable: false)
            : const <int>[],
      );
}

class GameRuntimeState {
  const GameRuntimeState({
    required this.gameId,
    required this.mode,
    required this.serverNowMs,
    required this.bets,
    required this.round,
    required this.currentRoundSelections,
    required this.lastResult,
    this.recentResults = const <Map<String, dynamic>>[],
    this.serverRoundSelections = const <String, int>{},
    this.totalRoundStakeCoins = 0,
    this.userDailyPayoutCoins = 0,
  });

  final String gameId;
  final String mode;
  final int serverNowMs;
  final List<int> bets;
  final Map<String, dynamic>? round;
  final Map<String, int> currentRoundSelections;
  final Map<String, dynamic>? lastResult;
  final List<Map<String, dynamic>> recentResults;
  final Map<String, int> serverRoundSelections;
  final int totalRoundStakeCoins;
  final int userDailyPayoutCoins;

  factory GameRuntimeState.fromJson(Map<String, dynamic> json) {
    final totals = <String, int>{};
    final raw = json['currentRoundSelections'];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final id = (item['choiceId'] ?? '').toString();
        final amount = (item['amountCoins'] as num?)?.toInt() ?? 0;
        if (id.isNotEmpty && amount > 0) totals[id] = amount;
      }
    }
    final serverTotals = <String, int>{};
    final serverRaw = json['serverRoundSelections'];
    if (serverRaw is List) {
      for (final item in serverRaw.whereType<Map>()) {
        final id = (item['choiceId'] ?? '').toString();
        final amount = (item['amountCoins'] as num?)?.toInt() ?? 0;
        if (id.isNotEmpty && amount > 0) serverTotals[id] = amount;
      }
    }
    return GameRuntimeState(
      gameId: (json['gameId'] ?? '').toString(),
      mode: (json['mode'] ?? '').toString(),
      serverNowMs: (json['serverNowMs'] as num?)?.toInt() ?? 0,
      bets: json['bets'] is List
          ? (json['bets'] as List)
              .map((value) => (value as num).toInt())
              .toList(growable: false)
          : const <int>[],
      round: json['round'] is Map
          ? Map<String, dynamic>.from(json['round'] as Map)
          : null,
      currentRoundSelections: totals,
      lastResult: json['lastResult'] is Map
          ? Map<String, dynamic>.from(json['lastResult'] as Map)
          : null,
      recentResults: json['recentResults'] is List
          ? (json['recentResults'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false)
          : const <Map<String, dynamic>>[],
      serverRoundSelections: serverTotals,
      totalRoundStakeCoins:
          (json['totalRoundStakeCoins'] as num?)?.toInt() ?? 0,
      userDailyPayoutCoins:
          (json['userDailyPayoutCoins'] as num?)?.toInt() ?? 0,
    );
  }
}

class GameBetResult {
  const GameBetResult({
    required this.status,
    required this.gameId,
    required this.roundId,
    required this.totalStakeCoins,
    required this.payoutCoins,
    required this.balanceAfter,
    required this.outcomeId,
    required this.reels,
  });

  final String status;
  final String gameId;
  final String roundId;
  final int totalStakeCoins;
  final int? payoutCoins;
  final int balanceAfter;
  final String? outcomeId;
  final List<String> reels;

  factory GameBetResult.fromJson(Map<String, dynamic> json) => GameBetResult(
        status: (json['status'] ?? '').toString(),
        gameId: (json['gameId'] ?? '').toString(),
        roundId: (json['roundId'] ?? '').toString(),
        totalStakeCoins: (json['totalStakeCoins'] as num?)?.toInt() ?? 0,
        payoutCoins: json['payoutCoins'] is num
            ? (json['payoutCoins'] as num).toInt()
            : null,
        balanceAfter: (json['balanceAfter'] as num?)?.toInt() ?? 0,
        outcomeId:
            json['outcomeId'] == null ? null : json['outcomeId'].toString(),
        reels: json['reels'] is List
            ? (json['reels'] as List)
                .map((value) => value.toString())
                .toList(growable: false)
            : const <String>[],
      );
}

class GameRuntimeService {
    static final http.Client _sharedClient = http.Client();
  static String? _cachedToken;
  static String? _cachedTokenUid;
  static int _cachedTokenAtMs = 0;

  GameRuntimeService({
    http.Client? client,
    String? baseUrl,
  })  : _client = client ?? _sharedClient,
        _baseUrl = baseUrl ?? _defaultBaseUrl();

  final http.Client _client;
  final String _baseUrl;
  int _counter = 0;
  final Map<String, int> _e2eTotals = <String, int>{};
  int _e2eBalance = 100000;
  static const bool _e2eRoomTest = bool.fromEnvironment('E2E_ROOM_TEST');

  static String _defaultBaseUrl() {
    const configured = String.fromEnvironment(
      'SHADOW_CLOUDFLARE_API_BASE_URL',
    );
    if (configured.isNotEmpty) return configured;
    return 'https://shadow-live.moamengamy19966.workers.dev/api';
  }

  Future<String> _token() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) throw StateError('account_required');
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_cachedToken != null &&
        _cachedTokenUid == user.uid &&
        (nowMs - _cachedTokenAtMs) < 2700000) {
      return _cachedToken!;
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('not_signed_in');
    _cachedToken = token;
    _cachedTokenUid = user.uid;
    _cachedTokenAtMs = nowMs;
    return token;
  }


  Future<Map<String, dynamic>> _post(Map<String, dynamic> payload) async {
    final token = await _token();
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/game-runtime'),
          headers: <String, String>{
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 6));

    Map<String, dynamic> decoded = <String, dynamic>{};
    try {
      final value = jsonDecode(response.body);
      if (value is Map) decoded = Map<String, dynamic>.from(value);
    } catch (_) {}

    if (response.statusCode != 200 || decoded['ok'] != true) {
      throw StateError((decoded['code'] ?? 'game_request_failed').toString());
    }
    return decoded;
  }
  Future<List<GameCatalogEntry>> loadCatalog() async {
    if (_e2eRoomTest) {
      return const [
        GameCatalogEntry(
          key: 'greedy_cat',
          gameId: 'greedy_cat',
          mode: '',
          label: 'القط الجشع',
          targetRtpBps: 8500,
          bets: <int>[200, 2000, 20000, 200000],
        ),
        GameCatalogEntry(
          key: 'witch_normal',
          gameId: 'witch',
          mode: 'normal',
          label: 'الساحرة — عادي',
          targetRtpBps: 8500,
          bets: <int>[100, 1000, 10000, 100000],
        ),
        GameCatalogEntry(
          key: 'witch_advanced',
          gameId: 'witch',
          mode: 'advanced',
          label: 'الساحرة — متقدم',
          targetRtpBps: 8500,
          bets: <int>[200, 2000, 20000, 200000],
        ),
        GameCatalogEntry(
          key: 'slot',
          gameId: 'slot',
          mode: '',
          label: 'Shadow Slot',
          targetRtpBps: 8500,
          bets: <int>[200, 1000, 2000, 5000, 10000, 20000, 50000, 100000, 200000],
        ),
        GameCatalogEntry(
          key: 'turbo_race',
          gameId: 'turbo_race',
          mode: '',
          label: 'سباق السيارات الخارقة',
          targetRtpBps: 8500,
          bets: <int>[200, 1000, 2000, 5000, 10000, 50000, 100000],
        ),
        GameCatalogEntry(
          key: 'treasure_box',
          gameId: 'treasure_box',
          mode: '',
          label: 'صناديق الكنز الملكية',
          targetRtpBps: 8500,
          bets: <int>[200, 1000, 2000, 5000, 10000, 50000, 100000],
        ),
        GameCatalogEntry(
          key: 'lucky_wheel',
          gameId: 'lucky_wheel',
          mode: '',
          label: 'عجلة الحظ الملكية',
          targetRtpBps: 8500,
          bets: <int>[200, 1000, 2000, 5000, 10000, 50000, 100000],
        ),
        GameCatalogEntry(
          key: 'rps_coins',
          gameId: 'rps_coins',
          mode: '',
          label: 'حجر ورقة مقص',
          targetRtpBps: 8500,
          bets: <int>[200, 1000, 2000, 5000, 10000, 50000, 100000],
        ),
      ];
    }
    final body = await _post({'action': 'catalog'});
    final raw = body['items'];
    if (raw is! List) return const <GameCatalogEntry>[];
    return raw
        .whereType<Map>()
        .map((item) => GameCatalogEntry.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .where((item) => item.key.isNotEmpty && item.bets.isNotEmpty)
        .toList(growable: false);
  }

  Future<GameRuntimeState> loadState(
    GameCatalogEntry game, {
    String roomId = '',
  }) async {
    final instant = isInstantCoinsGame(game.gameId);
    if (_e2eRoomTest || instant) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (instant) {
        return GameRuntimeState(
          gameId: game.gameId,
          mode: game.mode,
          serverNowMs: now,
          bets: game.bets,
          round: null,
          currentRoundSelections: const <String, int>{},
          lastResult: null,
        );
      }
      return GameRuntimeState(
        gameId: game.gameId,
        mode: game.mode,
        serverNowMs: now,
        bets: game.bets,
        round: <String, dynamic>{
          'roundId': '${game.key}:e2e:1',
          'roundNumber': 1,
          'dayKey': '2026-09-23',
          'opensAtMs': now - 5000,
          'closesAtMs': now + 25000,
          'bettingClosesAtMs': now + 22000,
          'revealAtMs': now + 25000,
          'resultHoldEndsAtMs': now + 29000,
          'nextRoundOpensAtMs': now + 29000,
          'locked': false,
          'status': 'betting',
        },
        currentRoundSelections: Map<String, int>.from(_e2eTotals),
        serverRoundSelections: game.gameId == 'greedy_cat'
            ? const <String, int>{
                'fish15': 42000,
                'steak25': 18000,
                'pepper5': 10000,
                'tomato5': 8000,
              }
            : const <String, int>{},
        lastResult: <String, dynamic>{
          'roundId': '${game.key}:e2e:0',
          'roundNumber': 0,
          'outcomeId': game.gameId == 'greedy_cat' ? 'salad' : 'moon',
          'closedAtMs': now - 5000,
          'topWinners': const <Map<String, dynamic>>[],
          'myRound': null,
        },
        totalRoundStakeCoins: game.gameId == 'greedy_cat' ? 78000 : 0,
        userDailyPayoutCoins: game.gameId == 'greedy_cat' ? 126400 : 0,
        recentResults: const <Map<String, dynamic>>[],
      );
    }
    final body = await _post({
      'action': 'state',
      'gameId': game.gameId,
      if (game.mode.isNotEmpty) 'mode': game.mode,
      if (roomId.trim().isNotEmpty) 'roomId': roomId.trim(),
    });
    return GameRuntimeState.fromJson(body);
  }

  Future<GameBetResult> placeBet({
    required GameCatalogEntry game,
    required String roomId,
    required int amountCoins,
    String? choiceId,
  }) async {
    final instant = isInstantCoinsGame(game.gameId);
    if (_e2eRoomTest) {
      if (_e2eBalance < amountCoins) throw StateError('insufficient_balance');
      _e2eBalance -= amountCoins;
      if (!instant && choiceId != null && choiceId.isNotEmpty) {
        _e2eTotals[choiceId] = (_e2eTotals[choiceId] ?? 0) + amountCoins;
        return GameBetResult(
          status: 'pending',
          gameId: game.gameId,
          roundId: '${game.key}:e2e:1',
          totalStakeCoins: amountCoins,
          payoutCoins: null,
          balanceAfter: _e2eBalance,
          outcomeId: null,
          reels: const <String>[],
        );
      }
      final payout = amountCoins * 2;
      _e2eBalance += payout;
      return GameBetResult(
        status: 'settled',
        gameId: game.gameId,
        roundId: '${game.gameId}:e2e:${DateTime.now().microsecondsSinceEpoch}',
        totalStakeCoins: amountCoins,
        payoutCoins: payout,
        balanceAfter: _e2eBalance,
        outcomeId: 'win',
        reels: const <String>['crown', 'crown', 'fire'],
      );
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'user';
    _counter++;
    final key =
        'game_${uid.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}_'
        '${DateTime.now().microsecondsSinceEpoch}_$_counter';
    final bet = instant
        ? <String, dynamic>{
            'amountCoins': amountCoins,
            if (choiceId != null && choiceId.isNotEmpty) 'choiceId': choiceId,
          }
        : <String, dynamic>{
            'choiceId': choiceId,
            'amountCoins': amountCoins,
          };
    final body = await _post({
      'action': 'placeBet',
      'gameId': game.gameId,
      if (game.mode.isNotEmpty) 'mode': game.mode,
      'roomId': roomId,
      'idempotencyKey': key,
      'bets': <Map<String, dynamic>>[bet],
    });
    return GameBetResult.fromJson(body);
  }

    void close() {}
}
