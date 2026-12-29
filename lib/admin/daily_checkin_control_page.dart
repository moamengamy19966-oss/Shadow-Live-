import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'control_firebase.dart';

const String _kWorkerBaseUrl = 'https://shadow-live.moamengamy19966.workers.dev';

class DailyCheckinControlPage extends StatefulWidget {
  const DailyCheckinControlPage({super.key});

  @override
  State<DailyCheckinControlPage> createState() => _DailyCheckinControlPageState();
}

class _DailyCheckinControlPageState extends State<DailyCheckinControlPage> {
  static const _gold = Color(0xFFD7B85A);

  bool _loading = true;
  bool _saving = false;
  bool _enabled = true;
  String? _error;

  late List<Map<String, dynamic>> _rewards;

  @override
  void initState() {
    super.initState();
    _rewards = _defaultRewards();
    _loadConfig();
  }

  List<Map<String, dynamic>> _defaultRewards() => [
        {'day': 1, 'type': 'coins', 'amount': 5000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 2, 'type': 'coins', 'amount': 6000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 3, 'type': 'coins', 'amount': 7000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 4, 'type': 'coins', 'amount': 7500, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 5, 'type': 'coins', 'amount': 8000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 6, 'type': 'coins', 'amount': 9000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
        {'day': 7, 'type': 'coins', 'amount': 10000, 'itemId': '', 'itemName': '', 'days': 3, 'vipLevel': 1},
      ];

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    final user = controlAuth.currentUser;
    if (user == null) throw Exception('not_signed_in');
    final token = await user.getIdToken(true);
    final res = await http.post(
      Uri.parse('$_kWorkerBaseUrl/api/daily-checkin'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode < 200 || res.statusCode >= 300 || data['ok'] != true) {
      throw Exception((data['code'] ?? 'request_failed').toString());
    }
    return data;
  }

  Future<void> _loadConfig() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _post({'action': 'get_config'});
      final cfg = Map<String, dynamic>.from(res['config'] as Map? ?? {});
      final raw = cfg['rewards'] as List<dynamic>? ?? [];
      if (!mounted) return;
      setState(() {
        _enabled = cfg['enabled'] != false;
        if (raw.length == 7) {
          _rewards = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل الإعدادات: $e';
        _loading = false;
      });
    }
  }

  Future<void> _saveConfig() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _post({
        'action': 'save_config',
        'enabled': _enabled,
        'rewards': _rewards,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ تم حفظ إعدادات المكافآت اليومية بنجاح')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر الحفظ: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _typeLabel(String t) => switch (t) {
        'coins' => 'كوينز (Coins)',
        'frame' => 'إطار بروفايل (Frame)',
        'entrance' => 'سيارة دخولية (Entrance)',
        'background' => 'خلفية (Background)',
        'vip' => 'عضوية VIP مؤقتة',
        _ => 'كوينز (Coins)',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🎁 إدارة المكافآت اليومية'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _loadConfig,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(
                    color: const Color(0xFF2A1015),
                    child: ListTile(
                      leading: const Icon(Icons.error_outline, color: Colors.redAccent),
                      title: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                    ),
                  ),
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.card_giftcard_rounded, color: _gold),
                    title: const Text('تفعيل مكافآت الدخول اليومي', style: TextStyle(fontWeight: FontWeight.w900)),
                    subtitle: const Text('إظهار النافذة الملكية وزر الاستلام للمستخدمين يومياً'),
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                  ),
                ),
                const SizedBox(height: 12),
                ...List.generate(_rewards.length, (i) {
                  final item = _rewards[i];
                  final day = i + 1;
                  final type = (item['type'] ?? 'coins').toString();

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(day == 7 ? Icons.workspace_premium_rounded : Icons.calendar_today_rounded, color: _gold),
                              const SizedBox(width: 8),
                              Text(
                                day == 7 ? '👑 اليوم 7 — الجائزة الكبرى' : 'اليوم $day',
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: _gold),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            value: ['coins', 'frame', 'entrance', 'background', 'vip'].contains(type) ? type : 'coins',
                            decoration: const InputDecoration(
                              labelText: 'نوع المكافأة',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'coins', child: Text('كوينز (Coins)')),
                              DropdownMenuItem(value: 'frame', child: Text('إطار بروفايل (Frame)')),
                              DropdownMenuItem(value: 'entrance', child: Text('سيارة دخولية (Entrance)')),
                              DropdownMenuItem(value: 'background', child: Text('خلفية (Background)')),
                              DropdownMenuItem(value: 'vip', child: Text('عضوية VIP مؤقتة')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => item['type'] = v);
                            },
                          ),
                          const SizedBox(height: 10),
                          if (type == 'coins')
                            TextFormField(
                              initialValue: '${item['amount'] ?? 5000}',
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'عدد الكوينز',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => item['amount'] = int.tryParse(v.trim()) ?? 0,
                            )
                          else if (type == 'vip') ...[
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<int>(
                                    value: ((item['vipLevel'] as num?)?.toInt() ?? 1).clamp(1, 10),
                                    decoration: const InputDecoration(
                                      labelText: 'مستوى VIP',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: List.generate(
                                      10,
                                      (lvl) => DropdownMenuItem(value: lvl + 1, child: Text('VIP ${lvl + 1}')),
                                    ),
                                    onChanged: (v) {
                                      if (v != null) setState(() => item['vipLevel'] = v);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    initialValue: '${item['days'] ?? 3}',
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'عدد الأيام',
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (v) => item['days'] = int.tryParse(v.trim()) ?? 1,
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            TextFormField(
                              initialValue: '${item['itemName'] ?? ''}',
                              decoration: InputDecoration(
                                labelText: 'اسم ${_typeLabel(type)} الظاهر للمستخدم',
                                hintText: 'مثال: إطار التاج الملكي',
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (v) => item['itemName'] = v.trim(),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    initialValue: '${item['itemId'] ?? ''}',
                                    decoration: const InputDecoration(
                                      labelText: 'Item ID من المتجر',
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (v) => item['itemId'] = v.trim(),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    initialValue: '${item['days'] ?? 3}',
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'عدد الأيام',
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (v) => item['days'] = int.tryParse(v.trim()) ?? 1,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _saveConfig,
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save_rounded),
                    label: Text(_saving ? 'جار الحفظ...' : 'حفظ إعدادات المكافآت اليومية 💾'),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }
}
