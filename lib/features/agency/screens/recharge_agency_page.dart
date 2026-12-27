import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

class RechargeAgencyPage extends StatefulWidget {
  const RechargeAgencyPage({super.key});
  @override
  State<RechargeAgencyPage> createState() => _RechargeAgencyPageState();
}

class _RechargeAgencyPageState extends State<RechargeAgencyPage> {
  static final String _workerBaseUrl =
      'https://${['shadow-live', 'moamengamy19966', 'workers', 'dev'].join('.')}';
  static const _gold = Color(0xFFFFD54A);
  static const _pink = Color(0xFFE000FF);

  final _recipientCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();

  final _adminTargetCtrl = TextEditingController();
  final _adminStockCtrl = TextEditingController(text: '10000');
  final _adminBonusCtrl = TextEditingController(text: '0');
  bool _adminEnable = true;

  bool _loading = true;
  bool _submitting = false;
  bool _isOwner = false;
  bool _isAgent = false;
  int _stockBalance = 0;
  double _bonusPercent = 0;
  List<Map<String, dynamic>> _history = [];
  bool _isFrozen = false;
  List<Map<String, dynamic>> _agents = [];
  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _recipientCtrl.dispose();
    _amountCtrl.dispose();
    _adminTargetCtrl.dispose();
    _adminStockCtrl.dispose();
    _adminBonusCtrl.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _postApi(Map<String, dynamic> payload) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('يرجى تسجيل الدخول أولاً');
    final token = await user.getIdToken();
    final res = await http
        .post(
          Uri.parse('$_workerBaseUrl/api/recharge-agency'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 20));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 200 && res.statusCode < 300 && body['ok'] == true) {
      return body;
    }
    throw Exception((body['message'] ?? 'تعذر تنفيذ العملية').toString());
  }

  Future<void> _loadStatus() async {
    setState(() => _loading = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        final snap = await FirebaseFirestore.instance.collection('users').doc(uid).get();
        final u = snap.data() ?? {};
        final role = (u['role'] ?? '').toString().toLowerCase();
        _isOwner = role == 'owner' || u['isOwner'] == true || u['superAdmin'] == true;
      }
            final res = await _postApi({'action': 'get_status'});
      List<Map<String, dynamic>> agentsList = [];
      if (_isOwner) {
        final listRes = await _postApi({'action': 'admin_list_agents'});
        agentsList = ((listRes['agents'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _isAgent = res['isRechargeAgent'] == true;
        _isFrozen = res['rechargeAgentFrozen'] == true;
        _stockBalance = (res['agencyRechargeBalance'] as num?)?.toInt() ?? 0;
        _bonusPercent = (res['agencyBonusPercent'] as num?)?.toDouble() ?? 0;
        _history = ((res['history'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _agents = agentsList;
      });
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg, {bool ok = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, textDirection: TextDirection.rtl),
        backgroundColor: ok ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
      ),
    );
  }
  Future<void> _submitTransfer() async {
    if (_submitting) return;
    final id = _recipientCtrl.text.trim();
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (id.isEmpty) {
      _toast('أدخل رقم ID المستلم');
      return;
    }
    if (amount < 10) {
      _toast('الحد الأدنى للشحن 10 عملات');
      return;
    }
    setState(() => _submitting = true);
    try {
      final res = await _postApi({
        'action': 'transfer',
        'recipientId': id,
        'amount': amount,
      });
      _recipientCtrl.clear();
      _amountCtrl.clear();
      _toast(
        'تم شحن ${res['totalCoins']} عملة إلى ${res['recipientName']} (${res['recipientPublicId']}) بنجاح!',
        ok: true,
      );
      await _loadStatus();
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitAdminConfigure() async {
    if (_submitting) return;
    final targetId = _adminTargetCtrl.text.trim();
    if (targetId.isEmpty) {
      _toast('أدخل رقم ID المستخدم');
      return;
    }
    final addBalance = int.tryParse(_adminStockCtrl.text.trim()) ?? 0;
    final bonus = double.tryParse(_adminBonusCtrl.text.trim()) ?? 0;
    setState(() => _submitting = true);
    try {
      final res = await _postApi({
        'action': 'admin_configure',
        'targetId': targetId,
        'enable': _adminEnable,
        'addBalance': addBalance,
        'bonusPercent': bonus,
      });
      _toast(
        'تم تحديث وكالة الشحن للمستخدم ${res['username']} (${res['publicId']}) • الرصيد: ${res['agencyRechargeBalance']}',
        ok: true,
      );
      await _loadStatus();
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
  Future<void> _controlAgent(String targetId, String mode, String label) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _postApi({
        'action': 'admin_configure',
        'targetId': targetId,
        'mode': mode,
      });
      _toast('تم تنفيذ: $label بنجاح', ok: true);
      await _loadStatus();
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
  InputDecoration _dec(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
        prefixIcon: Icon(icon, color: _gold),
        filled: true,
        fillColor: const Color(0x99111A2B),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF34435A)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _pink, width: 1.6),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF03050D),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0B1120),
          title: const Text('وكالة الشحن', style: TextStyle(fontWeight: FontWeight.w900)),
          actions: [
            IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadStatus),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: _gold))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_isOwner) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131B2E),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _pink.withValues(alpha: .5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('إدارة وتفعيل وكلاء الشحن (المالك)',
                              style: TextStyle(color: _gold, fontSize: 16, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _adminTargetCtrl,
                            style: const TextStyle(color: Colors.white),
                            decoration: _dec('رقم ID المستخدم (مثال: 111)', Icons.badge_rounded),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _adminStockCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  style: const TextStyle(color: Colors.white),
                                  decoration: _dec('إضافة رصيد عملات', Icons.monetization_on_rounded),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 120,
                                child: TextField(
                                  controller: _adminBonusCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  style: const TextStyle(color: Colors.white),
                                  decoration: _dec('بونص %', Icons.percent_rounded),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('تفعيل صفة وكيل شحن', style: TextStyle(color: Colors.white)),
                            value: _adminEnable,
                            activeColor: _gold,
                            onChanged: (v) => setState(() => _adminEnable = v),
                          ),
                          ElevatedButton(
                            onPressed: _submitting ? null : _submitAdminConfigure,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _pink,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            child: const Text('حفظ وتفعيل الوكيل', style: TextStyle(fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                                        Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _gold.withValues(alpha: .35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('وكلاء الشحن المفعّلون (${_agents.length})',
                              style: const TextStyle(color: _gold, fontSize: 16, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 10),
                          if (_agents.isEmpty)
                            const Text('لا يوجد وكلاء شحن حالياً', style: TextStyle(color: Colors.white54))
                          else
                            ..._agents.map((ag) {
                              final frozen = ag['rechargeAgentFrozen'] == true;
                              final pid = (ag['publicId'] ?? '').toString();
                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E293B),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: frozen ? Colors.orangeAccent : Colors.white12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text('${ag['username']} (ID: $pid)',
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: frozen ? Colors.orange.withValues(alpha: .2) : Colors.green.withValues(alpha: .2),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(frozen ? 'موقوف مؤقتاً' : 'نشط',
                                              style: TextStyle(color: frozen ? Colors.orangeAccent : Colors.greenAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text('الرصيد: ${ag['agencyRechargeBalance']} 🪙  •  البونص: ${ag['agencyBonusPercent']}%',
                                        style: const TextStyle(color: _gold, fontSize: 13, fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton(
                                          onPressed: _submitting ? null : () => _controlAgent(pid, frozen ? 'unfreeze' : 'freeze', frozen ? 'إعادة تشغيل الوكيل' : 'إيقاف الوكيل مؤقتاً'),
                                          child: Text(frozen ? 'إعادة تشغيل' : 'إيقاف مؤقت', style: const TextStyle(fontSize: 12)),
                                        ),
                                        OutlinedButton(
                                          onPressed: _submitting ? null : () => _controlAgent(pid, 'zero', 'تصفير رصيد الوكيل'),
                                          child: const Text('تصفير الرصيد', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                                        ),
                                        OutlinedButton(
                                          onPressed: _submitting ? null : () => _controlAgent(pid, 'revoke', 'إلغاء الوكالة نهائياً'),
                                          child: const Text('إلغاء الوكالة', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (!_isAgent && !_isOwner)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: const Column(
                        children: [
                          Icon(Icons.storefront_rounded, color: _gold, size: 54),
                          SizedBox(height: 12),
                          Text('حسابك غير مفعّل كوكالة شحن حالياً',
                              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                          SizedBox(height: 8),
                          Text('تواصل مع إدارة Memo Live لتفعيل وكالة الشحن لحسابك وشحن رصيد الوكالة.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white60, fontSize: 13)),
                        ],
                      ),
                    ),
                  if (_isAgent) ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF4C1D95), Color(0xFF831843)]),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _gold.withValues(alpha: .5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('رصيد وكالة الشحن المتاح', style: TextStyle(color: Colors.white70, fontSize: 13)),
                          const SizedBox(height: 6),
                          Text('$_stockBalance 🪙',
                              style: const TextStyle(color: _gold, fontSize: 28, fontWeight: FontWeight.w900)),
                          if (_bonusPercent > 0) ...[
                            const SizedBox(height: 4),
                            Text('بونص إضافي للمستخدمين: ${_bonusPercent.toStringAsFixed(0)}%',
                                style: const TextStyle(color: Colors.greenAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _recipientCtrl,
                      style: const TextStyle(color: Colors.white),
                      decoration: _dec('أدخل رقم ID اللاعب المستلم', Icons.person_search_rounded),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _amountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(color: Colors.white),
                      decoration: _dec('كمية العملات المراد شحنها', Icons.monetization_on_rounded),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _submitting ? null : _submitTransfer,
                      icon: const Icon(Icons.bolt_rounded),
                      label: const Text('شحن فوري للاعب', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text('سجل عمليات الشحن الأخيرة',
                        style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (_history.isEmpty)
                      const Text('لا توجد عمليات شحن سابقة', style: TextStyle(color: Colors.white38))
                    else
                      ..._history.map((h) => Card(
                            color: const Color(0xFF111827),
                            child: ListTile(
                              leading: const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
                              title: Text('${h['recipientName']} (${h['recipientPublicId']})',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                              subtitle: Text('الكمية: ${h['baseCoins']} + بونص: ${h['bonusCoins']}',
                                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
                              trailing: Text('+${h['totalCoins']} 🪙',
                                  style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
                            ),
                          )),
                  ],
                ],
              ),
      ),
    );
  }
}
