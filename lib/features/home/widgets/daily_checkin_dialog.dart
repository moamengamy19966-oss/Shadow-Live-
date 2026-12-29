import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const String _kWorkerBaseUrl = 'https://shadow-live.moamengamy19966.workers.dev';

class DailyCheckInService {
  static Future<Map<String, dynamic>> fetchStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return {'ok': false};
    final token = await user.getIdToken();
    final res = await http.post(
      Uri.parse('$_kWorkerBaseUrl/api/daily-checkin'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'action': 'status'}),
    );
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> claimToday() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return {'ok': false};
    final token = await user.getIdToken();
    final res = await http.post(
      Uri.parse('$_kWorkerBaseUrl/api/daily-checkin'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'action': 'claim'}),
    );
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}

class DailyCheckInDialog extends StatefulWidget {
  const DailyCheckInDialog({
    super.key,
    required this.initialData,
    this.onClaimed,
  });

  final Map<String, dynamic> initialData;
  final VoidCallback? onClaimed;

  @override
  State<DailyCheckInDialog> createState() => _DailyCheckInDialogState();
}

class _DailyCheckInDialogState extends State<DailyCheckInDialog> {
  static const _gold = Color(0xFFFFD54A);
  static const _goldDeep = Color(0xFFE5A91A);
  static const _bgCard = Color(0xFF1A1033);
  static const _tileBg = Color(0xFF251747);

  late int _currentDay;
  late bool _claimedToday;
  late List<Map<String, dynamic>> _rewards;
  bool _claiming = false;

  @override
  void initState() {
    super.initState();
    _currentDay = (widget.initialData['currentDay'] as num?)?.toInt() ?? 1;
    _claimedToday = widget.initialData['claimedToday'] == true;
    final raw = widget.initialData['rewards'] as List<dynamic>? ?? [];
    _rewards = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  String _formatNumber(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  String _rewardLabel(Map<String, dynamic> r) {
    final type = (r['type'] ?? 'coins').toString();
    final amount = (r['amount'] as num?)?.toInt() ?? 0;
    final days = (r['days'] as num?)?.toInt() ?? 0;
    final vip = (r['vipLevel'] as num?)?.toInt() ?? 0;
    final name = (r['itemName'] ?? '').toString().trim();

    if (type == 'coins') return '${_formatNumber(amount)} كوينز';
    if (type == 'vip') return 'VIP $vip ($days أيام)';
    if (type == 'frame') return '${name.isEmpty ? 'إطار ملكي' : name} ($days أيام)';
    if (type == 'entrance') return '${name.isEmpty ? 'دخولية ملكية' : name} ($days أيام)';
    if (type == 'background') return '${name.isEmpty ? 'خلفية حصرية' : name} ($days أيام)';
    return '${_formatNumber(amount)} كوينز';
  }

  IconData _rewardIcon(String type, int day) {
    if (day == 7) return Icons.workspace_premium_rounded;
    if (type == 'vip') return Icons.diamond_rounded;
    if (type == 'frame') return Icons.filter_frames_rounded;
    if (type == 'entrance') return Icons.directions_car_rounded;
    if (type == 'background') return Icons.wallpaper_rounded;
    return Icons.monetization_on_rounded;
  }

  int get _totalCoins {
    int sum = 0;
    for (final r in _rewards) {
      if ((r['type'] ?? 'coins') == 'coins') {
        sum += (r['amount'] as num?)?.toInt() ?? 0;
      }
    }
    return sum;
  }

  Future<void> _handleClaim() async {
    if (_claiming || _claimedToday) return;
    setState(() => _claiming = true);
    try {
      final res = await DailyCheckInService.claimToday();
      if (!mounted) return;
      if (res['ok'] == true) {
        setState(() {
          _claimedToday = true;
          _claiming = false;
        });
        widget.onClaimed?.call();
        final todayReward = _rewards.length >= _currentDay
            ? _rewardLabel(_rewards[_currentDay - 1])
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF2B1854),
            content: Text(
              '🎉 مبروك! تم إضافة مكافأة اليوم ($todayReward) لحسابك',
              style: const TextStyle(color: _gold, fontWeight: FontWeight.bold),
            ),
          ),
        );
      } else {
        setState(() => _claiming = false);
      }
    } catch (_) {
      if (mounted) setState(() => _claiming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeReward = _rewards.length >= _currentDay
        ? _rewards[_currentDay - 1]
        : <String, dynamic>{'type': 'coins', 'amount': 5000};
    final activeLabel = _rewardLabel(activeReward);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 28),
              padding: const EdgeInsets.fromLTRB(16, 44, 16, 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2B1559), _bgCard, Color(0xFF100921)],
                ),
                border: Border.all(color: _gold, width: 1.8),
                boxShadow: [
                  BoxShadow(
                    color: _gold.withValues(alpha: .28),
                    blurRadius: 24,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '🎁 مكافآت الدخول اليومي',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _totalCoins > 0
                        ? 'إجمالي الأسبوع ${_formatNumber(_totalCoins)} كوينز'
                        : 'سجّل دخولك يومياً واحصد الجوائز الملكية',
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _rewards.length >= 6 ? 6 : _rewards.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.86,
                    ),
                    itemBuilder: (_, idx) {
                      final item = _rewards[idx];
                      final day = idx + 1;
                      final isPast = day < _currentDay || (day == _currentDay && _claimedToday);
                      final isToday = day == _currentDay && !_claimedToday;

                      return Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: isToday
                              ? const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xFF5C3A16), Color(0xFF2B1A0D)],
                                )
                              : null,
                          color: isToday ? null : _tileBg,
                          border: Border.all(
                            color: isToday
                                ? _gold
                                : (isPast ? Colors.greenAccent.withValues(alpha: .4) : Colors.white12),
                            width: isToday ? 2 : 1,
                          ),
                          boxShadow: isToday
                              ? [BoxShadow(color: _gold.withValues(alpha: .3), blurRadius: 10)]
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'اليوم $day',
                              style: TextStyle(
                                color: isToday ? _gold : Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Icon(
                              _rewardIcon((item['type'] ?? 'coins').toString(), day),
                              color: _gold,
                                  size: 28,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _rewardLabel(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            if (isPast) ...[
                              const SizedBox(height: 3),
                              const Text(
                                '✓ تم الاستلام',
                                style: TextStyle(
                                  color: Colors.greenAccent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ] else if (isToday) ...[
                              const SizedBox(height: 3),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: _gold,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'اليوم',
                                  style: TextStyle(
                                    color: Color(0xFF1A1033),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  if (_rewards.length >= 7) ...[
                    const SizedBox(height: 10),
                    Builder(
                      builder: (_) {
                        final day7 = _rewards[6];
                        final isPast7 = _currentDay == 7 && _claimedToday;
                        final isToday7 = _currentDay == 7 && !_claimedToday;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: const LinearGradient(
                              colors: [Color(0xFF472916), Color(0xFF28163B)],
                            ),
                            border: Border.all(
                              color: isToday7 ? _gold : _gold.withValues(alpha: .55),
                              width: isToday7 ? 2.2 : 1.3,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: _gold.withValues(alpha: .15),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(Icons.card_giftcard_rounded, color: _gold, size: 30),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      '👑 اليوم 7 — الجائزة الكبرى',
                                      style: TextStyle(
                                        color: _gold,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${_rewardLabel(day7)} + مكافأة كبرى',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isPast7)
                                const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 24),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: _claimedToday
                            ? const LinearGradient(colors: [Color(0xFF2D2645), Color(0xFF231D36)])
                            : const LinearGradient(colors: [_gold, _goldDeep]),
                      ),
                      child: ElevatedButton(
                        onPressed: (_claimedToday || _claiming) ? null : _handleClaim,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: _claiming
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xFF1A1033)),
                              )
                            : Text(
                                _claimedToday
                                    ? '✓ تم استلام مكافأة اليوم — عد غداً'
                                    : 'استلام مكافأة اليوم (+$activeLabel)',
                                style: TextStyle(
                                  color: _claimedToday ? Colors.white60 : const Color(0xFF1A1033),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      '✕ إغلاق',
                      style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [_gold, _goldDeep]),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(color: _gold.withValues(alpha: .5), blurRadius: 16),
                ],
              ),
              child: const Icon(Icons.workspace_premium_rounded, color: Color(0xFF1A1033), size: 38),
            ),
          ],
        ),
      ),
    );
  }
}
