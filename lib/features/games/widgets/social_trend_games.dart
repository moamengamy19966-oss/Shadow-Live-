import 'dart:math';

import 'package:flutter/material.dart';

class SocialTrendGameBoard extends StatefulWidget {
  const SocialTrendGameBoard({
    super.key,
    required this.gameId,
    required this.title,
    required this.accent,
  });

  final String gameId;
  final String title;
  final Color accent;

  @override
  State<SocialTrendGameBoard> createState() => _SocialTrendGameBoardState();
}

class _SocialTrendGameBoardState extends State<SocialTrendGameBoard> {
  final Random _rng = Random();
  int _qIndex = 0;

  // الأبراج
  int _myZodiac = 0;
  int _partnerZodiac = 4;

  // لو خيروك
  int? _selectedOption;

  // X-O
  List<String> _xoBoard = List<String>.filled(9, '');
  String _xoStatus = 'دورك الآن (X)';
  bool _xoGameOver = false;

  // 2048
  List<int> _grid2048 = List<int>.filled(16, 0);
  int _score2048 = 0;

  static const _zodiacs = <({String name, String emoji, String date, String traits, String lucky})>[
    (name: 'الحمل', emoji: '♈', date: '21 مارس - 19 أبريل', traits: 'جريء، قيادي، رومانسي وصريح جداً في مشاعره.', lucky: 'يومك مليء بالطاقة الإيجابية ومفاجأة سارة في الطريق.'),
    (name: 'الثور', emoji: '♉', date: '20 أبريل - 20 مايو', traits: 'وفيّ، هادئ، يعشق الاستقرار والاهتمام بالتفاصيل.', lucky: 'فرصة رائعة لتقوية علاقتك بمن تحب.'),
    (name: 'الجوزاء', emoji: '♊', date: '21 مايو - 20 يونيو', traits: 'اجتماعي، ذكي، سريع البديهة وروحه مرحة.', lucky: 'لقاء أو محادثة شيقة تغير مزاجك للأفضل.'),
    (name: 'السرطان', emoji: '♋', date: '21 يونيو - 22 يوليو', traits: 'حنون، عاطفي، مخلص لأصدقائه ويهتم لمن حوله.', lucky: 'الهدوء والصدق هما مفتاح سعادتك اليوم.'),
    (name: 'الأسد', emoji: '♌', date: '23 يوليو - 22 أغسطس', traits: 'واثق، كريم، كاريزما عالية ويحب التميز.', lucky: 'الأنظار تتجه إليك اليوم، تألق كعادتك.'),
    (name: 'العذراء', emoji: '♍', date: '23 أغسطس - 22 سبتمبر', traits: 'دقيق، ذكي، مخلص ويسعى دائماً للأفضل.', lucky: 'خبر جميل يخص عملاً أو هدفاً كنت تنتظره.'),
    (name: 'الميزان', emoji: '♎', date: '23 سبتمبر - 22 أكتوبر', traits: 'دبلوماسي، أنيق، رومانسي ويبحث عن التوازن.', lucky: 'انسجام رائع مع من حولك وأجواء رومانسية.'),
    (name: 'العقرب', emoji: '♏', date: '23 أكتوبر - 21 نوفمبر', traits: 'غامض، عميق المشاعر، قوي الإرادة ووفيّ.', lucky: 'حدسك قوي اليوم، ثق بإحساسك.'),
    (name: 'القوس', emoji: '♐', date: '22 نوفمبر - 21 ديسمبر', traits: 'متفائل، مغامر، يعشق الحرية والضحك.', lucky: 'مغامرة جديدة أو فكرة ممتعة تسعدك.'),
    (name: 'الجدي', emoji: '♑', date: '22 ديسمبر - 19 يناير', traits: 'طموح، جاد، مسؤول ويعتمد عليه في المواقف الصعبة.', lucky: 'نجاح وتقدير واضح لمجهودك.'),
    (name: 'الدلو', emoji: '♒', date: '20 يناير - 18 فبراير', traits: 'مبتكر، مستقل، صديق رائع وأفكاره خارج الصندوق.', lucky: 'مفاجأة غير متوقعة تضيف البهجة ليومك.'),
    (name: 'الحوت', emoji: '♓', date: '19 فبراير - 20 مارس', traits: 'رومانسي، حالم، حساس وقلبه طيب جداً.', lucky: 'مشاعر دافئة ورسالة تسعد قلبك.'),
  ];

  static const _loveQuestions = <String>[
    'ما هو أكثر تصرف يثبت لك حب الشخص الذي أمامك؟',
    'هل تؤمن بالحب من أول نظرة أم بعد العِشرة والمواقف؟',
    'ما الشيء الذي لا يمكنك مسامحة شريك حياتك عليه أبداً؟',
    'هل الغيرة دليل حب أم قلة ثقة من وجهة نظرك؟',
    'لو عاد بك الزمن، هل ستختار نفس الشخص الذي أحببته؟',
    'ما أجمل رسالة أو كلمة سمعتها من شخص تحبه؟',
    'هل يمكن أن تتحول الصداقة القوية إلى حب حقيقي؟',
    'من يبدأ بالاعتذار أولاً في الحب: المخطئ أم الأكثر حباً؟',
    'ما أغرب موقف رومانسي مررت به في حياتك؟',
    'هل تفضل الحب الهادئ العقلاني أم الحب المليء بالمغامرة؟',
  ];

  static const _truthDareQuestions = <({String type, String text})>[
    (type: 'صراحة 🎭', text: 'من هو أكثر شخص في الروم يضحكك دائماً؟'),
    (type: 'جرأة 🔥', text: 'غَنِّ مقطعاً قصيراً بصوتك في المايك الآن!'),
    (type: 'صراحة 🎭', text: 'ما هو أكبر سر أخفيته عن أقرب أصدقائك؟'),
    (type: 'جرأة 🔥', text: 'أرسل هدية رمزية أو تحية مميزة لأول شخص في الروم!'),
    (type: 'صراحة 🎭', text: 'هل سبق وندمت على قرار اتخذته بسبب العند؟'),
    (type: 'جرأة 🔥', text: 'تحدث باللهجة المصرية أو الخليجية لمدة دقيقة كاملة!'),
    (type: 'صراحة 🎭', text: 'كم نسبة صراحتك مع نفسك ومع الناس من 10؟'),
    (type: 'جرأة 🔥', text: 'امدح 3 أشخاص موجودين في الغرفة الآن!'),
  ];

  static const _wouldRatherQuestions = <({String a, String b})>[
    (a: 'تعيش بدون هاتف لمدة شهر كامل', b: 'تعيش بدون خروج من البيت لمدة شهر'),
    (a: 'تقرأ أفكار الناس لمدة يوم', b: 'تختفي عن الأنظار لمدة يوم'),
    (a: 'تسافر حول العالم مجاناً وحدك', b: 'تعيش في مدينتك مع من تحب'),
    (a: 'تكون غنياً جداً بدون شهرة', b: 'تكون مشهوراً جداً بثروة متوسطة'),
    (a: 'تعرف موعد مستقبلك', b: 'تغير خطأً واحداً من ماضيك'),
    (a: 'تتناول طعامك المفضل فقط طوال حياتك', b: 'تجرب أطعمة جديدة ولا تأكل المفضل أبداً'),
  ];

  static const _whoMostQuestions = <String>[
    'مين فينا أكثر واحد يسهر لحد الصبح؟ 🦉',
    'مين فينا عصبي وبيهدأ بسرعة؟ ⚡',
    'مين فينا أكثر واحد رومانسي في الروم؟ ❤️',
    'مين فينا صوته حلو في الغناء؟ 🎤',
    'مين فينا صاحب أسرع نكتة ودمه خفيف؟ 😂',
    'مين فينا عنيد ومستحيل يعترف بغلطه؟ 😤',
    'مين فينا كريم وما يبخل على أصحابه؟ 🎁',
    'مين فينا بيختفي فجأة ويرجع بعد أيام؟ 👻',
  ];

  @override
  void initState() {
    super.initState();
    _init2048();
  }

  void _init2048() {
    _grid2048 = List<int>.filled(16, 0);
    _score2048 = 0;
    _spawn2048();
    _spawn2048();
  }

  void _spawn2048() {
    final empty = <int>[];
    for (var i = 0; i < 16; i++) {
      if (_grid2048[i] == 0) empty.add(i);
    }
    if (empty.isEmpty) return;
    final idx = empty[_rng.nextInt(empty.length)];
    _grid2048[idx] = _rng.nextInt(10) == 0 ? 4 : 2;
  }

  void _nextQuestion(int maxLen) {
    setState(() {
      _selectedOption = null;
      _qIndex = (_qIndex + 1) % maxLen;
    });
  }
  @override
  Widget build(BuildContext context) {
    return switch (widget.gameId) {
      'zodiac' => _buildZodiacGame(),
      'love_quiz' => _buildCardQuestionGame(
          badge: '❤️ أسئلة في الحب والرومانسية',
          questions: _loveQuestions,
        ),
      'truth_dare' => _buildTruthDareGame(),
      'would_rather' => _buildWouldRatherGame(),
      'who_most' => _buildCardQuestionGame(
          badge: '👥 لعبة مين فينا؟',
          questions: _whoMostQuestions,
        ),
      'xo_game' => _buildXoGame(),
      _ => _build2048Game(),
    };
  }

  Widget _buildZodiacGame() {
    final me = _zodiacs[_myZodiac];
    final partner = _zodiacs[_partnerZodiac];
    final compatibility =
        62 + (((_myZodiac * 7 + _partnerZodiac * 13) % 37));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF1D1038), Color(0xFF0E1428)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x55B96CFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            '✨ اختر برجك لمعرفة صفاتك وحظك وتوافق الحب',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _zodiacs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final z = _zodiacs[i];
                final active = _myZodiac == i;
                return GestureDetector(
                  onTap: () => setState(() => _myZodiac = i),
                  child: Container(
                    width: 64,
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFF7D5CFF).withValues(alpha: .35)
                          : const Color(0xFF151C34),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active
                            ? const Color(0xFFFFD54F)
                            : Colors.white12,
                        width: active ? 1.8 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(z.emoji, style: const TextStyle(fontSize: 22)),
                        const SizedBox(height: 3),
                        Text(
                          z.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${me.emoji} برج ${me.name} (${me.date})',
                  style: const TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'الصفات: ${me.traits}',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'حظك اليوم: ${me.lucky}',
                  style: const TextStyle(
                    color: Color(0xFF49D7FF),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFF5E8E).withValues(alpha: .12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x55FF5E8E)),
            ),
            child: Column(
              children: <Widget>[
                const Text(
                  '❤️ حاسبة توافق الحب مع برج آخر',
                  style: TextStyle(
                    color: Color(0xFFFF80AB),
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: _partnerZodiac,
                  dropdownColor: const Color(0xFF151C34),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF151C34),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  items: List.generate(_zodiacs.length, (i) {
                    final z = _zodiacs[i];
                    return DropdownMenuItem<int>(
                      value: i,
                      child: Text(
                        '${z.emoji} برج ${z.name}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                        ),
                      ),
                    );
                  }),
                  onChanged: (v) {
                    if (v != null) setState(() => _partnerZodiac = v);
                  },
                ),
                const SizedBox(height: 10),
                Text(
                  'نسبة التوافق بين ${me.name} و ${partner.name}: $compatibility%',
                  style: const TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardQuestionGame({
    required String badge,
    required List<String> questions,
  }) {
    final q = questions[_qIndex % questions.length];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF231338), Color(0xFF10172B)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: widget.accent.withValues(alpha: .55)),
      ),
      child: Column(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: TextStyle(
                color: widget.accent,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .32),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Text(
              q,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: () => _nextQuestion(questions.length),
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text(
                'السؤال التالي',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTruthDareGame() {
    final item = _truthDareQuestions[_qIndex % _truthDareQuestions.length];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF2B122C), Color(0xFF10172B)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x55FF5E8E)),
      ),
      child: Column(
        children: <Widget>[
          Text(
            item.type,
            style: const TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .35),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Text(
              item.text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                height: 1.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    setState(() {
                      _qIndex = (_qIndex + 2) % _truthDareQuestions.length;
                    });
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF49D7FF),
                    foregroundColor: Colors.black,
                  ),
                  child: const Text(
                    'صراحة 🎭',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    setState(() {
                      _qIndex = (_qIndex + 1) % _truthDareQuestions.length;
                    });
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF5E8E),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text(
                    'جرأة 🔥',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWouldRatherGame() {
    final item = _wouldRatherQuestions[_qIndex % _wouldRatherQuestions.length];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF11182E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x55FFC84A)),
      ),
      child: Column(
        children: <Widget>[
          const Text(
            '🤔 لو خيروك؟ اختار إجابتك وشاركها في المايك',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 14),
          _choiceTile(0, item.a, const Color(0xFF49D7FF)),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'أو',
              style: TextStyle(
                color: Color(0xFFFFD54F),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          _choiceTile(1, item.b, const Color(0xFFFF5E8E)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _nextQuestion(_wouldRatherQuestions.length),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC84A),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.navigate_next_rounded),
              label: const Text(
                'التحدي التالي',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceTile(int idx, String text, Color color) {
    final picked = _selectedOption == idx;
    return GestureDetector(
      onTap: () => setState(() => _selectedOption = idx),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: picked
              ? color.withValues(alpha: .25)
              : Colors.black.withValues(alpha: .3),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: picked ? color : Colors.white12,
            width: picked ? 1.8 : 1,
          ),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  void _tapXo(int i) {
    if (_xoGameOver || _xoBoard[i].isNotEmpty) return;
    setState(() {
      _xoBoard[i] = 'X';
      if (_checkXoWin('X')) {
        _xoStatus = '🎉 مبروك! فزت في X-O';
        _xoGameOver = true;
        return;
      }
      if (!_xoBoard.contains('')) {
        _xoStatus = '🤝 تعادل!';
        _xoGameOver = true;
        return;
      }
      final empty = <int>[];
      for (var k = 0; k < 9; k++) {
        if (_xoBoard[k].isEmpty) empty.add(k);
      }
      if (empty.isNotEmpty) {
        _xoBoard[empty[_rng.nextInt(empty.length)]] = 'O';
        if (_checkXoWin('O')) {
          _xoStatus = '🤖 فاز الكمبيوتر! حاول مجدداً';
          _xoGameOver = true;
          return;
        }
      }
      if (!_xoBoard.contains('')) {
        _xoStatus = '🤝 تعادل!';
        _xoGameOver = true;
      } else {
        _xoStatus = 'دورك الآن (X)';
      }
    });
  }

  bool _checkXoWin(String p) {
    const lines = <List<int>>[
      <int>[0, 1, 2],
      <int>[3, 4, 5],
      <int>[6, 7, 8],
      <int>[0, 3, 6],
      <int>[1, 4, 7],
      <int>[2, 5, 8],
      <int>[0, 4, 8],
      <int>[2, 4, 6],
    ];
    for (final l in lines) {
      if (_xoBoard[l[0]] == p &&
          _xoBoard[l[1]] == p &&
          _xoBoard[l[2]] == p) {
        return true;
      }
    }
    return false;
  }

  Widget _buildXoGame() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: <Widget>[
          Text(
            _xoStatus,
            style: const TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 220,
            height: 220,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: 9,
              itemBuilder: (context, i) {
                final v = _xoBoard[i];
                return GestureDetector(
                  onTap: () => _tapXo(i),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF18223E),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      v,
                      style: TextStyle(
                        color: v == 'X'
                            ? const Color(0xFF49D7FF)
                            : const Color(0xFFFF5E8E),
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              setState(() {
                _xoBoard = List<String>.filled(9, '');
                _xoStatus = 'دورك الآن (X)';
                _xoGameOver = false;
              });
            },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFC84A),
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text(
              'جولة جديدة',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  void _move2048(int dir) {
    bool moved = false;
    List<int> slide(List<int> row) {
      final nonZero = row.where((e) => e != 0).toList();
      final merged = <int>[];
      int i = 0;
      while (i < nonZero.length) {
        if (i + 1 < nonZero.length && nonZero[i] == nonZero[i + 1]) {
          final val = nonZero[i] * 2;
          _score2048 += val;
          merged.add(val);
          i += 2;
        } else {
          merged.add(nonZero[i]);
          i++;
        }
      }
      while (merged.length < 4) {
        merged.add(0);
      }
      return merged;
    }

    final next = List<int>.from(_grid2048);
    for (int r = 0; r < 4; r++) {
      List<int> line;
      if (dir == 0 || dir == 1) {
        line = <int>[
          next[r * 4],
          next[r * 4 + 1],
          next[r * 4 + 2],
          next[r * 4 + 3],
        ];
        if (dir == 1) line = line.reversed.toList();
        var res = slide(line);
        if (dir == 1) res = res.reversed.toList();
        for (int c = 0; c < 4; c++) {
          if (next[r * 4 + c] != res[c]) moved = true;
          next[r * 4 + c] = res[c];
        }
      } else {
        line = <int>[next[r], next[4 + r], next[8 + r], next[12 + r]];
        if (dir == 3) line = line.reversed.toList();
        var res = slide(line);
        if (dir == 3) res = res.reversed.toList();
        for (int c = 0; c < 4; c++) {
          if (next[c * 4 + r] != res[c]) moved = true;
          next[c * 4 + r] = res[c];
        }
      }
    }
    if (moved) {
      setState(() {
        _grid2048 = next;
        _spawn2048();
      });
    }
  }

  Widget _build2048Game() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF101629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                'النقاط: $_score2048',
                style: const TextStyle(
                  color: Color(0xFFFFD54F),
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              TextButton.icon(
                onPressed: () => setState(_init2048),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('إعادة'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 230,
            height: 230,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: 16,
              itemBuilder: (context, i) {
                final v = _grid2048[i];
                return Container(
                  decoration: BoxDecoration(
                    color: v == 0
                        ? const Color(0xFF18223E)
                        : const Color(0xFF6D27D9).withValues(alpha: .75),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    v == 0 ? '' : '$v',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              IconButton.filled(
                onPressed: () => _move2048(1),
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
              IconButton.filled(
                onPressed: () => _move2048(2),
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
              IconButton.filled(
                onPressed: () => _move2048(3),
                icon: const Icon(Icons.arrow_downward_rounded),
              ),
              IconButton.filled(
                onPressed: () => _move2048(0),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
