import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cam.dart';
import '../models/farm_state.dart' show agoLabel;
import '../models/farm_profile.dart';
import '../services/crop_doctor_ai.dart';
import '../services/diagnosis_service.dart';
import '../services/farm_controller.dart';
import '../services/share_code.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'diagnosis/diagnosis_result_screen.dart';

/// كاميرات ESP32-CAM: آخر صورة لكل كاميرا، وآخر فحص تلقائي، والتحكم بها
class CamerasScreen extends StatefulWidget {
  const CamerasScreen({super.key});

  @override
  State<CamerasScreen> createState() => _CamerasScreenState();
}

class _CamerasScreenState extends State<CamerasScreen> {
  final Map<String, CamData> localCams = {}; // كاميرات محلية بعنوان IP
  final Set<String> busy = {};

  String get _key => 'local_cams_${FarmScope.read(context).current?.id ?? ''}';

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    final ips = (await SharedPreferences.getInstance()).getStringList(_key) ?? [];
    for (final ip in ips) {
      localCams[ip] = CamData(ip)..localIp = ip;
    }
    if (mounted) setState(() {});
    for (final c in localCams.values) {
      _fetchLocal(c);
    }
  }

  Future<void> _saveLocal() async =>
      (await SharedPreferences.getInstance()).setStringList(_key, localCams.keys.toList());

  Future<void> _fetchLocal(CamData c) async {
    final ip = c.localIp!;
    try {
      final m = await http.get(Uri.parse('http://$ip/meta')).timeout(const Duration(seconds: 5));
      if (m.statusCode == 200) c.meta = (jsonDecode(utf8.decode(m.bodyBytes)) as Map).cast<String, dynamic>();
      final i = await http.get(Uri.parse('http://$ip/latest.jpg')).timeout(const Duration(seconds: 8));
      if (i.statusCode == 200) {
        c.image = i.bodyBytes;
        c.imageAt = DateTime.now();
      }
      final d = await http.get(Uri.parse('http://$ip/dx')).timeout(const Duration(seconds: 5));
      if (d.statusCode == 200) {
        final j = jsonDecode(utf8.decode(d.bodyBytes));
        if (j is Map && j.isNotEmpty) c.dx = j.cast<String, dynamic>();
      }
      c.online = true;
    } catch (_) {
      c.online = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _command(FarmController ctrl, CamData c, String cmd) async {
    if (ctrl.role < roleWorker) {
      showResult(context, {'ok': false, 'msg': 'لا تملك صلاحية التحكم بالكاميرا'});
      return;
    }
    setState(() => busy.add('${c.id}$cmd'));
    var ok = false;
    if (c.localIp != null) {
      try {
        final r = await http.get(Uri.parse('http://${c.localIp}/${cmd == 'capture' ? 'capture' : 'diagnose'}')).timeout(const Duration(seconds: 15));
        ok = r.statusCode == 200 && r.body != 'no key';
        if (cmd == 'diagnose' && ok) await Future.delayed(const Duration(seconds: 25));
        await _fetchLocal(c);
      } catch (_) {}
    } else {
      ok = await ctrl.sendCam(c.id, {'cmd': cmd});
      if (ok) await Future.delayed(Duration(seconds: cmd == 'capture' ? 4 : 2));
    }
    if (!mounted) return;
    setState(() => busy.remove('${c.id}$cmd'));
    showResult(context, {
      'ok': ok,
      'msg': ok ? null : (c.hasKey || cmd == 'capture' ? 'لم تستجب الكاميرا' : 'أرسل مفتاح الذكاء الاصطناعي للكاميرا من إعداداتها'),
    }, okText: cmd == 'capture' ? 'طُلبت صورة جديدة' : 'بدأ الفحص — تصل النتيجة خلال نصف دقيقة');
  }

  void _openReport(FarmController ctrl, CamData c) {
    final dx = c.dx;
    if (dx == null || c.image == null) return;
    final r = AiReport.fromJson(dx, '${dx['model'] ?? 'cam'}');
    final st = ctrl.state;
    final out = DiagnosisOutput(
      [Candidate(r.diseaseKey, r.confidence), ...r.alternatives.map((a) => Candidate(a.nameAr, a.p))],
      r.affected,
      false,
      ai: r,
      snap: st == null ? null : FarmSnapshot.from(st, c.zone),
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DiagnosisResultScreen(bytes: c.image!, output: out, crop: c.crop, part: 'ورقة (كاميرا)', zone: c.zone)),
    );
  }

  Future<void> _settings(FarmController ctrl, CamData c) async {
    final name = TextEditingController(text: c.name);
    var zone = c.zone, crop = c.crop, auto = c.autoDx, flash = c.meta['flash'] == true;
    var times = [...c.times];
    while (times.length < 2) {
      times.add(255);
    }
    var sendKey = false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('إعدادات الكاميرا', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
              const SizedBox(height: 10),
              PillSegments(labels: const ['ق1', 'ق2', 'ق3'], selected: zone - 1, onChanged: (i) => setS(() => zone = i + 1)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: ['طماطم', 'خيار', 'فلفل', 'باذنجان', 'فراولة', 'خس']
                    .map((x) => ChoiceChip(label: Text(x), selected: crop == x, onSelected: (_) => setS(() => crop = x)))
                    .toList(),
              ),
              for (var i = 0; i < 2; i++)
                NumberStepper(
                  label: 'موعد التصوير ${i + 1}${times[i] > 23 ? ' (معطل)' : ''}',
                  value: times[i] > 23 ? 24 : times[i].toDouble(),
                  min: 0,
                  max: 24,
                  unit: ':00',
                  onChanged: (v) => setS(() => times[i] = v >= 24 ? 255 : v.round()),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('فحص تلقائي بطبيب النبات بعد كل تصوير', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('حتى 4 فحوصات يومياً — يرسل إشعاراً عند الإصابة'),
                value: auto,
                onChanged: (v) => setS(() => auto = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('فلاش عند التصوير'),
                value: flash,
                onChanged: (v) => setS(() => flash = v),
              ),
              if (c.localIp == null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إرسال مفتاح الذكاء الاصطناعي من هذا الجوال للكاميرا'),
                  subtitle: Text(c.hasKey ? 'الكاميرا لديها مفتاح' : 'مطلوب للفحص التلقائي'),
                  value: sendKey,
                  onChanged: (v) => setS(() => sendKey = v ?? false),
                ),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
            ]),
          ),
        ),
      ),
    );
    final n = name.text.trim();
    name.dispose();
    if (ok != true || !mounted) return;
    final cmd = <String, dynamic>{'cmd': 'config', 'name': n, 'zone': zone, 'crop': crop, 'times': times, 'auto': auto, 'flash': flash};
    if (sendKey) {
      final ds = await DoctorSettings.load();
      if (!ds.cloudReady) {
        if (mounted) showResult(context, {'ok': false, 'msg': 'لا يوجد مفتاح محفوظ — أضفه من إعدادات طبيب النبات أولاً'});
        return;
      }
      cmd['key'] = ds.apiKey;
      cmd['model'] = ds.model;
    }
    final sent = await ctrl.sendCam(c.id, cmd);
    if (mounted) showResult(context, {'ok': sent, 'msg': sent ? null : 'تعذر الإرسال — الإعدادات تتطلب اتصالاً عبر الإنترنت'}, okText: 'حُفظت إعدادات الكاميرا');
  }

  Future<void> _addLocal() async {
    final ip = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('كاميرا على الشبكة المحلية'),
        content: TextField(
          controller: ip,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'عنوان IP', hintText: '192.168.1.60'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
        ],
      ),
    );
    final v = ip.text.trim();
    ip.dispose();
    if (ok != true || v.isEmpty) return;
    final c = CamData(v)..localIp = v;
    setState(() => localCams[v] = c);
    await _saveLocal();
    _fetchLocal(c);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = FarmScope.of(context);
    final all = [...ctrl.cams.values, ...localCams.values];
    final isLocal = ctrl.current?.mode == ConnMode.local;
    return Scaffold(
      appBar: AppBar(
        title: const Text('كاميرات النباتات'),
        actions: [
          IconButton(
            tooltip: 'إضافة كاميرا محلية',
            icon: const Icon(Icons.add_a_photo_outlined),
            onPressed: _addLocal,
          ),
        ],
      ),
      body: all.isEmpty
          ? EmptyState(
              icon: Icons.photo_camera_outlined,
              title: 'لا توجد كاميرات بعد',
              subtitle: isLocal
                  ? 'أضف الكاميرا بعنوان IP من زر الإضافة في الأعلى'
                  : 'شغّل ESP32-CAM ببرنامج SparkCam وأدخل في بوابة إعدادها معرّف المزرعة ${ctrl.state?.deviceId ?? ctrl.current?.deviceId ?? ''} وبيانات MQTT نفسها، فتظهر هنا تلقائياً.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [for (final c in all) _camCard(ctrl, c)],
            ),
    );
  }

  Widget _camCard(FarmController ctrl, CamData c) {
    final dx = c.dx;
    final r = dx == null ? null : AiReport.fromJson(dx, '');
    final dxAge = c.dxTs > 0 ? agoLabel(DateTime.now().millisecondsSinceEpoch ~/ 1000 - c.dxTs) : '';
    final shot = c.shotTime;
    final sick = r != null && r.diseaseKey != 'healthy' && r.severity >= 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: c.image == null
                  ? Container(color: const Color(0xFF1C2A22), child: const Icon(Icons.photo_camera_outlined, color: Colors.white38, size: 60))
                  : GestureDetector(
                      onTap: () => showDialog(
                        context: context,
                        builder: (_) => Dialog(child: InteractiveViewer(child: Image.memory(c.image!))),
                      ),
                      child: Image.memory(c.image!, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: c.online ? AppColors.green : AppColors.muted, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(c.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
                Text('ق${c.zone} · ${c.crop}', style: const TextStyle(color: AppColors.muted)),
              ]),
              Text(
                '${shot == null ? 'لا توجد صورة' : 'آخر صورة ${agoLabel(DateTime.now().difference(shot).inSeconds)}'}'
                '${c.times.where((t) => t < 24).isNotEmpty ? ' · يصوّر ${c.times.where((t) => t < 24).map((t) => '$t:00').join(' و')}' : ''}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              if (r != null) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => _openReport(ctrl, c),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: sick ? AppColors.redSoft : AppColors.greenSoft, borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Icon(sick ? Icons.coronavirus_outlined : Icons.verified_outlined, color: sick ? AppColors.red : AppColors.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${r.nameAr} · ثقة ${(r.confidence * 100).round()}%${dxAge.isNotEmpty ? ' · $dxAge' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      const Text('التقرير', style: TextStyle(fontWeight: FontWeight.w700)),
                      const Icon(Icons.chevron_left_rounded),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy.contains('${c.id}capture') ? null : () => _command(ctrl, c, 'capture'),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('التقاط'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy.contains('${c.id}diagnose') ? null : () => _command(ctrl, c, 'diagnose'),
                    icon: busy.contains('${c.id}diagnose')
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.local_florist_outlined),
                    label: const Text('فحص الآن'),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: c.localIp != null ? 'حذف' : 'الإعدادات',
                  onPressed: c.localIp != null
                      ? () async {
                          setState(() => localCams.remove(c.id));
                          await _saveLocal();
                        }
                      : () => _settings(ctrl, c),
                  icon: Icon(c.localIp != null ? Icons.delete_outline : Icons.tune_rounded),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
