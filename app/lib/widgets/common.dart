import 'dart:math';

import 'package:flutter/material.dart';

import '../theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? AppColors.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  const SectionTitle(this.icon, this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(children: [
        Icon(icon, size: 20, color: AppColors.muted),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.text)),
        const Spacer(),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class IconBubble extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bg;
  final double size;
  const IconBubble(this.icon, {super.key, this.color = AppColors.green, this.bg = AppColors.greenSoft, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// صف جهاز مع مفتاح تشغيل (كما في تصميم الصفحة الرئيسية)
class DeviceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool busy;
  final ValueChanged<bool>? onChanged;
  final Color iconColor;
  final Color iconBg;
  final VoidCallback? onLongPress;
  const DeviceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    this.onChanged,
    this.busy = false,
    this.iconColor = AppColors.green,
    this.iconBg = AppColors.greenSoft,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          IconBubble(icon, color: iconColor, bg: iconBg),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ]),
          ),
          busy
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
                )
              : Switch(value: value, onChanged: onChanged),
        ]),
      ),
    );
  }
}

/// أزرار مقسّمة على شكل حبوب (يدوي / تلقائي / مجدول)
class PillSegments extends StatelessWidget {
  final List<String> labels;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int> onChanged;
  const PillSegments({super.key, required this.labels, required this.selected, required this.onChanged, this.icons});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: const Color(0xFFE4E8E6), borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: List.generate(labels.length, (i) {
          final sel = i == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: sel ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: sel ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6)] : null,
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (icons != null) Icon(icons![i], size: 18, color: sel ? AppColors.text : AppColors.muted),
                  if (icons != null) const SizedBox(width: 6),
                  Flexible(
                    child: Text(labels[i],
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                            color: sel ? AppColors.text : AppColors.muted)),
                  ),
                ]),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// شرائح اختيار (5 د / 10 د / 15 د) أو (ساعة / يوم / أسبوع)
class ChoicePills<T> extends StatelessWidget {
  final List<T> values;
  final T? selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final Widget Function(T, bool)? leading;
  const ChoicePills({super.key, required this.values, required this.selected, required this.label, required this.onSelected, this.leading});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: values.map((v) {
        final sel = v == selected;
        return GestureDetector(
          onTap: () => onSelected(v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: sel ? AppColors.greenDark : Colors.white,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: sel ? AppColors.greenDark : AppColors.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (leading != null) leading!(v, sel),
              if (leading != null) const SizedBox(width: 6),
              Text(label(v), style: TextStyle(fontWeight: FontWeight.w700, color: sel ? Colors.white : AppColors.text)),
            ]),
          ),
        );
      }).toList(),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String text;
  final Color color;
  final Color bg;
  final IconData? icon;
  const StatusChip(this.text, {super.key, this.color = AppColors.text, this.bg = const Color(0xFFE9EDEB), this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) Icon(icon, size: 15, color: color),
        if (icon != null) const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

/// حلقة رطوبة التربة
class SoilRing extends StatelessWidget {
  final double? value; // 0..100
  final double size;
  final String label;
  const SoilRing({super.key, required this.value, this.size = 140, this.label = 'رطوبة التربة'});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter((value ?? 0) / 100),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.water_drop_outlined, size: 18, color: AppColors.blue),
            Text(value == null ? '--' : '${value!.round()}%',
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.text)),
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  _RingPainter(this.v);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final bg = Paint()
      ..color = const Color(0xFFE2E7E4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final fg = Paint()
      ..color = AppColors.blue
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = stroke;
    canvas.drawArc(r, 0, 2 * pi, false, bg);
    canvas.drawArc(r, -pi / 2, 2 * pi * v.clamp(0.0, 1.0), false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.v != v;
}

/// رسم بياني خطي خفيف بدون مكتبات خارجية
class LineChart extends StatelessWidget {
  final List<double?> values;
  final List<String> xLabels;
  final Color color;
  final double height;
  const LineChart({super.key, required this.values, this.xLabels = const [], this.color = AppColors.green, this.height = 170});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _LinePainter(values, color)),
      ),
      if (xLabels.isNotEmpty) const SizedBox(height: 6),
      if (xLabels.isNotEmpty)
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: xLabels.map((l) => Text(l, style: const TextStyle(fontSize: 12, color: AppColors.muted))).toList(),
          ),
        ),
    ]);
  }
}

class _LinePainter extends CustomPainter {
  final List<double?> v;
  final Color color;
  _LinePainter(this.v, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final pts = v.whereType<double>().toList();
    final grid = Paint()
      ..color = const Color(0xFFE6EAE8)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (pts.length < 2) return;
    var lo = pts.reduce(min), hi = pts.reduce(max);
    if ((hi - lo).abs() < 1e-6) {
      hi += 1;
      lo -= 1;
    }
    final pad = (hi - lo) * 0.12;
    lo -= pad;
    hi += pad;
    final n = v.length;
    Offset at(int i, double y) => Offset(n == 1 ? 0 : size.width * i / (n - 1), size.height * (1 - (y - lo) / (hi - lo)));

    final path = Path();
    final fill = Path();
    var started = false;
    Offset? first, last;
    for (var i = 0; i < n; i++) {
      final y = v[i];
      if (y == null) continue;
      final p = at(i, y);
      if (!started) {
        path.moveTo(p.dx, p.dy);
        fill.moveTo(p.dx, size.height);
        fill.lineTo(p.dx, p.dy);
        first = p;
        started = true;
      } else {
        path.lineTo(p.dx, p.dy);
        fill.lineTo(p.dx, p.dy);
      }
      last = p;
    }
    if (first == null || last == null) return;
    fill.lineTo(last.dx, size.height);
    fill.close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(last, 5, Paint()..color = color);
    canvas.drawCircle(last, 2.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}

/// إظهار نتيجة أمر من الجهاز
void showResult(BuildContext context, Map<String, dynamic> r, {String? okText}) {
  final ok = r['ok'] == true;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(ok ? (okText ?? (r['msg']?.toString() ?? 'تم')) : (r['msg']?.toString() ?? 'تعذر التنفيذ')),
      backgroundColor: ok ? AppColors.greenDark : AppColors.red,
      duration: const Duration(seconds: 2),
    ));
}

/// حقل رقمي مع زري + و −
class NumberStepper extends StatelessWidget {
  final String label;
  final double value;
  final double step;
  final double min;
  final double max;
  final int decimals;
  final String unit;
  final ValueChanged<double> onChanged;
  const NumberStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.step = 1,
    this.min = 0,
    this.max = 100,
    this.decimals = 0,
    this.unit = '',
  });

  @override
  Widget build(BuildContext context) {
    double fix(double x) => double.parse(x.clamp(min, max).toStringAsFixed(decimals));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
        _btn(Icons.remove, () => onChanged(fix(value - step))),
        SizedBox(
          width: 86,
          child: Text('${value.toStringAsFixed(decimals)} $unit',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        _btn(Icons.add, () => onChanged(fix(value + step))),
      ]),
    );
  }

  Widget _btn(IconData i, VoidCallback f) => InkWell(
        onTap: f,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(i, color: AppColors.green, size: 20),
        ),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          IconBubble(icon, size: 64),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          if (subtitle != null) const SizedBox(height: 6),
          if (subtitle != null)
            Text(subtitle!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
          if (action != null) const SizedBox(height: 16),
          if (action != null) action!,
        ]),
      ),
    );
  }
}
