import 'dart:convert';
import 'dart:math';

import '../models/farm_profile.dart';

/// أدوار المستخدمين — نفس أرقام Role في برنامج ESP32
const roleNames = ['مشاهد', 'عامل', 'مهندس', 'مالك'];
const roleHints = [
  'يرى القراءات والتقارير فقط',
  'يشغّل الري والأجهزة يدوياً',
  'يعدّل الأتمتة والتسميد والمعايرة',
  'كل الصلاحيات: الشبكة والمستخدمين والتحديث',
];
const roleOwner = 3, roleEngineer = 2, roleWorker = 1, roleViewer = 0;

/// أقل دور يسمح بالأمر (مطابق لـ cmdMinRole في commands.h)
int commandMinRole(Map<String, dynamic> cmd) {
  final c = cmd['cmd'];
  const view = {'ping', 'get_state', 'get_config', 'history', 'alerts', 'daylog', 'crops', 'whoami'};
  const work = {'actuator', 'auto', 'irrigate', 'stop'};
  const eng = {'zone_mode', 'fert_mode', 'dose', 'calibrate', 'wx_refresh', 'ota_check', 'sms_test'};
  if (view.contains(c)) return roleViewer;
  if (work.contains(c)) return roleWorker;
  if (eng.contains(c)) return roleEngineer;
  if (c == 'set_config') {
    final k = cmd['config'];
    return (k is Map && (k.containsKey('net') || k.containsKey('gsm'))) ? roleOwner : roleEngineer;
  }
  return roleOwner;
}

String randomToken([int n = 16]) {
  const chars = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
}

/// رمز مشاركة يحوي بيانات الاتصال ورمز المستخدم: SPARK1:<base64url>
class ShareCode {
  static String encode({
    required FarmProfile p,
    required String farmName,
    required String userName,
    required String token,
    required int role,
  }) {
    final j = {
      'n': farmName,
      'u': userName,
      'r': role,
      't': token,
      'm': p.mode == ConnMode.local ? 'l' : 'c',
      'd': p.deviceId,
      'h': p.host,
      'p': p.port,
      'mu': p.username,
      'mp': p.password,
      's': p.tls,
      'lh': p.localHost,
    };
    return 'SPARK1:${base64Url.encode(utf8.encode(jsonEncode(j)))}';
  }

  /// يعيد ملف مزرعة جاهزاً، أو null إذا كان الرمز غير صالح
  static FarmProfile? decode(String code) {
    var c = code.trim();
    final i = c.indexOf('SPARK1:');
    if (i < 0) return null;
    c = c.substring(i + 7).split(RegExp(r'\s')).first;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(c)))) as Map;
      final user = '${j['u'] ?? ''}';
      return FarmProfile(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '${j['n'] ?? 'مزرعة'}${user.isNotEmpty ? ' ($user)' : ''}',
        mode: j['m'] == 'l' ? ConnMode.local : ConnMode.cloud,
        deviceId: '${j['d'] ?? ''}',
        host: '${j['h'] ?? ''}',
        port: (j['p'] as num?)?.toInt() ?? 8883,
        username: '${j['mu'] ?? ''}',
        password: '${j['mp'] ?? ''}',
        tls: j['s'] != false,
        localHost: '${j['lh'] ?? '192.168.4.1'}',
        token: '${j['t'] ?? ''}',
      );
    } catch (_) {
      return null;
    }
  }
}
