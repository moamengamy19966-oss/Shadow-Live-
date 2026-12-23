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

  // سباق السيارات
  int _selectedCar = 0;
  List<double> _carProgress = <double>[0, 0, 0, 0, 0, 0];

  // صناديق الكنز
  int? _openedBoxIndex;

  // عجلة الحظ
  double _wheelTurns = 0.0;

  // حجر ورقة مقص
  String _myRps = 'rock';
  String _botRps = 'scissors';

  @override
  void didUpdateWidget(covariant InstantCoinsGameBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.key != widget.game.key) {
      _lastResult = null;
      _animating = false;
      _openedBoxIndex = null;
      _carProgress = <double>[0, 0, 0, 0, 0, 0];
    }
  }

  String _fmt(int v) => v.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]},',
      );

  Future<void> _triggerPlay({String? choiceId, int? boxIndex}) async {
    if (widget.busy || _animating) return;
    setState(() {
      _animating = true;
      if (boxIndex != null) _openedBoxIndex = boxIndex;
      if (widget.game.gameId == 'turbo_race') {
        _carProgress = <double>[0.08, 0.08, 0.08, 0.08, 0.08, 0.08];
      }
      if (widget.game.gameId == 'lucky_wheel') {
        _wheelTurns += 4.0 + _rng.nextDouble() * 2.0;
      }
    });

    final res = await widget.onPlay(choiceId: choiceId);
    if (!mounted) return;

    if (res != null) {
      if (widget.game.gameId == 'turbo_race') {
        final outcome = res.outcomeId ?? 'rank_last';
        final targetForMyCar = switch (outcome) {
          'rank_1' => 1.0,
          'rank_2' => 0.88,
          'rank_3' => 0.78,
          _ => 0.58 + _rng.nextDouble() * 0.14,
        };
        final nextProgress = List<double>.generate(6, (i) {
          if (i == _selectedCar) return targetForMyCar;
          if (outcome == 'rank_1') return 0.65 + _rng.nextDouble() * 0.25;
          return 0.72 + _rng.nextDouble() * 0.28;
        });
        setState(() => _carProgress = nextProgress);
        await Future<void>.delayed(const Duration(milliseconds: 520));
      } else if (widget.game.gameId == 'rps_coins') {
        final outcome = res.outcomeId ?? 'lose';
        _botRps = _botChoiceForOutcome(_myRps, outcome);
        await Future<void>.delayed(const Duration(milliseconds: 220));
      } else if (widget.game.gameId == 'lucky_wheel') {
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }
    }

    if (!mounted) return;
    setState(() {
      _lastResult = res;
      _animating = false;
    });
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
    final statusText = _animating
        ? 'جاري احتساب النتيجة...'
        : res == null
            ? 'اختر قيمة الرهان واضغط للعب فوراً'
            : won
                ? 'مبروك! ربحت +${_fmt(payout)} كوينز'
                : 'حظاً أوفر في الضربة القادمة';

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
  // 1. سباق السيارات الخارقة
  Widget _turboRaceBody() {
    const cars = <({String name, String emoji, Color color})>[
      (name: 'الأحمر', emoji: '🏎️', color: Color(0xFFE53935)),
      (name: 'الأزرق', emoji: '🚙', color: Color(0xFF1E88E5)),
      (name: 'الأخضر', emoji: '🚕', color: Color(0xFF43A047)),
      (name: 'البنفسجي', emoji: '🚓', color: Color(0xFF8E24AA)),
      (name: 'الفضي', emoji: '🚐', color: Color(0xFF78909C)),
      (name: 'الذهبي', emoji: '👑', color: Color(0xFFFFB300)),
    ];

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            'الأول ×10  •  الثاني ×3  •  الثالث ×1.5',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          ...List.generate(6, (i) {
            final car = cars[i];
            final selected = _selectedCar == i;
            final progress = _carProgress[i].clamp(0.0, 1.0);
            return GestureDetector(
              onTap: (_animating || widget.busy)
                  ? null
                  : () => setState(() => _selectedCar = i),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? car.color.withValues(alpha: .22)
                      : const Color(0xFF161E36),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected ? const Color(0xFFFFC84A) : Colors.white10,
                    width: selected ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 56,
                      child: Text(
                        car.name,
                        style: TextStyle(
                          color: selected ? const Color(0xFFFFC84A) : Colors.white70,
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final maxTravel = (c.maxWidth - 26).clamp(0.0, 500.0);
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: <Widget>[
                              Container(
                                height: 6,
                                decoration: BoxDecoration(
                                  color: Colors.white10,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 480),
                                curve: Curves.easeOutCubic,
                                margin: EdgeInsets.only(left: maxTravel * progress),
                                child: Text(
                                  car.emoji,
                                  style: const TextStyle(fontSize: 18),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const Icon(Icons.flag_rounded, color: Colors.white38, size: 15),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_animating || widget.busy)
                  ? null
                  : () => _triggerPlay(choiceId: 'car_$_selectedCar'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC84A),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                'انطلاق السباق (${_fmt(widget.selectedBet)})',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 2. صناديق الكنز الملكية
  Widget _treasureBoxBody() {
    final outcome = _lastResult?.outcomeId;
    final multLabel = switch (outcome) {
      'diamond' => '💎 ×15',
      'gold' => '👑 ×5',
      'silver' => '🥈 ×2.5',
      'bronze' => '🥉 ×1.5',
      _ => '💨 فارغ',
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            'اضغط على أي صندوق لفتحه فوراً (جوائز حتى ×15)',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: List.generate(5, (i) {
              final isThisOpened = _openedBoxIndex == i && !_animating && _lastResult != null;
              return GestureDetector(
                onTap: (_animating || widget.busy)
                    ? null
                    : () => _triggerPlay(choiceId: 'box_$i', boxIndex: i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 86,
                  height: 82,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isThisOpened
                          ? const <Color>[Color(0xFF5A3B08), Color(0xFFB57A12)]
                          : const <Color>[Color(0xFF1B2440), Color(0xFF11172B)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isThisOpened
                          ? const Color(0xFFFFD54F)
                          : const Color(0x55FFC84A),
                      width: isThisOpened ? 2 : 1.2,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        isThisOpened ? '✨' : '🎁',
                        style: const TextStyle(fontSize: 28),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isThisOpened ? multLabel : 'صندوق ${i + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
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

  // 3. عجلة الحظ الملكية
  Widget _luckyWheelBody() {
    const slices = <({String id, String label, Color color})>[
      (id: 'w_25', label: '×25', color: Color(0xFFFFB300)),
      (id: 'w_1_5', label: '×1.5', color: Color(0xFF1E88E5)),
      (id: 'w_5', label: '×5', color: Color(0xFF8E24AA)),
      (id: 'w_miss', label: '×0', color: Color(0xFF455A64)),
      (id: 'w_15', label: '×15', color: Color(0xFFE53935)),
      (id: 'w_2', label: '×2', color: Color(0xFF00897B)),
      (id: 'w_8', label: '×8', color: Color(0xFFFB8C00)),
      (id: 'w_3', label: '×3', color: Color(0xFF3949AB)),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: <Widget>[
          const Icon(Icons.arrow_drop_down_rounded, color: Color(0xFFFFD54F), size: 32),
          AnimatedRotation(
            turns: _wheelTurns,
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutQuart,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: <Color>[...slices.map((s) => s.color), slices.first.color],
                ),
                border: Border.all(color: const Color(0xFFFFD54F), width: 4),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Colors.black54, blurRadius: 12),
                ],
              ),
              alignment: Alignment.center,
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1322),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFFD54F), width: 2),
                ),
                alignment: Alignment.center,
                child: const Text(
                  '🎡',
                  style: TextStyle(fontSize: 24),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: slices.map((s) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: s.color.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  s.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_animating || widget.busy)
                  ? null
                  : () => _triggerPlay(choiceId: 'spin'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC84A),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.autorenew_rounded),
              label: Text(
                'أدر العجلة (${_fmt(widget.selectedBet)})',
                style: const TextStyle(fontWeight: FontWeight.w900),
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          const Text(
            'الفوز ×2  •  التعادل استرجاع الرهان ×1',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  Text(emojiFor(_myRps), style: const TextStyle(fontSize: 38)),
                  const SizedBox(height: 4),
                  const Text('أنت', style: TextStyle(color: Colors.white70, fontSize: 12)),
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
                    style: const TextStyle(fontSize: 38),
                  ),
                  const SizedBox(height: 4),
                  const Text('الخصم', style: TextStyle(color: Colors.white70, fontSize: 12)),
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
                            _triggerPlay(choiceId: m.id);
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
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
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
