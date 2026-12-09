import 'package:flutter/material.dart';

import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// تحديث برنامج ESP32 عن بعد من إصدارات GitHub
class FirmwareScreen extends StatefulWidget {
  const FirmwareScreen({super.key});

  @override
  State<FirmwareScreen> createState() => _FirmwareScreenState();
}

class _FirmwareScreenState extends State<FirmwareScreen> {
  bool busy = false;

  Future<void> _run(FarmController c, Map<String, dynamic> cmd) async {
    setState(() => busy = true);
    final r = await c.send(cmd);
    if (!mounted) return;
    setState(() => busy = false);
    showResult(context, r);
  }

  Future<void> _install(FarmController c, String version) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحديث برنامج الجهاز'),
        content: Text(
          'سيُثبَّت الإصدار $version.\n\n'
          '• يتوقف الري وكل الأجهزة دقيقة إلى دقيقتين ثم يعود الجهاز للعمل.\n'
          '• لا تفصل الكهرباء عن الجهاز أثناء التحديث.\n'
          '• تبقى الإعدادات والسجلات كما هي.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حدّث الآن')),
        ],
      ),
    );
    if (ok == true) await _run(c, {'cmd': 'ota_install'});
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final phase = st?.otaPhase ?? 'idle';
    final downloading = phase == 'downloading' || phase == 'done';

    return Scaffold(
      appBar: AppBar(title: const Text('تحديث برنامج الجهاز')),
      body: st == null
          ? const EmptyState(icon: Icons.cloud_sync_outlined, title: 'الجهاز غير متصل')
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const IconBubble(Icons.memory_rounded, size: 50),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('الإصدار الحالي ${st.firmware}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                          Text(
                            st.otaLatest.isEmpty
                                ? 'لم يُفحص بعد'
                                : (st.otaAvailable ? 'يتوفر الإصدار ${st.otaLatest}' : 'أحدث إصدار (${st.otaLatest})'),
                            style: TextStyle(color: st.otaAvailable ? AppColors.green : AppColors.muted, fontWeight: FontWeight.w700),
                          ),
                        ]),
                      ),
                    ]),
                    if (st.otaNotes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(st.otaNotes, style: const TextStyle(height: 1.5)),
                    ],
                    if (downloading) ...[
                      const SizedBox(height: 14),
                      Text(phase == 'done' ? 'اكتمل — يعاد التشغيل' : 'جارٍ التنزيل والتثبيت ${st.otaPct}%',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                            value: st.otaPct / 100, minHeight: 10, color: AppColors.green, backgroundColor: AppColors.border),
                      ),
                    ],
                    if (phase == 'failed' && st.otaError.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('آخر محاولة فشلت: ${st.otaError}', style: const TextStyle(color: AppColors.red)),
                    ],
                  ]),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: busy || downloading || phase == 'checking' ? null : () => _run(c, {'cmd': 'ota_check'}),
                      icon: phase == 'checking'
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.search_rounded),
                      label: const Text('بحث عن تحديث'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy || downloading || !st.otaAvailable ? null : () => _install(c, st.otaLatest),
                      icon: const Icon(Icons.system_update_alt_rounded),
                      label: const Text('تثبيت'),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                const AppCard(
                  color: AppColors.blueSoft,
                  child: Text(
                    'يبحث الجهاز عن التحديثات مرة يومياً في إصدارات مستودع GitHub الخاص بالمشروع، ولا يثبّت شيئاً إلا بأمرك. '
                    'يتحقق من هوية GitHub بشهادات موثوقة ومن سلامة الملف ببصمة MD5 قبل التثبيت. '
                    'لنشر إصدار جديد: غيّر FW_VERSION في config.h ثم ارفع وسماً بنفس الرقم (مثال v1.3.1).',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ),
              ],
            ),
    );
  }
}
