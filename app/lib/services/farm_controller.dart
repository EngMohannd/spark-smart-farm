import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../models/farm_profile.dart';
import '../models/farm_state.dart';
import 'demo_connection.dart';
import 'farm_connection.dart';
import 'local_connection.dart';
import 'mqtt_connection.dart';
import '../models/cam.dart';
import 'offline_cache.dart';
import 'share_code.dart';
import 'profile_store.dart';

/// العقل المركزي للتطبيق: يدير المزارع والاتصال والحالة والتنبيهات والسجل
class FarmController extends ChangeNotifier {
  final store = ProfileStore();
  List<FarmProfile> profiles = [];
  FarmProfile? current;
  FarmConnection? _conn;
  StreamSubscription? _evSub, _stSub;

  ConnStatus status = ConnStatus.disconnected;
  String get connError => _conn?.lastError ?? '';
  bool deviceOnline = false;
  FarmState? state;
  Map<String, dynamic> config = {};
  List<FarmAlert> alerts = [];
  bool notifyEnabled = true;
  bool ready = false;
  bool onboarded = false;

  /// تنبيهات جديدة وصلت أثناء فتح التطبيق (لعرض إشعار داخل التطبيق)
  final _newAlerts = StreamController<FarmAlert>.broadcast();
  Stream<FarmAlert> get newAlerts => _newAlerts.stream;
  int _maxAlertId = -1;

  /// دور هذا الجوال على المزرعة الحالية (0 مشاهد .. 3 مالك) كما يحدده الجهاز
  int role = roleOwner;
  String roleUser = '';
  bool _roleChecked = false;
  bool can(int minRole) => role >= minRole;

  /// كاميرات ESP32-CAM المكتشفة لهذه المزرعة
  final Map<String, CamData> cams = {};

  /// تنبيهات الكاميرات (إصابة مكتشفة) لعرضها كإشعار داخل التطبيق
  final _camAlerts = StreamController<String>.broadcast();
  Stream<String> get camAlerts => _camAlerts.stream;

  Future<bool> sendCam(String camId, Map<String, dynamic> cmd) async {
    if (role < roleWorker) return false;
    return await _conn?.sendCam(camId, cmd) ?? false;
  }

  /// true عندما تكون البيانات المعروضة من الذاكرة المحلية (لا يوجد اتصال حي بعد)
  bool fromCache = false;
  DateTime? _lastStateSave;

  /// عينات حية لآخر ساعة (للرسم البياني "ساعة")
  final List<FarmState> live = [];

  Future<void> init() async {
    profiles = await store.load();
    onboarded = await store.onboarded();
    notifyEnabled = await store.notify();
    final cid = await store.currentId();
    if (profiles.isNotEmpty) {
      final p = profiles.firstWhere((e) => e.id == cid, orElse: () => profiles.first);
      await selectFarm(p);
    }
    ready = true;
    notifyListeners();
  }

  bool get connected => status == ConnStatus.connected;
  bool get online => connected && deviceOnline;

  Future<void> completeOnboarding() async {
    onboarded = true;
    await store.setOnboarded();
    notifyListeners();
  }

  Future<void> addFarm(FarmProfile p) async {
    profiles.removeWhere((e) => e.id == p.id);
    profiles.add(p);
    await store.save(profiles);
    await selectFarm(p);
  }

  Future<void> updateFarm(FarmProfile p) async {
    await store.save(profiles);
    if (current?.id == p.id) await selectFarm(p);
  }

  Future<void> removeFarm(FarmProfile p) async {
    profiles.removeWhere((e) => e.id == p.id);
    await store.save(profiles);
    await OfflineCache.clear(p.id);
    if (current?.id == p.id) {
      await _closeConn();
      current = null;
      state = null;
      config = {};
      alerts = [];
      if (profiles.isNotEmpty) await selectFarm(profiles.first);
    }
    notifyListeners();
  }

  Future<void> _closeConn() async {
    await _evSub?.cancel();
    await _stSub?.cancel();
    final c = _conn;
    _conn = null;
    if (c != null) await c.dispose();
  }

  Future<void> selectFarm(FarmProfile p) async {
    await _closeConn();
    current = p;
    state = null;
    config = {};
    alerts = [];
    live.clear();
    _maxAlertId = -1;
    deviceOnline = false;
    fromCache = false;
    _lastStateSave = null;
    role = roleOwner;
    roleUser = '';
    _roleChecked = false;
    cams.clear();
    await store.setCurrentId(p.id);
    await _loadCache(p.id);
    final FarmConnection c = switch (p.mode) {
      ConnMode.cloud => MqttFarmConnection(p),
      ConnMode.local => LocalFarmConnection(p),
      ConnMode.demo => DemoFarmConnection(),
    };
    _conn = c;
    _stSub = c.statusStream.listen((s) {
      status = s;
      if (s != ConnStatus.connected) deviceOnline = p.mode == ConnMode.cloud ? deviceOnline : false;
      notifyListeners();
    });
    _evSub = c.events.listen(_onEvent);
    notifyListeners();
    unawaited(c.connect());
  }

  Future<void> _checkRole() async {
    final r = await send({'cmd': 'whoami'});
    if (r['ok'] == true && r['data'] is Map) {
      final d = r['data'] as Map;
      role = (d['role'] as num?)?.toInt() ?? roleOwner;
      roleUser = '${d['name'] ?? ''}';
    } else if (r['msg'] == 'أمر غير معروف') {
      role = roleOwner; // برنامج أقدم من 1.4 لا يعرف الصلاحيات
    } else {
      _roleChecked = false; // نحاول مع الحالة التالية
    }
    notifyListeners();
  }

  Future<void> _loadCache(String id) async {
    final st = await OfflineCache.get(id, 'state');
    if (st != null && st.$1 is Map) {
      state = FarmState((st.$1 as Map).cast<String, dynamic>(), at: st.$2);
      fromCache = true;
    }
    final cf = await OfflineCache.get(id, 'config');
    if (cf != null && cf.$1 is Map) config = (cf.$1 as Map).cast<String, dynamic>();
    final al = await OfflineCache.get(id, 'alerts');
    if (al != null && al.$1 is List) {
      alerts = (al.$1 as List).whereType<Map>().map((m) => FarmAlert.fromJson(m.cast<String, dynamic>())).toList();
      if (alerts.isNotEmpty) _maxAlertId = alerts.map((a) => a.id).reduce((a, b) => a > b ? a : b);
    }
  }

  Future<void> reconnect() async {
    if (current != null) await selectFarm(current!);
  }

  void _onEvent(FarmEvent e) {
    if (e.type.startsWith('cam_') && e.data is Map) {
      final d = e.data as Map;
      final id = '${d['cam']}';
      final cam = cams.putIfAbsent(id, () => CamData(id));
      switch (e.type) {
        case 'cam_meta':
          if (d['data'] is Map) cam.meta = (d['data'] as Map).cast<String, dynamic>();
        case 'cam_img':
          cam.image = d['bytes'] as Uint8List?;
          cam.imageAt = DateTime.now();
        case 'cam_dx':
          if (d['data'] is Map) cam.dx = (d['data'] as Map).cast<String, dynamic>();
        case 'cam_status':
          cam.online = d['data'] == 'online';
        case 'cam_alert':
          cam.lastAlert = '${d['data']}';
          if (notifyEnabled) _camAlerts.add(cam.lastAlert!);
      }
      notifyListeners();
      return;
    }
    switch (e.type) {
      case 'online':
        deviceOnline = e.data == true;
        break;
      case 'state':
        if (e.data is Map<String, dynamic>) {
          final st = FarmState(e.data as Map<String, dynamic>);
          state = st;
          deviceOnline = true;
          fromCache = false;
          if (!_roleChecked) {
            _roleChecked = true;
            unawaited(_checkRole());
          }
          final id = current?.id;
          if (id != null && (_lastStateSave == null || DateTime.now().difference(_lastStateSave!).inSeconds >= 30)) {
            _lastStateSave = DateTime.now();
            unawaited(OfflineCache.put(id, 'state', st.raw));
          }
          if (live.isEmpty || st.receivedAt.difference(live.last.receivedAt).inSeconds >= 10) {
            live.add(st);
            final cutoff = DateTime.now().subtract(const Duration(hours: 1));
            live.removeWhere((x) => x.receivedAt.isBefore(cutoff));
          }
        }
        break;
      case 'config':
        if (e.data is Map) {
          config = (e.data as Map).cast<String, dynamic>();
          if (current != null) unawaited(OfflineCache.put(current!.id, 'config', config));
        }
        break;
      case 'alerts':
        if (e.data is List) {
          final list = (e.data as List).whereType<Map>().map((m) => FarmAlert.fromJson(m.cast<String, dynamic>())).toList();
          list.sort((a, b) => b.id.compareTo(a.id));
          _announce(list);
          alerts = list;
          if (current != null) unawaited(OfflineCache.put(current!.id, 'alerts', e.data as List));
        }
        break;
      case 'alert':
        if (e.data is Map) {
          final a = FarmAlert.fromJson((e.data as Map).cast<String, dynamic>());
          if (!alerts.any((x) => x.id == a.id)) {
            alerts = [a, ...alerts];
            _announce([a]);
          }
        }
        break;
    }
    notifyListeners();
  }

  void _announce(List<FarmAlert> list) {
    if (list.isEmpty) return;
    final top = list.map((a) => a.id).reduce((a, b) => a > b ? a : b);
    if (_maxAlertId >= 0 && notifyEnabled) {
      for (final a in list.where((a) => a.id > _maxAlertId && a.severity >= 1)) {
        _newAlerts.add(a);
      }
    }
    if (top > _maxAlertId) _maxAlertId = top;
  }

  // ------------------------------ الأوامر ------------------------------
  Future<Map<String, dynamic>> send(Map<String, dynamic> cmd) async {
    final c = _conn;
    if (c == null) return {'ok': false, 'msg': 'لا توجد مزرعة متصلة'};
    final need = commandMinRole(cmd);
    if (role < need) {
      return {'ok': false, 'denied': true, 'msg': 'لا تملك صلاحية هذا الإجراء (دورك: ${roleNames[role.clamp(0, 3)]})'};
    }
    final r = await c.send(cmd);
    if ((cmd['cmd'] == 'user_add' || cmd['cmd'] == 'user_del') && r['ok'] == true) {
      final g = await c.send({'cmd': 'get_config'});
      if (g['ok'] == true && g['data'] is Map) {
        config = (g['data'] as Map).cast<String, dynamic>();
        notifyListeners();
      }
    }
    if (r['cmd'] == 'set_config' && r['ok'] == true && r['data'] is Map) {
      config = (r['data'] as Map).cast<String, dynamic>();
      notifyListeners();
    }
    return r;
  }

  Future<Map<String, dynamic>> setActuator(String id, bool on, {int? zone, int? minutes, int hold = 30}) =>
      send({'cmd': 'actuator', 'id': id, 'on': on, 'hold': hold, if (zone != null) 'zone': zone, if (minutes != null) 'minutes': minutes});

  Future<Map<String, dynamic>> releaseOverride(String id) => send({'cmd': 'auto', 'id': id});

  Future<Map<String, dynamic>> irrigate(int zone, int minutes) => send({'cmd': 'irrigate', 'zone': zone, 'minutes': minutes});

  Future<Map<String, dynamic>> stop([int? zone]) => send({'cmd': 'stop', if (zone != null) 'zone': zone});

  Future<Map<String, dynamic>> setZoneMode(int zone, int mode) async {
    final r = await send({'cmd': 'zone_mode', 'zone': zone, 'mode': mode});
    if (r['ok'] == true) _patchLocal(['zones', zone - 1, 'mode'], mode);
    return r;
  }

  Future<Map<String, dynamic>> setFertMode(int mode) async {
    final r = await send({'cmd': 'fert_mode', 'mode': mode});
    if (r['ok'] == true) _patchLocal(['fert', 'mode'], mode);
    return r;
  }

  Future<Map<String, dynamic>> dose(String pump, double ml) => send({'cmd': 'dose', 'pump': pump, 'ml': ml});

  Future<Map<String, dynamic>> saveConfig(Map<String, dynamic> partial) => send({'cmd': 'set_config', 'config': partial});

  Future<Map<String, dynamic>> calibrate(Map<String, dynamic> args) => send({'cmd': 'calibrate', ...args});

  Future<Map<String, dynamic>> reboot() => send({'cmd': 'reboot'});

  Future<List<double?>> history(String metric, String range) async {
    final r = await send({'cmd': 'history', 'metric': metric, 'range': range});
    if (r['ok'] != true || r['data'] is! Map) return [];
    final v = (r['data'] as Map)['v'];
    if (v is! List) return [];
    return v.map(numOrNull).toList();
  }

  /// السجل اليومي (الأقدم أولاً، اليوم الحالي آخراً)
  Future<List<DayRec>> daylog([int days = 31]) async {
    final r = await send({'cmd': 'daylog', 'days': days});
    List? data;
    final id = current?.id;
    if (r['ok'] == true && r['data'] is List) {
      data = r['data'] as List;
      if (id != null) unawaited(OfflineCache.put(id, 'daylog', data));
    } else if (id != null) {
      data = (await OfflineCache.get(id, 'daylog'))?.$1 as List?; // دون اتصال: آخر سجل محفوظ
    }
    if (data == null) return [];
    return data.whereType<Map>().map((e) => DayRec.fromJson(e.cast<String, dynamic>())).toList();
  }

  void _patchLocal(List<Object> path, dynamic value) {
    dynamic node = config;
    for (var i = 0; i < path.length - 1; i++) {
      final k = path[i];
      if (node is Map && k is String) {
        node = node[k];
      } else if (node is List && k is int && k < node.length) {
        node = node[k];
      } else {
        return;
      }
    }
    final last = path.last;
    if (node is Map && last is String) node[last] = value;
    if (node is List && last is int && last < node.length) node[last] = value;
    notifyListeners();
  }

  // ------------------------- قراءة الإعدادات -------------------------
  Map<String, dynamic> section(String k) => (config[k] is Map) ? (config[k] as Map).cast<String, dynamic>() : {};

  Map<String, dynamic> zoneCfg(int i) {
    final z = config['zones'];
    if (z is List && i < z.length && z[i] is Map) return (z[i] as Map).cast<String, dynamic>();
    return {};
  }

  String zoneName(int i) => (zoneCfg(i)['name'] as String?) ?? 'القطاع ${i + 1}';

  Future<void> setNotify(bool v) async {
    notifyEnabled = v;
    await store.setNotify(v);
    notifyListeners();
  }

  @override
  void dispose() {
    _closeConn();
    _newAlerts.close();
    super.dispose();
  }
}

/// يتيح الوصول للمتحكم من أي شاشة: FarmScope.of(context)
class FarmScope extends InheritedNotifier<FarmController> {
  const FarmScope({super.key, required FarmController controller, required super.child})
      : super(notifier: controller);

  static FarmController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FarmScope>()!.notifier!;

  static FarmController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FarmScope>()!.notifier!;
}
