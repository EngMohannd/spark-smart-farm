import '../models/farm_state.dart';

/// توقع واحد: مستوى 0 معلومة، 1 تنبيه، 2 حرج
class Prediction {
  final int level;
  final String kind; // tank, soil, fungal, ec, ph, power, heat, temp
  final String title;
  final String detail;
  final double? hours;
  const Prediction(this.level, this.kind, this.title, this.detail, {this.hours});

  @override
  String toString() => '$title — $detail';
}

/// ميل خطي (وحدة لكل ساعة) لآخر نافذة من سلسلة متساوية الفترات. null إذا كانت النقاط غير كافية
double? slopePerHour(List<double?> v, int periodSec, {double windowHours = 2}) {
  if (v.length < 3 || periodSec <= 0) return null;
  final n = (windowHours * 3600 / periodSec).ceil().clamp(3, v.length);
  final xs = <double>[], ys = <double>[];
  for (var i = v.length - n; i < v.length; i++) {
    final y = v[i];
    if (y == null) continue;
    xs.add((i - (v.length - 1)) * periodSec / 3600.0);
    ys.add(y);
  }
  if (xs.length < 3) return null;
  final mx = xs.reduce((a, b) => a + b) / xs.length, my = ys.reduce((a, b) => a + b) / ys.length;
  var num = 0.0, den = 0.0;
  for (var i = 0; i < xs.length; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) * (xs[i] - mx);
  }
  return den == 0 ? null : num / den;
}

String hoursLabel(double h) {
  if (h < 1) return 'أقل من ساعة';
  if (h < 48) return '${h.round()} ساعة';
  return '${(h / 24).round()} أيام';
}

/// يحسب التوقعات من الحالة الحالية والسجل (يوم بفترة 5 دقائق) والإعدادات
class PredictionService {
  static List<Prediction> compute({
    required FarmState st,
    required Map<String, dynamic> config,
    required Map<String, List<double?>> hist, // مفاتيح: lvl, s1, s2, s3, ec, ph, t, h
    int periodSec = 300,
    List<DayRec> days = const [],
    String Function(int)? zoneName,
  }) {
    final out = <Prediction>[];
    String zn(int z) => zoneName?.call(z) ?? 'القطاع ${z + 1}';
    Map<String, dynamic> sec(String k) => config[k] is Map ? (config[k] as Map).cast<String, dynamic>() : <String, dynamic>{};
    final zones = config['zones'] is List ? config['zones'] as List : const [];
    double n(Map m, String k, double d) => (m[k] as num?)?.toDouble() ?? d;

    // 1) الخزان: متى ينخفض تحت حد تشغيل المضخة
    final lvl = st.level;
    final minPump = n(sec('tank'), 'minForPump', 10);
    final sl = slopePerHour(hist['lvl'] ?? const [], periodSec, windowHours: 3);
    if (lvl != null && sl != null && sl < -0.3 && lvl > minPump) {
      final h = (lvl - minPump) / -sl;
      if (h < 24) {
        out.add(Prediction(h < 6 ? 2 : 1, 'tank', 'الخزان سينخفض تحت حد المضخة',
            'بعد ${hoursLabel(h)} تقريباً بمعدل الاستهلاك الحالي (${(-sl).toStringAsFixed(1)}%/ساعة). تأكد من مصدر التعبئة.',
            hours: h));
      }
    }

    // 2) جفاف القطاعات
    for (var z = 0; z < 3; z++) {
      final s = st.soilOf(z);
      final zc = z < zones.length && zones[z] is Map ? (zones[z] as Map) : const {};
      final minM = n(zc, 'minM', 35);
      final mode = (zc['mode'] as num?)?.toInt() ?? 0;
      final ss = slopePerHour(hist['s${z + 1}'] ?? const [], periodSec);
      if (s == null || ss == null || ss > -0.2 || s <= minM) continue;
      final h = (s - minM) / -ss;
      if (h > 24) continue;
      if (mode == 0) {
        out.add(Prediction(h < 4 ? 2 : 1, 'soil', '${zn(z)} يجف وهو على الوضع اليدوي',
            'سيصل لحد الجفاف ($minM%) بعد ${hoursLabel(h)}. شغّل الري أو اجعله تلقائياً.',
            hours: h));
      } else {
        out.add(Prediction(0, 'soil', 'الري القادم لـ${zn(z)}', 'متوقع بعد ${hoursLabel(h)} (الرطوبة ${s.round()}% وتنخفض ${(-ss).toStringAsFixed(1)}%/ساعة).',
            hours: h));
      }
    }

    // 3) خطر الفطريات خلال 48 ساعة
    final w = st.weather;
    final risk = numOrNull(st.s['risk']) ?? 0;
    final hum = st.hum, t = st.temp;
    final hs = slopePerHour(hist['h'] ?? const [], periodSec, windowHours: 3);
    var score = 0.0;
    if (risk >= 6) {
      score += 3;
    } else if (risk >= 2) {
      score += 1.5;
    }
    if (hum != null && hum >= 80) score += 1.5;
    if (hs != null && hs > 2) score += 1;
    if (t != null && t >= 15 && t <= 27) score += 0.5;
    if (w.ok && w.prob.length > 1 && w.prob[1] >= 60) score += 1.5;
    if (w.ok && w.tmax.length > 1 && w.tmax[1] >= 15 && w.tmax[1] <= 27) score += 0.5;
    if (score >= 3) {
      out.add(Prediction(score >= 4.5 ? 2 : 1, 'fungal', 'خطر أمراض فطرية خلال 48 ساعة',
          'رطوبة ${hum?.round() ?? '-'}%${risk >= 1 ? '، ${risk.round()} ساعات ظروف مواتية' : ''}'
          '${w.ok && w.prob.length > 1 && w.prob[1] >= 60 ? '، ومطر محتمل غداً' : ''}. حسّن التهوية، وأجّل الري المسائي، وافحص الأوراق.'));
    }

    // 4) انحراف EC و pH (في التسميد التلقائي)
    final fertMode = st.fertMode;
    final target = st.ecTarget;
    final ec = st.ec;
    final es = slopePerHour(hist['ec'] ?? const [], periodSec, windowHours: 6);
    if (fertMode == 1 && ec != null && target != null && es != null && es.abs() > 0.02) {
      final in12 = ec + es * 12;
      final dev = n(sec('alerts'), 'ecMaxDev', 0.6);
      if ((in12 - target).abs() > dev) {
        out.add(Prediction(1, 'ec', es > 0 ? 'EC يرتفع باستمرار' : 'EC ينخفض باستمرار',
            'قد يصل إلى ${in12.toStringAsFixed(2)} خلال 12 ساعة (الهدف ${target.toStringAsFixed(1)}). '
            '${es > 0 ? 'تحقق من مضخات الجرعات أو تبخر الخزان.' : 'تحقق من نفاد السماد المركز أو انسداد المضخات.'}'));
      }
    }
    final ph = st.ph, phMin = st.phMin, phMax = st.phMax;
    final ps = slopePerHour(hist['ph'] ?? const [], periodSec, windowHours: 6);
    if (ph != null && ps != null && phMin != null && phMax != null && ps.abs() > 0.02) {
      final in12 = ph + ps * 12;
      if (in12 > phMax + 0.3 || in12 < phMin - 0.3) {
        out.add(Prediction(1, 'ph', ps > 0 ? 'pH يرتفع' : 'pH ينخفض',
            'قد يصل إلى ${in12.toStringAsFixed(1)} خلال 12 ساعة (المجال ${phMin.toStringAsFixed(1)}–${phMax.toStringAsFixed(1)}). '
            '${ps > 0 ? 'تحقق من مخزون خافض pH.' : 'تحقق من جرعات الحمض ومعايرة الحساس.'}'));
      }
    }

    // 5) الطاقة: استهلاك أكبر من الشحن
    if (st.powerEnabled && st.powerOk) {
      final pct = st.battPct ?? 100;
      final recent = days.length > 3 ? days.sublist(days.length - 4, days.length - 1) : const <DayRec>[];
      final inSum = recent.fold(0.0, (a, d) => a + d.whIn), outSum = recent.fold(0.0, (a, d) => a + d.whOut);
      if (recent.isNotEmpty && outSum > inSum * 1.05 && pct < 70) {
        out.add(Prediction(pct < 40 ? 2 : 1, 'power', 'البطارية تفقد شحنها يوماً بعد يوم',
            'الاستهلاك في آخر ${recent.length} أيام (${(outSum / 1000).toStringAsFixed(1)} kWh) أكبر من الشحن الشمسي '
            '(${(inSum / 1000).toStringAsFixed(1)} kWh). قلّل الإنارة والضباب أو أضف لوحاً.'));
      }
    }

    // 6) إجهاد حراري غداً
    final heatT = n(sec('wx'), 'heatT', 35);
    if (w.ok && w.tmax.length > 1 && w.tmax[1] >= heatT) {
      out.add(Prediction(1, 'heat', 'يوم حار غداً (${w.tmax[1].round()}°م)',
          'جهّز الضباب والتظليل، وتأكد أن مدة الري تزيد تلقائياً، وراقب الخزان.'));
    }

    // 7) الحرارة ترتفع بسرعة الآن
    final ts = slopePerHour(hist['t'] ?? const [], periodSec, windowHours: 1);
    final fanOn = n(sec('climate'), 'fanOn', 32);
    if (t != null && ts != null && ts > 2 && t > fanOn - 3 && t < fanOn + 5) {
      final h = (fanOn + 3 - t) / ts;
      out.add(Prediction(h < 2 ? 1 : 0, 'temp', 'الحرارة ترتفع بسرعة',
          '+${ts.toStringAsFixed(1)}°/ساعة. قد تتجاوز ${(fanOn + 3).round()}° بعد ${hoursLabel(h.clamp(0, 99).toDouble())}.',
          hours: h));
    }

    out.sort((a, b) => b.level != a.level ? b.level.compareTo(a.level) : (a.hours ?? 999).compareTo(b.hours ?? 999));
    return out;
  }
}
