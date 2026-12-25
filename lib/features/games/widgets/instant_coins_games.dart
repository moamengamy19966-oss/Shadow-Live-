import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../services/game_runtime_service.dart';

class InstantCoinsGameBoard extends StatefulWidget {
  const InstantCoinsGameBoard({
    super.key,
    required this.game,
    required this.selectedBet,
    required this.busy,
    required this.onSelectBet,
    required this.onPlay,
  });

  final GameCatalogEntry game;
  final int selectedBet;
  final bool busy;
  final ValueChanged<int> onSelectBet;
  final Future<GameBetResult?> Function({String? choiceId}) onPlay;

  @override
  State<InstantCoinsGameBoard> createState() => _InstantCoinsGameBoardState();
}

class _InstantCoinsGameBoardState extends State<InstantCoinsGameBoard> {
  final Random _rng = Random.secure();
  GameBetResult? _lastResult;
  bool _animating = false;

  // سباق السيارات (30 ثانية + إمكانية اختيار أكثر من سيارة)
  final Map<int, int> _carBets = <int, int>{};
  List<double> _carProgress = <double>[0, 0, 0, 0, 0, 0];
  int _raceSecondsLeft = 30;
  Timer? _raceTimer;
  bool _raceRunning = false;

  // صناديق الكنز
  int? _openedBoxIndex;

  // عجلة الحظ
  double _wheelTurns = 0.0;

  // حجر ورقة مقص
  String _myRps = 'rock';
  String _botRps = 'scissors';

  static const _cars = <({String name, String emoji, Color color})>[
    (name: 'الأحمر', emoji: '🏎️', color: Color(0xFFFF3D57)),
    (name: 'الأزرق', emoji: '🚙', color: Color(0xFF2979FF)),
    (name: 'الأخضر', emoji: '🚕', color: Color(0xFF00E676)),
    (name: 'البنفسجي', emoji: '🚓', color: Color(0xFFD500F9)),
    (name: 'الفضي', emoji: '🚐', color: Color(0xFFB0BEC5)),
    (name: 'الذهبي', emoji: '👑', color: Color(0xFFFFD54F)),
  ];

  @override
  void initState() {
    super.initState();
    _syncRaceTimer();
  }

  @override
  void didUpdateWidget(covariant InstantCoinsGameBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.key != widget.game.key) {
      _lastResult = null;
      _animating = false;
      _openedBoxIndex = null;
      _carBets.clear();
      _carProgress = <double>[0, 0, 0, 0, 0, 0];
      _syncRaceTimer();
    }
  }

  @override
  void dispose() {
    _raceTimer?.cancel();
    super.dispose();
  }

  void _syncRaceTimer() {
    _raceTimer?.cancel();
    if (widget.game.gameId != 'turbo_race') return;
    _raceSecondsLeft = 30;
    _raceRunning = false;
    _raceTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_raceRunning) return;
      if (_raceSecondsLeft > 1) {
        setState(() => _raceSecondsLeft--);
      } else {
        setState(() => _raceSecondsLeft = 0);
        _runTimedRace();
      }
    });
  }

  String _fmt(int v) => v.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]},',
      );

  String _multiplierText(String gameId, String? outcomeId, int stake, int payout) {
    if (payout <= 0) return '×0';
    if (stake > 0) {
      final ratio = payout / stake;
      final clean = ratio == ratio.roundToDouble()
          ? ratio.toInt().toString()
          : ratio.toStringAsFixed(1);
      return '×$clean';
    }
    return switch (outcomeId) {
      'w_25' => '×25',
      'w_15' || 'diamond' => '×15',
      'rank_1' => '×10',
      'w_8' => '×8',
      'w_5' || 'gold' => '×5',
      'w_3' || 'rank_2' => '×3',
      'silver' => '×2.5',
      'w_2' || 'win' => '×2',
      'w_1_5' || 'bronze' || 'rank_3' => '×1.5',
      'draw' => '×1',
      _ => '×0',
    };
  }

  Future<void> _showResultDialog({
    required bool won,
    required int payout,
    required String multiplierLabel,
    String? extraBadge,
    String? extraSubtitle,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: won
                    ? const <Color>[Color(0xFF3D2504), Color(0xFF1A1326)]
                    : const <Color>[Color(0xFF1D243B), Color(0xFF101524)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: won ? const Color(0xFFFFD54F) : Colors.white24,
                width: 2,
              ),
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Colors.black87, blurRadius: 24),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  extraBadge ?? (won ? '🏆' : '💫'),
                  style: const TextStyle(fontSize: 48),
                ),
                const SizedBox(height: 8),
                Text(
                  won ? 'مبروك!' : 'حظ أوفر',
                  style: TextStyle(
                    color: won ? const Color(0xFFFFD54F) : Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (extraSubtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    extraSubtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    children: <Widget>[
                      Text(
                        'نسبة الفوز: $multiplierLabel',
                        style: const TextStyle(
                          color: Color(0xFF49D7FF),
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        won
                            ? 'العملات المكتسبة: +${_fmt(payout)} 🪙'
                            : 'العملات المكتسبة: 0 🪙',
                        style: TextStyle(
                          color: won
                              ? const Color(0xFFFFD54F)
                              : Colors.white60,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor: won
                          ? const Color(0xFFFFC84A)
                          : const Color(0xFF2B3554),
                      foregroundColor: won ? Colors.black : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'متابعة اللعب',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  Future<void> _runTimedRace() async {
    if (_raceRunning || !mounted) return;
    setState(() {
      _raceRunning = true;
      _animating = true;
      _carProgress = <double>[0.06, 0.06, 0.06, 0.06, 0.06, 0.06];
    });

    int winningCar = _rng.nextInt(6);
    int totalWonCoins = 0;
    String bestMultLabel = '×0';
    GameBetResult? lastRes;

    if (_carBets.isNotEmpty) {
      final entries = _carBets.entries.toList(growable: false);
      for (final entry in entries) {
        final carIndex = entry.key;
        final res = await widget.onPlay(choiceId: 'car_$carIndex');
        if (res != null) {
                    lastRes = res;
          final wonCoins = res.payoutCoins ?? 0;
          if (wonCoins > 0) {
            totalWonCoins += wonCoins;
            if (res.outcomeId == 'rank_1') {
              winningCar = carIndex;
              bestMultLabel = '×10';
            } else if (bestMultLabel == '×0') {
                            bestMultLabel = _multiplierText(
                'turbo_race',
                res.outcomeId,
                entry.value,
                wonCoins,
              );
            }
          }
        }
      }
      if (totalWonCoins == 0) {
        final unpicked = List<int>.generate(6, (i) => i)
            .where((i) => !_carBets.containsKey(i))
            .toList(growable: false);
        if (unpicked.isNotEmpty) {
          winningCar = unpicked[_rng.nextInt(unpicked.length)];
        }
      }
    }

    final nextProgress = List<double>.generate(6, (i) {
      if (i == winningCar) return 1.0;
      return 0.62 + _rng.nextDouble() * 0.28;
    });

    if (mounted) {
      setState(() => _carProgress = nextProgress);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    if (!mounted) return;
    final hadBets = _carBets.isNotEmpty;
    final winCarInfo = _cars[winningCar];
    setState(() {
      if (lastRes != null) _lastResult = lastRes;
      _carBets.clear();
      _animating = false;
      _raceRunning = false;
      _raceSecondsLeft = 30;
    });

    if (hadBets && mounted) {
      await _showResultDialog(
        won: totalWonCoins > 0,
        payout: totalWonCoins,
        multiplierLabel: bestMultLabel,
        extraBadge: winCarInfo.emoji,
        extraSubtitle: 'السيارة الفائزة بالمركز الأول: ${winCarInfo.name}',
      );
    }

    if (mounted) {
      setState(() {
        _carProgress = <double>[0, 0, 0, 0, 0, 0];
      });
    }
  }

  Future<void> _triggerInstantPlay({String? choiceId, int? boxIndex}) async {
    if (widget.busy || _animating) return;
    final currentStake = widget.selectedBet;
    setState(() {
      _animating = true;
      if (boxIndex != null) _openedBoxIndex = boxIndex;
      if (widget.game.gameId == 'lucky_wheel') {
        _wheelTurns += 5.0 + _rng.nextDouble() * 2.0;
      }
    });

    final res = await widget.onPlay(choiceId: choiceId);
    if (!mounted) return;

    if (res != null) {
      if (widget.game.gameId == 'rps_coins') {
        final outcome = res.outcomeId ?? 'lose';
        _botRps = _botChoiceForOutcome(_myRps, outcome);
        await Future<void>.delayed(const Duration(milliseconds: 260));
      } else if (widget.game.gameId == 'lucky_wheel') {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      } else if (widget.game.gameId == 'treasure_box') {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    if (!mounted) return;
    setState(() {
      _lastResult = res;
      _animating = false;
    });

    if (res != null && mounted) {
      final payout = res.payoutCoins ?? 0;
      final won = payout > 0;
      final mult = _multiplierText(
        widget.game.gameId,
        res.outcomeId,
        currentStake,
        payout,
      );
      await _showResultDialog(
        won: won,
        payout: payout,
        multiplierLabel: mult,
      );
    }

    if (mounted && widget.game.gameId == 'treasure_box') {
      setState(() => _openedBoxIndex = null);
    }
  }

  String _botChoiceForOutcome(String mine, String outcome) {
    if (outcome == 'draw') return mine;
    if (outcome == 'win') {
      return switch (mine) {
        'rock' => 'scissors',
        'paper' => 'rock',
        _ => 'paper',
      };
    }
    return switch (mine) {
      'rock' => 'paper',
      'paper' => 'scissors',
      _ => 'rock',
    };
  }

  @override
  Widget build(BuildContext context) {
    final gid = widget.game.gameId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _resultBanner(),
        const SizedBox(height: 10),
        if (gid == 'turbo_race')
          _turboRaceBody()
        else if (gid == 'treasure_box')
          _treasureBoxBody()
        else if (gid == 'lucky_wheel')
          _luckyWheelBody()
        else
          _rpsCoinsBody(),
        const SizedBox(height: 12),
        _betChipsBar(),
      ],
    );
  }

  Widget _resultBanner() {
    final res = _lastResult;
    final payout = res?.payoutCoins ?? 0;
    final won = payout > 0;
    final statusText = widget.game.gameId == 'turbo_race'
        ? (_raceRunning
            ? 'السباق جارٍ الآن! 🏁'
            : 'اختر سيارة أو أكثر قبل انتهاء الـ 30 ثانية')
        : (_animating
            ? 'جاري احتساب النتيجة...'
            : res == null
                ? 'اختر قيمة الرهان واضغط للعب فوراً'
                : won
                    ? 'مبروك! ربحت +${_fmt(payout)} كوينز'
                    : 'حظ أوفر في الضربة القادمة');

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: won
              ? const <Color>[Color(0xFF4A3104), Color(0xFF8C5D0A)]
              : const <Color>[Color(0xFF141B30), Color(0xFF1C2542)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: won ? const Color(0xFFFFD54F) : Colors.white12,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            won ? Icons.emoji_events_rounded : Icons.bolt_rounded,
            color: won ? const Color(0xFFFFD54F) : const Color(0xFF49D7FF),
            size: 20,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              statusText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: won ? const Color(0xFFFFD54F) : Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _betChipsBar() {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: widget.game.bets.map((bet) {
        final active = bet == widget.selectedBet;
        return ChoiceChip(
          label: Text(
            _fmt(bet),
            style: TextStyle(
              color: active ? Colors.black : Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
          selected: active,
          selectedColor: const Color(0xFFFFC84A),
          backgroundColor: const Color(0xFF151C32),
          onSelected: (_) => widget.onSelectBet(bet),
        );
      }).toList(growable: false),
    );
  }
  // 1. سباق السيارات الخارقة (جولة 30 ثانية + إمكانية اختيار سيارة أو أكثر)
  Widget _turboRaceBody() {
    final totalRoundStake = _carBets.values.fold<int>(0, (a, b) => a + b);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF0C1222), Color(0xFF141E36)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x44FFC84A), width: 1.3),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _raceSecondsLeft <= 5
                      ? Colors.redAccent.withValues(alpha: .25)
                      : const Color(0xFF49D7FF).withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _raceSecondsLeft <= 5
                        ? Colors.redAccent
                        : const Color(0xFF49D7FF),
                  ),
                ),
                child: Text(
                  _raceRunning
                      ? '🏁 السباق جارٍ...'
                      : '⏱️ متبقي $_raceSecondsLeft ثانية',
                  style: TextStyle(
                    color: _raceSecondsLeft <= 5
                        ? Colors.redAccent
                        : const Color(0xFF49D7FF),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC84A).withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '🏆 الأول ×10  •  🥈 ×3  •  🥉 ×1.5',
                  style: TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...List.generate(6, (i) {
            final car = _cars[i];
            final carStake = _carBets[i] ?? 0;
            final selected = carStake > 0;
            final progress = _carProgress[i].clamp(0.0, 1.0);
            return GestureDetector(
              onTap: (_raceRunning || widget.busy)
                  ? null
                  : () {
                      setState(() {
                        _carBets[i] = carStake + widget.selectedBet;
                      });
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: selected
                      ? car.color.withValues(alpha: .22)
                      : const Color(0xFF182034),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? car.color : Colors.white12,
                    width: selected ? 1.8 : 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 54,
                      child: Text(
                        car.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? Colors.white : Colors.white70,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final maxTravel = (c.maxWidth - 28).clamp(0.0, 500.0);
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: <Widget>[
                              Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0A0E18),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.white10),
                                ),
                              ),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 950),
                                curve: Curves.easeOutCubic,
                                margin: EdgeInsets.only(left: maxTravel * progress),
                                child: Text(
                                  car.emoji,
                                  style: const TextStyle(fontSize: 20),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (selected)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFC84A),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _fmt(carStake),
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                         ),
                        )
                    else
                      const Icon(
                        Icons.sports_score_rounded,
                        color: Colors.white38,
                        size: 16,
                      ),
                  ],
                ),
              ),
            );
          }),
          if (totalRoundStake > 0) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'إجمالي رهانك: ${_fmt(totalRoundStake)} 🪙',
                  style: const TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (!_raceRunning)
                  TextButton(
                    onPressed: () => setState(() => _carBets.clear()),
                    child: const Text(
                      'مسح الاختيارات',
                                        style: TextStyle(color: Colors.redAccent, fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

  // 2. صناديق الكنز الملكية (شكل مميز + إغلاق تلقائي)
  Widget _treasureBoxBody() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF1F1436), Color(0xFF0E1426)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x66FFD54F), width: 1.4),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            'افتح صندوق الكنز واكشف جائزتك الفورية (حتى ×15)',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: List.generate(5, (i) {
              final isOpening = _openedBoxIndex == i;
              return GestureDetector(
                onTap: (_animating || widget.busy)
                    ? null
                    : () => _triggerInstantPlay(choiceId: 'box_$i', boxIndex: i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 94,
                  height: 102,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isOpening
                          ? const <Color>[Color(0xFF7A4D08), Color(0xFFD4941A)]
                          : const <Color>[Color(0xFF332059), Color(0xFF181F3A)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isOpening
                          ? const Color(0xFFFFE082)
                          : const Color(0xAAFFC84A),
                      width: isOpening ? 2.4 : 1.5,
                    ),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x44000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [Color(0xFFFFD54F), Color(0xFFFF8F00)],
                          ),
                          boxShadow: [
                            BoxShadow(color: Colors.black45, blurRadius: 6),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          isOpening ? '✨' : '🧰',
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'جرّب حظك',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFFFFE082),
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  // 3. عجلة الحظ الملكية (نسب الفوز مكتوبة بوضوح داخل القرص)
  Widget _luckyWheelBody() {
    const slices = <({String id, String label, Color color})>[
      (id: 'w_25', label: '×25', color: Color(0xFFFFB300)),
      (id: 'w_1_5', label: '×1.5', color: Color(0xFF1E88E5)),
      (id: 'w_5', label: '×5', color: Color(0xFF8E24AA)),
      (id: 'w_miss', label: '×0', color: Color(0xFF37474F)),
      (id: 'w_15', label: '×15', color: Color(0xFFE53935)),
      (id: 'w_2', label: '×2', color: Color(0xFF00897B)),
      (id: 'w_8', label: '×8', color: Color(0xFFFB8C00)),
      (id: 'w_3', label: '×3', color: Color(0xFF3949AB)),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF151029), Color(0xFF0E1426)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x55FFD54F), width: 1.3),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.arrow_drop_down_rounded,
            color: Color(0xFFFFD54F),
            size: 38,
          ),
          AnimatedRotation(
            turns: _wheelTurns,
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutQuart,
            child: SizedBox(
              width: 215,
              height: 215,
              child: CustomPaint(
                painter: _WheelPainter(slices: slices),
                child: Center(
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1322),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFFFD54F),
                        width: 2.5,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'SPIN',
                      style: TextStyle(
                        color: Color(0xFFFFD54F),
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: (_animating || widget.busy)
                  ? null
                  : () => _triggerInstantPlay(choiceId: 'spin'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC84A),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.autorenew_rounded),
              label: Text(
                'أدر العجلة (${_fmt(widget.selectedBet)})',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 4. حجر ورقة مقص بالعملات
  Widget _rpsCoinsBody() {
    String emojiFor(String move) => switch (move) {
          'rock' => '✊',
          'paper' => '✋',
          _ => '✌️',
        };

    const moves = <({String id, String label, String emoji})>[
      (id: 'rock', label: 'حجر', emoji: '✊'),
      (id: 'paper', label: 'ورقة', emoji: '✋'),
      (id: 'scissors', label: 'مقص', emoji: '✌️'),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          const Text(
            'الفوز ×2  •  التعادل استرجاع الرهان ×1',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  Text(emojiFor(_myRps), style: const TextStyle(fontSize: 40)),
                  const SizedBox(height: 4),
                  const Text(
                    'أنت',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
              const Text(
                'VS',
                style: TextStyle(
                  color: Color(0xFFFFC84A),
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
              Column(
                children: [
                  Text(
                    _animating ? '❓' : emojiFor(_botRps),
                    style: const TextStyle(fontSize: 40),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'الخصم',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: moves.map((m) {
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FilledButton(
                    onPressed: (_animating || widget.busy)
                        ? null
                        : () {
                            setState(() => _myRps = m.id);
                            _triggerInstantPlay(choiceId: m.id);
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1B2542),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0x55FFC84A)),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(m.emoji, style: const TextStyle(fontSize: 22)),
                        const SizedBox(height: 2),
                        Text(
                          m.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({required this.slices});

  final List<({String id, String label, Color color})> slices;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final sweep = (2 * pi) / slices.length;

    final borderPaint = Paint()
      ..color = const Color(0xFFFFD54F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;

    final dividerPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (var i = 0; i < slices.length; i++) {
      final startAngle = -pi / 2 + (i * sweep);
      final slicePaint = Paint()..color = slices[i].color;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 2),
        startAngle,
        sweep,
        true,
        slicePaint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 2),
        startAngle,
        sweep,
        true,
        dividerPaint,
      );

      final midAngle = startAngle + sweep / 2;
      final textOffset = Offset(
        center.dx + cos(midAngle) * (radius * 0.66),
        center.dy + sin(midAngle) * (radius * 0.66),
      );

      final tp = TextPainter(
        text: TextSpan(
          text: slices[i].label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 13.5,
            shadows: [
              Shadow(color: Colors.black87, blurRadius: 4),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.save();
      canvas.translate(textOffset.dx, textOffset.dy);
      canvas.rotate(midAngle + pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    canvas.drawCircle(center, radius - 2, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _WheelPainter oldDelegate) => false;
}
