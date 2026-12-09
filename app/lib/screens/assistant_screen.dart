import 'package:flutter/material.dart';

import '../services/assistant_service.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'diagnosis/doctor_settings_screen.dart';

/// المساعد الزراعي: محادثة بالعربية تعرف قراءات المزرعة وسجلها وتشخيصاتها
class AssistantScreen extends StatefulWidget {
  final String? initial;
  const AssistantScreen({super.key, this.initial});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<ChatMsg> msgs = [];
  bool busy = false;
  String? farmId;
  final Set<String> _done = {};

  static const _suggestions = [
    'كيف حال المزرعة اليوم؟',
    'ليش أوراق الطماطم بتصفر؟',
    'هل كمية الري مناسبة لعمر النبات؟',
    'كيف أقلل استهلاك الماء والسماد؟',
    'ماذا أفعل قبل موجة الحر؟',
  ];

  @override
  void initState() {
    super.initState();
    farmId = FarmScope.read(context).current?.id;
    _load();
  }

  Future<void> _load() async {
    if (farmId != null) msgs = await AssistantService.instance.load(farmId!);
    if (!mounted) return;
    setState(() {});
    _toEnd();
    if (widget.initial != null) _send(widget.initial!);
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _send(String q) async {
    q = q.trim();
    if (q.isEmpty || busy) return;
    final c = FarmScope.read(context);
    final history = List<ChatMsg>.from(msgs);
    setState(() {
      msgs.add(ChatMsg('user', q));
      busy = true;
      _input.clear();
    });
    _toEnd();
    try {
      final r = await AssistantService.instance.ask(c, history, q);
      msgs.add(r);
    } catch (e) {
      msgs.add(ChatMsg('assistant', 'تعذر الرد: ${'$e'.replaceFirst('Exception: ', '')}'));
    }
    if (farmId != null) await AssistantService.instance.save(farmId!, msgs);
    if (!mounted) return;
    setState(() => busy = false);
    _toEnd();
  }

  Future<void> _runAction(FarmController c, AssistantAction a, String key) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تنفيذ على المزرعة'),
        content: Text('${a.label(c.zoneName)}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نفّذ')),
        ],
      ),
    );
    if (ok != true) return;
    final r = await a.run(c);
    if (!mounted) return;
    if (r['ok'] == true) setState(() => _done.add(key));
    showResult(context, r, okText: 'تم: ${a.label(c.zoneName)}');
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المساعد الزراعي', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('يعرف قراءات مزرعتك وسجلها', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          IconButton(
            tooltip: 'محادثة جديدة',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              if (farmId != null) await AssistantService.instance.clear(farmId!);
              setState(() => msgs = []);
            },
          ),
          IconButton(
            tooltip: 'المفتاح والنموذج',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DoctorSettingsScreen())),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: msgs.isEmpty
              ? ListView(padding: const EdgeInsets.all(18), children: [
                  const AppCard(
                    color: AppColors.greenSoft,
                    child: Text(
                      'اسألني عن مزرعتك: أرى القراءات الحالية، ومراحل النمو، والتنبيهات، والتوقعات، واستهلاك آخر أسبوع، وتشخيصات طبيب النبات. '
                      'وإذا احتاج الأمر أقترح إجراءً تنفذه بضغطة بعد تأكيدك.',
                      style: TextStyle(height: 1.6),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _suggestions.map((s) => ActionChip(label: Text(s), onPressed: () => _send(s))).toList(),
                  ),
                ])
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  itemCount: msgs.length + (busy ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == msgs.length) {
                      return const Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                        ),
                      );
                    }
                    final m = msgs[i];
                    final mine = m.role == 'user';
                    return Align(
                      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: mine ? AppColors.green : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: mine ? null : Border.all(color: AppColors.border),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SelectableText(m.text, style: TextStyle(color: mine ? Colors.white : AppColors.text, height: 1.6, fontSize: 15)),
                          for (var j = 0; j < m.actions.length; j++)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Builder(builder: (_) {
                                final a = m.actions[j];
                                final key = '${m.at.millisecondsSinceEpoch}-$j';
                                final allowed = c.role >= a.minRole;
                                return _done.contains(key)
                                    ? Row(children: [
                                        const Icon(Icons.check_circle, color: AppColors.green, size: 18),
                                        const SizedBox(width: 6),
                                        Text(a.label(c.zoneName), style: const TextStyle(fontWeight: FontWeight.w700)),
                                      ])
                                    : FilledButton.tonalIcon(
                                        onPressed: allowed ? () => _runAction(c, a, key) : null,
                                        icon: const Icon(Icons.bolt_rounded, size: 18),
                                        label: Text(allowed ? a.label(c.zoneName) : '${a.label(c.zoneName)} (لا تملك الصلاحية)'),
                                      );
                              }),
                            ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: InputDecoration(
                    hintText: 'اكتب سؤالك...',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: AppColors.border)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: busy ? null : () => _send(_input.text),
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
