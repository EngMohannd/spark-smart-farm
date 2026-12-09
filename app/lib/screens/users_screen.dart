import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/farm_controller.dart';
import '../services/share_code.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';

/// إدارة المستخدمين: أدوار يفرضها الجهاز نفسه + رموز مشاركة
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  bool? ownerTok;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final r = await FarmScope.read(context).send({'cmd': 'whoami'});
    if (!mounted) return;
    setState(() => ownerTok = r['ok'] == true && r['data'] is Map ? (r['data'] as Map)['ownerTok'] == true : null);
  }

  Future<void> _add(FarmController c) async {
    final name = TextEditingController();
    var role = roleWorker;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('مستخدم جديد'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: name, maxLength: 20, decoration: const InputDecoration(labelText: 'الاسم (مثال: أبو أحمد)')),
              for (var r = roleViewer; r <= roleEngineer; r++)
                RadioListTile<int>(
                  contentPadding: EdgeInsets.zero,
                  value: r,
                  groupValue: role,
                  onChanged: (v) => setS(() => role = v ?? role),
                  title: Text(roleNames[r], style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(roleHints[r]),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    name.dispose();
    if (ok != true || n.isEmpty || !mounted) return;
    final tok = randomToken();
    final r = await c.send({'cmd': 'user_add', 'name': n, 'role': role, 'utok': tok});
    if (!mounted) return;
    if (r['ok'] != true) {
      showResult(context, r);
      return;
    }
    final p = c.current!;
    final farmName = c.state?.name.isNotEmpty == true ? c.state!.name : p.name;
    final code = ShareCode.encode(p: p, farmName: farmName, userName: n, token: tok, role: role);
    await _showCode(n, role, code);
  }

  Future<void> _showCode(String name, int role, String code) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('رمز دخول $name'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('الدور: ${roleNames[role]} — ${roleHints[role]}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10)),
                child: SelectableText(code, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11)),
              ),
              const SizedBox(height: 10),
              const Text(
                'أرسله له على واتساب. يفتح التطبيق ← إضافة مزرعة ← دخول برمز مشاركة. '
                'الرمز يحوي بيانات الاتصال بالخادم، فأرسله لمن تثق به فقط. لن يظهر مرة أخرى، ويمكنك حذف المستخدم لإلغائه.',
                style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.6),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) showResult(context, {'ok': true}, okText: 'نُسخ الرمز');
              },
              child: const Text('نسخ وإغلاق'),
            ),
          ],
        ),
      );

  Future<void> _delete(FarmController c, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف $name؟'),
        content: const Text('يُلغى رمزه فوراً ولن يستطيع التحكم بالمزرعة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final r = await c.send({'cmd': 'user_del', 'name': name});
    if (mounted) showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final users = (c.config['users'] is List ? c.config['users'] as List : const []).whereType<Map>().toList();
    final isOwner = c.role >= roleOwner;

    return Scaffold(
      appBar: AppBar(title: const Text('المستخدمون والصلاحيات')),
      floatingActionButton: isOwner && ownerTok == true && users.length < 6
          ? FloatingActionButton.extended(onPressed: () => _add(c), icon: const Icon(Icons.person_add_alt_1), label: const Text('مستخدم جديد'))
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 96),
        children: [
          AppCard(
            child: Row(children: [
              const IconBubble(Icons.verified_user_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('أنت: ${c.roleUser.isNotEmpty ? c.roleUser : 'المالك'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text('الدور: ${roleNames[c.role.clamp(0, 3)]} — ${roleHints[c.role.clamp(0, 3)]}', style: const TextStyle(color: AppColors.muted)),
                ]),
              ),
            ]),
          ),
          if (isOwner && ownerTok == false) ...[
            const SizedBox(height: 12),
            AppCard(
              color: AppColors.amberSoft,
              onTap: c.current == null
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ConnectScreen(edit: c.current))),
              child: const Text(
                'لإضافة مستخدمين، اكتب مفتاح المالك (API Token) في "رمز الدخول" بإعدادات هذه المزرعة. '
                'بدونه ستفقد صلاحيات المالك بعد إضافة أول مستخدم. اضغط هنا للتعديل.',
                style: TextStyle(height: 1.6),
              ),
            ),
          ],
          SectionTitle(Icons.group_outlined, 'المستخدمون (${users.length}/6)'),
          if (users.isEmpty)
            const AppCard(child: Text('لا يوجد مستخدمون. كل من يملك بيانات الاتصال يُعامل كمالك حتى تضيف أول مستخدم.'))
          else
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: users.map((u) {
                  final r = ((u['role'] as num?)?.toInt() ?? 0).clamp(0, 3);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconBubble(r == roleEngineer ? Icons.engineering_outlined : (r == roleWorker ? Icons.agriculture_outlined : Icons.visibility_outlined)),
                    title: Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('${roleNames[r]} — ${roleHints[r]}'),
                    trailing: isOwner
                        ? IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.red), onPressed: () => _delete(c, '${u['name']}'))
                        : null,
                  );
                }).toList(),
              ),
            ),
          SectionTitle(Icons.shield_outlined, 'كيف تعمل الصلاحيات'),
          const AppCard(
            color: AppColors.blueSoft,
            child: Text(
              'كل أمر يحمل رمز صاحبه، ووحدة التحكم نفسها ترفض ما لا يسمح به دوره، فلا يمكن تجاوزها من التطبيق. '
              'أوامر غير المالك تُسجل في التنبيهات باسم صاحبها.\n\n'
              'تنبيه: من يملك اسم وكلمة مرور خادم MQTT يستطيع تقنياً قراءة الرسائل. لفصل أقوى، أنشئ في HiveMQ بيانات دخول منفصلة لكل مستخدم.',
              style: TextStyle(height: 1.6, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
