import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../data/crops.dart';
import 'farm_connection.dart';

/// وضع تجريبي يحاكي جهاز ESP32 كاملاً — لتجربة التطبيق وعرضه بدون أجهزة
class DemoFarmConnection extends FarmConnection {
  Timer? _timer;
  final _r = Random();
  int _up = 3600 * 5;
  int _alertSeq = 0;
  final List<Map<String, dynamic>> _alerts = [];
  late Map<String, dynamic> _cfg;

  double t = 26.4, h = 62, ec = 1.72, ph = 6.3, wt = 22.5, lvl = 74, lux = 18000, liters = 140;
  List<double> soil = [41, 33, 55];
  final Map<String, bool> act = {for (final id in _ids) id: false};
  final Map<String, int> onSince = {};
  final Set<String> overrides = {};
  int activeZone = 0, left = 0, dur = 0, src = 0;
  List<bool> queued = [false, false, false];
  String fertState = 'idle';
  String fertLast = 'جرعة A+B عند EC 1.62';
  List<double> doseToday = [35, 35, 8];
  double batt = 78; // % بطارية محاكاة
  String fw = '1.3.0-demo';
  String otaLatest = '';
  String otaPhase = 'idle';
  int otaPct = 0;
  int smsSent = 3;

  static const _ids = ['pump', 'v1', 'v2', 'v3', 'fan', 'light', 'mist', 'mixer', 'fill', 'doseA', 'doseB', 'dosePH', 'buzzer'];

  DemoFarmConnection() {
    _cfg = jsonDecode(jsonEncode(_defaultConfig())) as Map<String, dynamic>;
    _applySeason();
    _addAlert(2, 'رطوبة التربة منخفضة في القطاع 2 (24%)', 600);
    _addAlert(1, 'الحرارة مرتفعة في البيت المحمي (33.0°م)', 3600);
    _addAlert(0, 'بدأ الري التلقائي لـالقطاع 1 لمدة 10 دقائق', 10800);
    _addAlert(1, 'انقطع اتصال حساس رطوبة التربة في القطاع 3', 86400);
  }

  void _addAlert(int sev, String msg, [int agoSec = 0]) {
    _alerts.insert(0, {
      'id': ++_alertSeq,
      'sev': sev,
      'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000 - agoSec,
      'up': _up - agoSec,
      'msg': msg,
    });
    if (_alerts.length > 30) _alerts.removeLast();
  }

  @override
  Future<void> connect() async {
    setStatus(ConnStatus.connecting);
    await Future.delayed(const Duration(milliseconds: 500));
    setStatus(ConnStatus.connected);
    emit('online', true);
    emit('config', _cfg);
    emit('alerts', List<Map<String, dynamic>>.from(_alerts));
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    _camMeta = {
      'cam': 'cam1', 'name': 'كاميرا البيت 1', 'fw': '1.0.0', 'ip': '192.168.1.60', 'zone': 1, 'crop': 'طماطم',
      'auto': true, 'flash': false, 'key': true, 'times': [9, 15], 'maxDx': 4, 'dxToday': 1,
      'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
    };
    emit('cam_meta', {'cam': 'cam1', 'data': _camMeta});
    emit('cam_status', {'cam': 'cam1', 'data': 'online'});
    emit('cam_img', {'cam': 'cam1', 'bytes': _leafImage(spots: 5)});
    emit('cam_dx', {'cam': 'cam1', 'data': _demoDx()});
  }

  Map<String, dynamic> _camMeta = {};

  /// صورة ورقة طماطم مرسومة برمجياً مع بقع بنية بحلقات (للعرض فقط)
  Uint8List _leafImage({int spots = 4}) {
    final im = img.Image(width: 480, height: 360);
    img.fill(im, color: img.ColorRgb8(46, 70, 50));
    final r = Random(spots * 7 + DateTime.now().minute);
    for (var i = 0; i < 9; i++) {
      img.fillCircle(im, x: 240 + (i - 4) * 28, y: 180 + ((i % 3) - 1) * 10, radius: 105 - (i - 4).abs() * 14, color: img.ColorRgb8(70, 150, 60));
    }
    img.drawLine(im, x1: 110, y1: 180, x2: 380, y2: 180, color: img.ColorRgb8(160, 200, 120), thickness: 3);
    for (var i = 0; i < spots; i++) {
      final x = 150 + r.nextInt(180), y = 120 + r.nextInt(120);
      final rad = 9 + r.nextInt(10);
      img.fillCircle(im, x: x, y: y, radius: rad + 5, color: img.ColorRgb8(190, 170, 60));
      img.fillCircle(im, x: x, y: y, radius: rad, color: img.ColorRgb8(90, 55, 30));
      img.drawCircle(im, x: x, y: y, radius: rad - 4, color: img.ColorRgb8(60, 35, 20));
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: 80));
  }

  Map<String, dynamic> _demoDx() => {
        'disease_key': 'early_blight', 'name_ar': 'اللفحة المبكرة', 'name_en': 'Early Blight', 'scientific_name': 'Alternaria solani',
        'pathogen_type': 'فطر', 'severity': 2, 'confidence': 0.84, 'affected_percent': 12,
        'symptoms': ['بقع بنية بحلقات متداخلة على الأوراق السفلية', 'هالة صفراء حول البقع'],
        'alternatives': [
          {'name_ar': 'التبقع السبتوري', 'confidence': 0.1}
        ],
        'environment_analysis': 'الرطوبة العالية ليلاً مع حرارة معتدلة تساعد على انتشار الفطر.',
        'farm_actions': ['fan_on'],
        'treatment': {
          'immediate_steps': ['أزل الأوراق المصابة وأتلفها', 'عقّم أدوات التقليم'],
          'chemical': {'active_ingredient': 'Chlorothalonil', 'trade_name': 'Daconil', 'dosage': '2.0 مل/لتر', 'phi_days': 7},
          'frequency': 'كل 7–10 أيام',
        },
        'prevention': ['ري صباحي عند قاعدة النبات'],
        'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7000, 'cam': 'cam1', 'zone': 1, 'crop': 'طماطم', 'model': 'openai/gpt-4o-mini',
      };

  @override
  Future<bool> sendCam(String camId, Map<String, dynamic> cmd) async {
    switch (cmd['cmd']) {
      case 'capture':
        await Future.delayed(const Duration(seconds: 1));
        _camMeta['ts'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        emit('cam_img', {'cam': camId, 'bytes': _leafImage(spots: 3 + _r.nextInt(4))});
        emit('cam_meta', {'cam': camId, 'data': _camMeta});
      case 'diagnose':
        await Future.delayed(const Duration(seconds: 3));
        emit('cam_dx', {'cam': camId, 'data': _demoDx()..['ts'] = DateTime.now().millisecondsSinceEpoch ~/ 1000});
        emit('cam_alert', {'cam': camId, 'data': 'كاميرا البيت 1: اللفحة المبكرة (84%) — افتح التطبيق للعلاج'});
      case 'config':
        for (final k in ['name', 'crop', 'zone', 'times', 'auto', 'flash', 'maxDx']) {
          if (cmd.containsKey(k)) _camMeta[k] = cmd[k];
        }
        if (cmd.containsKey('key')) _camMeta['key'] = '${cmd['key']}'.isNotEmpty;
        emit('cam_meta', {'cam': camId, 'data': _camMeta});
    }
    return true;
  }

  void _set(String id, bool on) {
    if (act[id] == on) return;
    act[id] = on;
    if (on) {
      onSince[id] = _up;
    } else {
      onSince.remove(id);
    }
  }

  void _tick() {
    _up += 2;
    final fanOn = act['fan']!;
    t += (_r.nextDouble() - 0.5) * 0.2 + (fanOn ? -0.05 : 0.02);
    t = t.clamp(18.0, 36.0);
    h = (h + (_r.nextDouble() - 0.5) * 0.6 + (act['mist']! ? 0.4 : 0.0)).clamp(35.0, 90.0);
    for (var i = 0; i < 3; i++) {
      final irrigating = activeZone == i + 1 && act['pump']!;
      soil[i] = (soil[i] + (irrigating ? 0.8 : -0.01)).clamp(10.0, 95.0);
    }
    ec += (_r.nextDouble() - 0.5) * 0.01 - 0.0005;
    ph += (_r.nextDouble() - 0.5) * 0.01;
    if (act['fill']!) lvl = min(100.0, lvl + 0.5);
    if (act['pump']!) {
      lvl = max(0.0, lvl - 0.08);
      liters += 0.13;
    }

    // أتمتة بسيطة
    final climate = _cfg['climate'] as Map<String, dynamic>;
    if (climate['fanAuto'] == true && !overrides.contains('fan')) {
      if (t >= (climate['fanOn'] as num)) _set('fan', true);
      if (t <= (climate['fanOn'] as num) - (climate['fanHyst'] as num)) _set('fan', false);
    }
    // الري الجاري
    if (activeZone > 0) {
      left -= 2;
      final zcfg = (_cfg['zones'] as List)[activeZone - 1] as Map<String, dynamic>;
      if (left <= 0 || (src == 1 && soil[activeZone - 1] >= (zcfg['maxM'] as num))) {
        _addAlert(0, 'انتهى ري القطاع $activeZone (${(dur / 60 * 13).round()} لتر)');
        _stopIrrigation();
      }
    }
    if (activeZone == 0) {
      final i = queued.indexOf(true);
      if (i >= 0) {
        queued[i] = false;
        _startZone(i + 1, dur > 0 ? dur : 600, src);
      }
    }
    // التسميد التلقائي
    final fert = _cfg['fert'] as Map<String, dynamic>;
    if (fert['mode'] == 1 && fertState == 'idle' && ec < (fert['ecTarget'] as num) - (fert['ecHyst'] as num)) {
      fertState = 'dosing';
      fertLast = 'جرعة A+B عند EC ${ec.toStringAsFixed(2)}';
      _set('doseA', true);
      _set('doseB', true);
      _set('mixer', true);
      doseToday[0] += 5;
      doseToday[1] += 5;
      Future.delayed(const Duration(seconds: 6), () {
        _set('doseA', false);
        _set('doseB', false);
        ec += 0.12;
        fertState = 'mixing';
        Future.delayed(const Duration(seconds: 8), () {
          _set('mixer', false);
          fertState = 'idle';
        });
      });
    }
    emit('state', _state());
  }

  void _startZone(int z, int seconds, int source) {
    activeZone = z;
    left = seconds;
    dur = seconds;
    src = source;
    for (var i = 1; i <= 3; i++) {
      _set('v$i', i == z);
    }
    _set('pump', true);
    _addAlert(0, 'بدأ الري ${['يدوي', 'تلقائي', 'مجدول'][source]} لـالقطاع $z لمدة ${seconds ~/ 60} دقائق');
    emit('alerts', List<Map<String, dynamic>>.from(_alerts));
  }

  void _stopIrrigation() {
    _set('pump', false);
    for (var i = 1; i <= 3; i++) {
      _set('v$i', false);
    }
    activeZone = 0;
    left = 0;
    emit('alerts', List<Map<String, dynamic>>.from(_alerts));
  }

  double _vpd() {
    final svp = 0.6108 * exp(17.27 * t / (t + 237.3));
    return svp * (1 - h / 100);
  }

  Map<String, dynamic> _state() {
    final zones = _cfg['zones'] as List;
    final low = lvl < 10;
    var health = 0;
    if (t >= 33 || h >= 90) health = 1;
    if (soil.any((s) => s < 25) || low) health = 2;
    return {
      'fw': fw,
      'name': (_cfg['net'] as Map)['farmName'],
      'id': 'farm-demo',
      'up': _up,
      'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'rssi': -58 - _r.nextInt(6),
      'ip': '192.168.1.50',
      'health': health,
      'alertSeq': _alertSeq,
      's': {
        't': double.parse(t.toStringAsFixed(1)),
        'h': h.roundToDouble(),
        'vpd': double.parse(_vpd().toStringAsFixed(2)),
        'lux': lux + _r.nextInt(500),
        'risk': (h >= 85 && t >= 15 && t <= 27) ? 7.0 : (h >= 75 ? 2.0 : 0.0),
        'soil': soil.map((e) => e.roundToDouble()).toList(),
        'ec': double.parse(ec.toStringAsFixed(2)),
        'ph': double.parse(ph.toStringAsFixed(2)),
        'wt': wt,
        'lvl': lvl.roundToDouble(),
        'lvlCm': 40,
        'low': low,
        'flow': act['pump']! ? 7.8 + _r.nextDouble() * 0.4 : 0.0,
        'lit': double.parse(liters.toStringAsFixed(1)),
      },
      'a': Map<String, bool>.from(act),
      'ov': overrides.toList(),
      'on': _ids.map((id) => act[id]! ? _up - (onSince[id] ?? _up) : 0).toList(),
      'irr': {
        'zone': activeZone,
        'phase': activeZone > 0 ? 'running' : 'idle',
        'left': left,
        'dur': dur,
        'src': src,
        'q': queued,
        'last': [
          {'l': 120.0, 'ts': 0},
          {'l': 95.0, 'ts': 0},
          {'l': 0.0, 'ts': 0}
        ],
        'modes': zones.map((z) => (z as Map)['mode']).toList(),
      },
      'fert': {
        'mode': (_cfg['fert'] as Map)['mode'],
        'state': fertState,
        'last': fertLast,
        'today': doseToday,
        'target': (_cfg['fert'] as Map)['ecTarget'],
        'phMin': (_cfg['fert'] as Map)['phMin'],
        'phMax': (_cfg['fert'] as Map)['phMax'],
        'stageZone': (_cfg['fert'] as Map)['stageZone'] ?? 0,
      },
      'pwr': _power(),
      'gsm': {'en': (_cfg['gsm'] as Map)['en'], 'up': true, 'reg': true, 'csq': 19, 'sent': smsSent, 'q': 0},
      'wx': _wx(),
      'ota': {
        'cur': fw, 'latest': otaLatest, 'avail': otaLatest.isNotEmpty && otaLatest != fw,
        'phase': otaPhase, 'pct': otaPct, if (otaLatest.isNotEmpty) 'notes': 'تحسينات في الري حسب الطقس ورسائل SMS',
      },
      'season': [for (var z = 0; z < 3; z++) _season(z)],
    };
  }

  Map<String, dynamic> _power() {
    final p = _cfg['power'] as Map;
    final hour = DateTime.now().hour;
    final sun = hour >= 7 && hour <= 16;
    final amps = sun ? 6.5 + _r.nextDouble() : -(2.0 + (act['pump'] == true ? 4 : 0) + _r.nextDouble());
    batt = (batt + (amps > 0 ? 0.05 : -0.03)).clamp(5.0, 100.0);
    final vE = (p['vEmpty'] as num).toDouble(), vF = (p['vFull'] as num).toDouble();
    final v = vE + (vF - vE) * batt / 100 + (amps > 0 ? 0.3 : -0.1);
    final pct = batt;
    final mode = pct < (p['critAt'] as num) ? 2 : (pct < (p['saveAt'] as num) ? 1 : 0);
    return {
      'en': p['en'], 'ok': p['en'], 'mode': p['en'] == true ? mode : 0,
      'v': double.parse(v.toStringAsFixed(2)), 'a': double.parse(amps.toStringAsFixed(2)),
      'w': (v * amps).roundToDouble(), 'pct': pct.roundToDouble(), 'whIn': 640.0, 'whOut': 410.0,
    };
  }

  Map<String, dynamic> _wx() {
    final w = _cfg['wx'] as Map;
    if (w['en'] != true) return {'en': false, 'ok': false};
    const rain = [6.2, 0.4], prob = [80.0, 20.0], tmax = [19.5, 24.0], et0 = [2.1, 3.4];
    var f = (w['etAdjust'] == true) ? (et0[0] / (w['et0Ref'] as num).toDouble()).clamp(0.6, 1.4) : 1.0;
    if (tmax[0] >= (w['heatT'] as num)) f *= 1 + (w['heatBoost'] as num) / 100;
    final outdoor = (w['outdoor'] as num).toInt();
    final skipToday = rain[0] >= (w['rainSkipMm'] as num) && prob[0] >= (w['rainProb'] as num);
    return {
      'en': true, 'ok': true, 'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000 - 1800,
      'rain': rain, 'prob': prob, 'tmax': tmax, 'et0': et0, 'factor': double.parse(f.toStringAsFixed(2)),
      'skip': [for (var z = 0; z < 3; z++) skipToday && (outdoor & (1 << z)) != 0],
    };
  }

  int _dayOf(int z) {
    final planted = ((_cfg['zones'] as List)[z] as Map)['planted'] as num? ?? 0;
    if (planted <= 0) return -1;
    return (DateTime.now().millisecondsSinceEpoch ~/ 1000 - planted.toInt()) ~/ 86400;
  }

  Map<String, dynamic> _season(int z) {
    final zc = (_cfg['zones'] as List)[z] as Map;
    final crop = cropByKey(zc['crop'] as String?);
    final day = _dayOf(z);
    final st = crop == null || day < 0 ? -1 : crop.stageFor(day);
    return {
      'crop': zc['crop'] ?? '', 'day': crop == null ? -1 : day, 'stage': st, 'auto': zc['stageAuto'] == true,
      if (st >= 0) 'name': crop!.stages[st].name,
      if (st >= 0) 'ec': crop!.stages[st].ec,
    };
  }

  void _applySeason() {
    final zones = _cfg['zones'] as List;
    final fert = _cfg['fert'] as Map;
    for (var z = 0; z < 3; z++) {
      final zc = zones[z] as Map;
      final crop = cropByKey(zc['crop'] as String?);
      final day = _dayOf(z);
      if (crop == null || day < 0) continue;
      final st = crop.stages[crop.stageFor(day)];
      if (zc['stageAuto'] == true) {
        zc['minM'] = st.minM;
        zc['maxM'] = st.maxM;
      }
      if (fert['stageZone'] == z + 1) {
        fert['ecTarget'] = st.ec;
        fert['phMin'] = st.phMin;
        fert['phMax'] = st.phMax;
      }
    }
  }

  List<Map<String, dynamic>> _daylog(int days) {
    final out = <Map<String, dynamic>>[];
    final now = DateTime.now();
    final rnd = Random(7);
    for (var i = days; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      final hot = 0.8 + 0.4 * sin(i / 4);
      final l = (180 + rnd.nextInt(90)) * hot;
      final key = d.year * 10000 + d.month * 100 + d.day;
      final frac = i == 0 ? (now.hour * 60 + now.minute) / 1440 : 1.0;
      out.add({
        'd': key,
        'l': (l * frac).roundToDouble(),
        'z': [(l * 0.4 * frac).roundToDouble(), (l * 0.35 * frac).roundToDouble(), (l * 0.25 * frac).roundToDouble()],
        'ml': [(l * 0.9 * frac).roundToDouble(), (l * 0.9 * frac).roundToDouble(), (25 + rnd.nextInt(20) * frac).roundToDouble()],
        'pump': (l / 22 * 60 * frac).round(),
        'fan': ((3 + 4 * hot) * 3600 * frac).round(),
        'light': ((rnd.nextBool() ? 2 : 0) * 3600 * frac).round(),
        'mist': (1200 * hot * frac).round(),
        'whIn': ((900 + rnd.nextInt(400)) * frac).roundToDouble(),
        'whOut': ((650 + rnd.nextInt(250)) * frac).roundToDouble(),
        'tMin': 14 + rnd.nextInt(4).toDouble(),
        'tMax': 27 + 6 * hot,
        'runs': 4 + rnd.nextInt(3),
      });
    }
    return out;
  }

  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> cmd, {Duration timeout = const Duration(seconds: 10)}) async {
    await Future.delayed(const Duration(milliseconds: 250));
    final c = cmd['cmd'];
    Map<String, dynamic> res = {'ok': true, 'msg': 'تم', 'cmd': c};
    switch (c) {
      case 'actuator':
        final id = cmd['id'] as String;
        final on = cmd['on'] == true;
        if (id == 'pump') {
          if (on) {
            _queue(((cmd['zone'] ?? 1) as num).toInt(), ((cmd['minutes'] ?? 10) as num).toInt(), 0);
          } else {
            queued = [false, false, false];
            _stopIrrigation();
          }
        } else if (id.startsWith('v')) {
          final z = int.parse(id.substring(1));
          if (on) {
            _queue(z, ((cmd['minutes'] ?? 10) as num).toInt(), 0);
          } else if (activeZone == z) {
            _stopIrrigation();
          }
        } else {
          _set(id, on);
          overrides.add(id);
        }
        break;
      case 'auto':
        overrides.remove(cmd['id']);
        break;
      case 'irrigate':
        _queue(((cmd['zone'] ?? 1) as num).toInt(), ((cmd['minutes'] ?? 10) as num).toInt(), 0);
        res['msg'] = 'أُضيف القطاع لدور الري';
        break;
      case 'stop':
        queued = [false, false, false];
        if (activeZone > 0) _stopIrrigation();
        break;
      case 'zone_mode':
        ((_cfg['zones'] as List)[((cmd['zone'] as num).toInt()) - 1] as Map)['mode'] = cmd['mode'];
        break;
      case 'fert_mode':
        (_cfg['fert'] as Map)['mode'] = cmd['mode'];
        break;
      case 'dose':
        final i = {'A': 0, 'B': 1, 'PH': 2}[cmd['pump']] ?? 0;
        doseToday[i] += (cmd['ml'] as num).toDouble();
        if (i < 2) {
          ec += 0.02 * (cmd['ml'] as num);
        } else {
          ph -= 0.05 * (cmd['ml'] as num);
        }
        res['msg'] = 'بدأت الجرعة';
        break;
      case 'get_config':
        res['data'] = _cfg;
        break;
      case 'set_config':
        _deepMerge(_cfg, (cmd['config'] as Map).cast<String, dynamic>());
        _applySeason();
        res['data'] = _cfg;
        res['msg'] = 'حُفظت الإعدادات';
        emit('config', _cfg);
        break;
      case 'history':
        res['data'] = _history(cmd['metric'] as String? ?? 't', cmd['range'] as String? ?? 'day');
        break;
      case 'whoami':
        res['data'] = {'role': 3, 'name': 'المالك', 'users': (_cfg['users'] as List).isNotEmpty, 'ownerTok': true};
        break;
      case 'user_add':
        final users = _cfg['users'] as List;
        users.removeWhere((u) => (u as Map)['name'] == cmd['name']);
        users.add({'name': cmd['name'], 'role': cmd['role']});
        res['msg'] = 'أُضيف ${cmd['name']}';
        emit('config', _cfg);
        break;
      case 'user_del':
        (_cfg['users'] as List).removeWhere((u) => (u as Map)['name'] == cmd['name']);
        res['msg'] = 'حُذف المستخدم وأُلغي رمزه';
        emit('config', _cfg);
        break;
      case 'wx_refresh':
        res['msg'] = 'جارٍ تحديث الطقس';
        break;
      case 'sms_test':
        smsSent++;
        res['msg'] = (_cfg['gsm'] as Map)['en'] == true ? 'أُضيفت رسالة التجربة للإرسال' : 'وحدة الرسائل غير مفعّلة';
        res['ok'] = (_cfg['gsm'] as Map)['en'] == true;
        break;
      case 'ota_check':
        otaLatest = '1.3.1';
        res['msg'] = 'جارٍ البحث عن تحديث';
        break;
      case 'ota_install':
        if (otaLatest.isEmpty) {
          res['ok'] = false;
          res['msg'] = 'ابحث عن تحديث أولاً';
          break;
        }
        otaPhase = 'downloading';
        otaPct = 0;
        Timer.periodic(const Duration(milliseconds: 400), (t) {
          otaPct += 7;
          if (otaPct >= 100) {
            otaPct = 100;
            t.cancel();
            fw = otaLatest;
            otaPhase = 'idle';
            _addAlert(0, 'اكتمل تحديث البرنامج إلى $fw');
            emit('alerts', List<Map<String, dynamic>>.from(_alerts));
          }
          emit('state', _state());
        });
        res['msg'] = 'سيبدأ التحديث — ستتوقف الأجهزة لدقيقة تقريباً';
        break;
      case 'daylog':
        res['data'] = _daylog(((cmd['days'] ?? 30) as num).toInt().clamp(1, 30));
        break;
      case 'alerts':
        res['data'] = List<Map<String, dynamic>>.from(_alerts);
        break;
      case 'calibrate':
        res['msg'] = 'تمت المعايرة';
        break;
      default:
        res['msg'] = 'تم (محاكاة)';
    }
    emit('state', _state());
    return res;
  }

  void _queue(int zone, int minutes, int source) {
    if (activeZone == zone) return;
    if (activeZone == 0) {
      _startZone(zone, minutes * 60, source);
    } else {
      queued[zone - 1] = true;
      dur = minutes * 60;
    }
  }

  Map<String, dynamic> _history(String metric, String range) {
    final n = range == 'week' ? 336 : 288;
    final period = range == 'week' ? 1800 : 300;
    final base = switch (metric) {
      't' => 25.0, 'h' => 60.0, 's1' => 45.0, 's2' => 38.0, 's3' => 52.0,
      'ec' => 1.8, 'ph' => 6.2, 'lvl' => 70.0, 'vpd' => 1.1, 'lux' => 15000.0, _ => 10.0
    };
    final amp = switch (metric) {
      't' => 6.0, 'h' => 15.0, 'ec' => 0.15, 'ph' => 0.2, 'vpd' => 0.5, 'lux' => 15000.0, _ => 10.0
    };
    final now = DateTime.now();
    final v = <double>[];
    for (var i = 0; i < n; i++) {
      final ts = now.subtract(Duration(seconds: (n - i) * period));
      final hour = ts.hour + ts.minute / 60;
      final day = sin((hour - 9) / 24 * 2 * pi);
      var x = base + amp * (metric == 'h' ? -day : day) + (_r.nextDouble() - 0.5) * amp * 0.15;
      if (metric == 'lux') x = max(0.0, x);
      v.add(double.parse(x.toStringAsFixed(2)));
    }
    return {'metric': metric, 'range': range, 'period': period, 'end': now.millisecondsSinceEpoch ~/ 1000, 'v': v};
  }

  void _deepMerge(Map<String, dynamic> dst, Map<String, dynamic> src) {
    src.forEach((k, v) {
      if (v is Map && dst[k] is Map) {
        _deepMerge((dst[k] as Map).cast<String, dynamic>(), v.cast<String, dynamic>());
      } else if (v is List && dst[k] is List) {
        final dl = dst[k] as List;
        for (var i = 0; i < v.length && i < dl.length; i++) {
          if (v[i] is Map && dl[i] is Map) {
            _deepMerge((dl[i] as Map).cast<String, dynamic>(), (v[i] as Map).cast<String, dynamic>());
          } else if (v[i] != null) {
            dl[i] = v[i];
          }
        }
      } else {
        dst[k] = v;
      }
    });
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _timer = null;
    setStatus(ConnStatus.disconnected);
  }

  static Map<String, dynamic> _defaultConfig() {
    final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    Map<String, dynamic> zone(String name, int mode, int minM, String crop, int ageDays) => {
          'name': name, 'mode': mode, 'minM': minM, 'maxM': 60, 'defDur': 10, 'maxDur': 30, 'minGap': 30,
          'fert': true, 'soilDry': 3200, 'soilWet': 1300,
          'crop': crop, 'planted': crop.isEmpty ? 0 : nowS - ageDays * 86400, 'stageAuto': crop.isNotEmpty,
          'sch': [
            {'en': true, 'h': 6, 'm': 0, 'dur': 10, 'days': 127},
            {'en': true, 'h': 17, 'm': 0, 'dur': 10, 'days': 127},
            {'en': false, 'h': 12, 'm': 0, 'dur': 5, 'days': 127},
            {'en': false, 'h': 20, 'm': 0, 'dur': 5, 'days': 127},
          ],
        };
    return {
      'zones': [
        zone('القطاع 1', 1, 40, 'tomato', 52),
        zone('القطاع 2', 2, 45, 'cucumber', 23),
        zone('القطاع 3', 0, 35, '', 0),
      ],
      'climate': {
        'fanAuto': true, 'fanOn': 32.0, 'fanHyst': 2.0, 'mistAuto': false, 'mistHumMin': 45.0, 'mistTempOn': 34.0,
        'mistOnSec': 20, 'mistOffSec': 180, 'lightAuto': false, 'lightOnH': 17, 'lightOnM': 0, 'lightOffH': 21,
        'lightOffM': 0, 'luxMin': 2000,
      },
      'fert': {
        'mode': 1, 'ecTarget': 1.8, 'ecHyst': 0.15, 'phMin': 5.8, 'phMax': 6.5, 'ratioA': 1.0, 'ratioB': 1.0,
        'doseMl': 5.0, 'phDoseMl': 2.0, 'injMlPerL': 2.0, 'pumpMlMin': [60.0, 60.0, 60.0], 'mixSec': 60,
        'settleSec': 120, 'maxMlHour': 200.0, 'ecK': 1.0, 'ph7V': 1.5, 'ph4V': 2.03, 'stageZone': 1,
      },
      'power': {'en': true, 'vEmpty': 11.8, 'vFull': 12.7, 'saveAt': 40, 'critAt': 20, 'shuntOhm': 0.1},
      'users': [
        {'name': 'أبو أحمد', 'role': 1},
        {'name': 'م. سارة', 'role': 2},
      ],
      'gsm': {
        'en': true, 'phones': ['+970599000000', '', ''], 'pinSet': true, 'minSev': 2, 'maxPerHour': 10, 'daily': true, 'dailyH': 19,
      },
      'wx': {
        'en': true, 'lat': 31.5, 'lon': 34.47, 'rainSkipMm': 4.0, 'rainProb': 60, 'etAdjust': true, 'et0Ref': 5.0,
        'heatT': 35.0, 'heatBoost': 20, 'outdoor': 4,
      },
      'tank': {
        'ultrasonic': true, 'emptyCm': 100, 'fullCm': 20, 'autoFill': true, 'fillStart': 25, 'fillStop': 90,
        'minForPump': 10, 'useFloat': true, 'flowPPL': 450.0, 'flowCheck': true,
      },
      'alerts': {'tempHigh': 33.0, 'tempLow': 8.0, 'humHigh': 90.0, 'soilCrit': 25, 'ecMaxDev': 0.6, 'buzzer': true},
      'net': {
        'farmName': 'مزرعة سبارك', 'deviceId': 'farm-demo', 'mqttHost': 'demo.hivemq.cloud', 'mqttPort': 8883,
        'mqttUser': 'spark', 'mqttTls': true, 'tz': 'EET-2EEST,M3.5.5/0,M10.5.5/1', 'ntfyTopic': '',
      },
    };
  }
}
