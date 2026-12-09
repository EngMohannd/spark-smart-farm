/// نماذج البيانات القادمة من ESP32 (نفس مفاتيح JSON في commands.h)
library;

double? numOrNull(dynamic v) => v is num ? v.toDouble() : null;

/// ترتيب المشغّلات كما في البرنامج (مهم لقراءة مصفوفة "on")
const actuatorOrder = [
  'pump', 'v1', 'v2', 'v3', 'fan', 'light', 'mist', 'mixer', 'fill', 'doseA', 'doseB', 'dosePH', 'buzzer'
];

const actuatorNames = {
  'pump': 'مضخة الري',
  'v1': 'محبس القطاع 1',
  'v2': 'محبس القطاع 2',
  'v3': 'محبس القطاع 3',
  'fan': 'مروحة التهوية',
  'light': 'الإنارة التكميلية',
  'mist': 'الضباب والتبريد',
  'mixer': 'خلاط السماد',
  'fill': 'تعبئة الخزان',
  'doseA': 'مضخة سماد A',
  'doseB': 'مضخة سماد B',
  'dosePH': 'مضخة خافض pH',
  'buzzer': 'صفارة الإنذار',
};

const zoneModeNames = ['يدوي', 'تلقائي', 'مجدول'];
const fertModeNames = ['متوقف', 'تلقائي بالخزان', 'يدوي', 'حقن مباشر'];
const fertStateNames = {'idle': 'جاهز', 'dosing': 'يحقن الجرعة', 'mixing': 'يخلط المحلول', 'settling': 'ينتظر الاستقرار'};

class FarmState {
  final Map<String, dynamic> raw;
  final DateTime receivedAt;
  FarmState(this.raw, {DateTime? at}) : receivedAt = at ?? DateTime.now();

  Map<String, dynamic> _m(String k) => (raw[k] is Map) ? (raw[k] as Map).cast<String, dynamic>() : <String, dynamic>{};
  List<dynamic> _l(Map<String, dynamic> m, String k) => (m[k] is List) ? m[k] as List : const [];

  Map<String, dynamic> get s => _m('s');
  String get name => (raw['name'] ?? '') as String;
  String get deviceId => (raw['id'] ?? '') as String;
  String get firmware => (raw['fw'] ?? '') as String;
  String get ip => (raw['ip'] ?? '') as String;
  int get rssi => (raw['rssi'] as num?)?.toInt() ?? 0;
  int get uptime => (raw['up'] as num?)?.toInt() ?? 0;
  int get unixTime => (raw['ts'] as num?)?.toInt() ?? 0;
  int get health => (raw['health'] as num?)?.toInt() ?? 0;
  int get alertSeq => (raw['alertSeq'] as num?)?.toInt() ?? 0;

  double? get temp => numOrNull(s['t']);
  double? get hum => numOrNull(s['h']);
  double? get vpd => numOrNull(s['vpd']);
  double? get lux => numOrNull(s['lux']);
  List<double?> get soil => _l(s, 'soil').map(numOrNull).toList();
  double? soilOf(int zone) => zone < soil.length ? soil[zone] : null;
  double? get ec => numOrNull(s['ec']);
  double? get ph => numOrNull(s['ph']);
  double? get waterTemp => numOrNull(s['wt']);
  double? get level => numOrNull(s['lvl']);
  bool get lowWater => s['low'] == true;
  double? get flow => numOrNull(s['flow']);
  double? get litersToday => numOrNull(s['lit']);

  double? get soilAvg {
    final v = soil.whereType<double>().toList();
    if (v.isEmpty) return null;
    return v.reduce((a, b) => a + b) / v.length;
  }

  bool isOn(String id) => _m('a')[id] == true;
  bool isOverridden(String id) => (raw['ov'] is List) && (raw['ov'] as List).contains(id);
  int onSeconds(String id) {
    final l = raw['on'];
    final i = actuatorOrder.indexOf(id);
    if (l is! List || i < 0 || i >= l.length) return 0;
    return (l[i] as num).toInt();
  }

  // الري
  Map<String, dynamic> get irr => _m('irr');
  int get activeZone => (irr['zone'] as num?)?.toInt() ?? 0; // 1..3 أو 0
  String get irrPhase => (irr['phase'] ?? 'idle') as String;
  int get secondsLeft => (irr['left'] as num?)?.toInt() ?? 0;
  int get runDuration => (irr['dur'] as num?)?.toInt() ?? 0;
  int get runSource => (irr['src'] as num?)?.toInt() ?? 0;
  bool queued(int zone) {
    final q = _l(irr, 'q');
    return zone < q.length && q[zone] == true;
  }

  int zoneMode(int zone) {
    final m = _l(irr, 'modes');
    return zone < m.length ? (m[zone] as num).toInt() : 0;
  }

  double? lastLiters(int zone) {
    final l = _l(irr, 'last');
    if (zone >= l.length || l[zone] is! Map) return null;
    return numOrNull((l[zone] as Map)['l']);
  }

  // التسميد
  Map<String, dynamic> get fert => _m('fert');
  int get fertMode => (fert['mode'] as num?)?.toInt() ?? 0;
  String get fertState => (fert['state'] ?? 'idle') as String;
  String get fertLast => (fert['last'] ?? '—') as String;
  List<double> get doseToday => _l(fert, 'today').map((e) => numOrNull(e) ?? 0.0).toList();
  double? get ecTarget => numOrNull(fert['target']);
  double? get phMin => numOrNull(fert['phMin']);
  double? get phMax => numOrNull(fert['phMax']);

  String get healthLabel => switch (health) { 0 => 'كل شيء بخير', 1 => 'يوجد تنبيه', _ => 'حالة حرجة' };

  int get stageZone => (fert['stageZone'] as num?)?.toInt() ?? 0;

  // الطاقة (INA219)
  Map<String, dynamic> get pwr => _m('pwr');
  bool get powerEnabled => pwr['en'] == true;
  bool get powerOk => pwr['ok'] == true;
  int get powerMode => (pwr['mode'] as num?)?.toInt() ?? 0;
  double? get battV => numOrNull(pwr['v']);
  double? get battA => numOrNull(pwr['a']);
  double? get battW => numOrNull(pwr['w']);
  double? get battPct => numOrNull(pwr['pct']);
  double? get whIn => numOrNull(pwr['whIn']);
  double? get whOut => numOrNull(pwr['whOut']);
  String get powerModeLabel => const ['طبيعي', 'توفير الطاقة', 'حرج'][powerMode.clamp(0, 2)];

  // رسائل SMS
  Map<String, dynamic> get gsm => _m('gsm');
  bool get gsmEnabled => gsm['en'] == true;
  bool get gsmUp => gsm['up'] == true;
  bool get gsmRegistered => gsm['reg'] == true;
  int get gsmCsq => (gsm['csq'] as num?)?.toInt() ?? -1;
  int get smsSentToday => (gsm['sent'] as num?)?.toInt() ?? 0;

  // الطقس
  WeatherInfo get weather => WeatherInfo(_m('wx'));

  // تحديث البرنامج
  Map<String, dynamic> get ota => _m('ota');
  String get otaLatest => (ota['latest'] ?? '') as String;
  bool get otaAvailable => ota['avail'] == true;
  String get otaPhase => (ota['phase'] ?? 'idle') as String;
  int get otaPct => (ota['pct'] as num?)?.toInt() ?? 0;
  String get otaNotes => (ota['notes'] ?? '') as String;
  String get otaError => (ota['err'] ?? '') as String;

  // الموسم لكل قطاع
  List<SeasonInfo> get season {
    final l = raw['season'];
    if (l is! List) return const [];
    return l.whereType<Map>().map((e) => SeasonInfo.fromJson(e.cast<String, dynamic>())).toList();
  }

  SeasonInfo? seasonOf(int zone) {
    final l = season;
    return zone < l.length ? l[zone] : null;
  }
}

class WeatherInfo {
  final Map<String, dynamic> m;
  WeatherInfo(this.m);
  bool get enabled => m['en'] == true;
  bool get ok => m['ok'] == true;
  String get error => (m['err'] ?? '') as String;
  int get ts => (m['ts'] as num?)?.toInt() ?? 0;
  List<double> _l(String k) => (m[k] is List) ? (m[k] as List).map((e) => numOrNull(e) ?? 0.0).toList() : const [0.0, 0.0];
  List<double> get rain => _l('rain');
  List<double> get prob => _l('prob');
  List<double> get tmax => _l('tmax');
  List<double> get et0 => _l('et0');
  double get factor => numOrNull(m['factor']) ?? 1.0;
  List<bool> get skip => (m['skip'] is List) ? (m['skip'] as List).map((e) => e == true).toList() : const [false, false, false];
  bool skipZone(int z) => z < skip.length && skip[z];
}

class SeasonInfo {
  final String crop;
  final int day; // -1 غير محدد
  final int stage; // -1 غير محدد
  final bool auto;
  final String stageName;
  final double? ec;
  const SeasonInfo({this.crop = '', this.day = -1, this.stage = -1, this.auto = false, this.stageName = '', this.ec});

  factory SeasonInfo.fromJson(Map<String, dynamic> j) => SeasonInfo(
        crop: (j['crop'] ?? '') as String,
        day: (j['day'] as num?)?.toInt() ?? -1,
        stage: (j['stage'] as num?)?.toInt() ?? -1,
        auto: j['auto'] == true,
        stageName: (j['name'] ?? '') as String,
        ec: numOrNull(j['ec']),
      );

  bool get active => crop.isNotEmpty && day >= 0;
}

/// سجل يوم واحد من الجهاز (أمر daylog)
class DayRec {
  final DateTime date;
  final double liters;
  final List<double> zoneLiters;
  final List<double> ml; // A, B, pH
  final int pumpS, fanS, lightS, mistS, runs;
  final double whIn, whOut;
  final double? tMin, tMax;

  DayRec({
    required this.date,
    required this.liters,
    required this.zoneLiters,
    required this.ml,
    required this.pumpS,
    required this.fanS,
    required this.lightS,
    required this.mistS,
    required this.runs,
    required this.whIn,
    required this.whOut,
    this.tMin,
    this.tMax,
  });

  static List<double> _dl(dynamic v, int n) {
    final l = v is List ? v.map((e) => numOrNull(e) ?? 0.0).toList() : <double>[];
    while (l.length < n) {
      l.add(0);
    }
    return l;
  }

  factory DayRec.fromJson(Map<String, dynamic> j) {
    final d = (j['d'] as num?)?.toInt() ?? 0;
    return DayRec(
      date: DateTime(d ~/ 10000, (d ~/ 100) % 100, d % 100),
      liters: numOrNull(j['l']) ?? 0,
      zoneLiters: _dl(j['z'], 3),
      ml: _dl(j['ml'], 3),
      pumpS: (j['pump'] as num?)?.toInt() ?? 0,
      fanS: (j['fan'] as num?)?.toInt() ?? 0,
      lightS: (j['light'] as num?)?.toInt() ?? 0,
      mistS: (j['mist'] as num?)?.toInt() ?? 0,
      runs: (j['runs'] as num?)?.toInt() ?? 0,
      whIn: numOrNull(j['whIn']) ?? 0,
      whOut: numOrNull(j['whOut']) ?? 0,
      tMin: numOrNull(j['tMin']),
      tMax: numOrNull(j['tMax']),
    );
  }
}

class FarmAlert {
  final int id;
  final int severity; // 0 معلومة، 1 تنبيه، 2 حرج
  final int ts; // يونكس أو 0
  final int up; // زمن تشغيل الجهاز عند الحدث
  final String msg;

  FarmAlert({required this.id, required this.severity, required this.ts, required this.up, required this.msg});

  factory FarmAlert.fromJson(Map<String, dynamic> j) => FarmAlert(
        id: (j['id'] as num?)?.toInt() ?? 0,
        severity: (j['sev'] as num?)?.toInt() ?? 0,
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        up: (j['up'] as num?)?.toInt() ?? 0,
        msg: (j['msg'] ?? '') as String,
      );

  String get severityLabel => switch (severity) { 2 => 'حرج', 1 => 'تنبيه', _ => 'معلومة' };

  /// الوقت المنقضي بالثواني (يستخدم زمن التشغيل إذا لم يُضبط الوقت في الجهاز)
  int ageSeconds(FarmState? st) {
    if (ts > 0) return DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts;
    if (st != null) return st.uptime - up + DateTime.now().difference(st.receivedAt).inSeconds;
    return 0;
  }
}

String agoLabel(int sec) {
  if (sec < 60) return 'الآن';
  if (sec < 3600) return 'قبل ${sec ~/ 60} د';
  if (sec < 86400) {
    final h = sec ~/ 3600;
    return h == 1 ? 'قبل ساعة' : (h == 2 ? 'قبل ساعتين' : 'قبل $h ساعات');
  }
  final d = sec ~/ 86400;
  return d == 1 ? 'أمس' : 'قبل $d أيام';
}

String fmt(double? v, [int dec = 1]) => v == null ? '--' : v.toStringAsFixed(dec);
