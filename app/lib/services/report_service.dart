import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/farm_state.dart';
import 'season_store.dart';

/// ملخص الاستهلاك والتكلفة لفترة من السجل اليومي
class CostSummary {
  final List<DayRec> days;
  final CostPrices prices;
  final List<HarvestEntry> harvest; // حصاد داخل الفترة

  CostSummary(this.days, this.prices, this.harvest);

  double get liters => days.fold(0.0, (a, d) => a + d.liters);
  List<double> get zoneLiters => List.generate(3, (z) => days.fold(0.0, (a, d) => a + d.zoneLiters[z]));
  double ml(int i) => days.fold(0.0, (a, d) => a + d.ml[i]);
  double hours(int Function(DayRec) f) => days.fold(0, (int a, d) => a + f(d)) / 3600.0;

  double get pumpH => hours((d) => d.pumpS);
  double get fanH => hours((d) => d.fanS);
  double get lightH => hours((d) => d.lightS);
  double get mistH => hours((d) => d.mistS);

  /// الاستهلاك المقاس من حساس الطاقة إن وُجد، وإلا تقدير من ساعات التشغيل وقدرة الأجهزة
  double get measuredKwh => days.fold(0.0, (a, d) => a + d.whOut) / 1000;
  double get solarKwh => days.fold(0.0, (a, d) => a + d.whIn) / 1000;
  double get estimatedKwh =>
      (pumpH * prices.pumpW + fanH * prices.fanW + lightH * prices.lightW + mistH * prices.mistW) / 1000;
  bool get hasMeasured => measuredKwh > 0.01;
  double get kwh => hasMeasured ? measuredKwh : estimatedKwh;

  double get waterCost => liters / 1000 * prices.waterM3;
  double get fertCost => ml(0) / 1000 * prices.fertA + ml(1) / 1000 * prices.fertB;
  double get acidCost => ml(2) / 1000 * prices.acid;
  double get energyCost => kwh * prices.kwh;
  double get total => waterCost + fertCost + acidCost + energyCost;

  double dayCost(DayRec d) {
    final e = d.whOut > 0
        ? d.whOut / 1000
        : (d.pumpS * prices.pumpW + d.fanS * prices.fanW + d.lightS * prices.lightW + d.mistS * prices.mistW) / 3600 / 1000;
    return d.liters / 1000 * prices.waterM3 +
        d.ml[0] / 1000 * prices.fertA +
        d.ml[1] / 1000 * prices.fertB +
        d.ml[2] / 1000 * prices.acid +
        e * prices.kwh;
  }

  double get harvestKg => harvest.fold(0.0, (a, h) => a + h.kg);
  double get revenue => harvest.fold(0.0, (a, h) => a + h.kg * h.pricePerKg);
  double? get costPerKg => harvestKg > 0 ? total / harvestKg : null;
  double? get litersPerKg => harvestKg > 0 ? liters / harvestKg : null;
  double get avgPerDay => days.isEmpty ? 0 : total / days.length;
}

String dateLabel(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// تقرير PDF عربي (خط DejaVu Sans المضمّن يدعم العربية دون إنترنت)
class ReportPdf {
  static Future<List<int>> build({required String farmName, required CostSummary s, required List<String> zoneNames}) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
    final cur = s.prices.currency;
    final green = PdfColor.fromHex('#2E7D4F');
    final soft = PdfColor.fromHex('#EAF4EE');
    String n(double v, [int d = 1]) => v.toStringAsFixed(d);

    final doc = pw.Document(
      title: 'تقرير الاستهلاك والتكلفة — $farmName',
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );

    pw.Widget stat(String label, String value) => pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.all(3),
            padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: pw.BoxDecoration(color: soft, borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Column(children: [
              pw.Text(value, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: green)),
              pw.SizedBox(height: 2),
              pw.Text(label, style: const pw.TextStyle(fontSize: 9)),
            ]),
          ),
        );

    pw.Widget table(List<String> head, List<List<String>> rows) => pw.TableHelper.fromTextArray(
          headers: head,
          data: rows,
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: green),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellAlignment: pw.Alignment.center,
          oddRowDecoration: pw.BoxDecoration(color: soft),
          border: null,
        );

    final from = s.days.isEmpty ? '' : dateLabel(s.days.first.date);
    final to = s.days.isEmpty ? '' : dateLabel(s.days.last.date);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: green, width: 2))),
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('تقرير الاستهلاك والتكلفة', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: green)),
              pw.Text('$farmName · من $from إلى $to (${s.days.length} يوم)', style: const pw.TextStyle(fontSize: 10)),
            ]),
            pw.Text('مزرعة سبارك الذكية', style: pw.TextStyle(fontSize: 10, color: green)),
          ]),
        ),
        footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('أُنشئ من تطبيق مزرعة سبارك · ${dateLabel(DateTime.now())}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
          pw.Text('صفحة ${ctx.pageNumber} من ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        ]),
        build: (ctx) => [
          pw.SizedBox(height: 10),
          pw.Row(children: [
            stat('التكلفة الإجمالية', '${n(s.total, 0)} $cur'),
            stat('متوسط اليوم', '${n(s.avgPerDay, 1)} $cur'),
            stat('الماء', '${n(s.liters / 1000, 2)} م³'),
            stat('الطاقة', '${n(s.kwh, 1)} kWh'),
          ]),
          if (s.harvestKg > 0)
            pw.Row(children: [
              stat('الحصاد', '${n(s.harvestKg, 0)} كغ'),
              stat('تكلفة الكيلو', '${n(s.costPerKg!, 2)} $cur'),
              stat('ماء لكل كيلو', '${n(s.litersPerKg!, 0)} لتر'),
              if (s.revenue > 0) stat('قيمة المبيعات', '${n(s.revenue, 0)} $cur'),
            ]),
          pw.SizedBox(height: 14),
          pw.Text('توزيع التكلفة', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          table(['البند', 'الكمية', 'السعر', 'التكلفة'], [
            ['الماء', '${n(s.liters, 0)} لتر', '${n(s.prices.waterM3)} $cur/م³', '${n(s.waterCost)} $cur'],
            ['سماد A', '${n(s.ml(0), 0)} مل', '${n(s.prices.fertA)} $cur/لتر', '${n(s.ml(0) / 1000 * s.prices.fertA)} $cur'],
            ['سماد B', '${n(s.ml(1), 0)} مل', '${n(s.prices.fertB)} $cur/لتر', '${n(s.ml(1) / 1000 * s.prices.fertB)} $cur'],
            ['خافض pH', '${n(s.ml(2), 0)} مل', '${n(s.prices.acid)} $cur/لتر', '${n(s.acidCost)} $cur'],
            [
              s.hasMeasured ? 'الكهرباء (مقاسة)' : 'الكهرباء (تقديرية)',
              '${n(s.kwh, 1)} kWh',
              '${n(s.prices.kwh, 2)} $cur/kWh',
              '${n(s.energyCost)} $cur'
            ],
            ['المجموع', '', '', '${n(s.total)} $cur'],
          ]),
          pw.SizedBox(height: 14),
          pw.Text('تشغيل الأجهزة والطاقة', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          table(['المضخة', 'المروحة', 'الإنارة', 'الضباب', 'شحن شمسي'], [
            ['${n(s.pumpH)} ساعة', '${n(s.fanH)} ساعة', '${n(s.lightH)} ساعة', '${n(s.mistH)} ساعة', '${n(s.solarKwh, 1)} kWh'],
          ]),
          pw.SizedBox(height: 14),
          pw.Text('الماء حسب القطاع', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          table(zoneNames, [s.zoneLiters.map((l) => '${n(l, 0)} لتر').toList()]),
          pw.SizedBox(height: 14),
          pw.Text('السجل اليومي', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          table(
            ['التاريخ', 'ماء (لتر)', 'A (مل)', 'B (مل)', 'pH (مل)', 'المضخة (د)', 'الحرارة', 'التكلفة'],
            s.days
                .map((d) => [
                      dateLabel(d.date),
                      n(d.liters, 0),
                      n(d.ml[0], 0),
                      n(d.ml[1], 0),
                      n(d.ml[2], 0),
                      (d.pumpS / 60).round().toString(),
                      d.tMin == null ? '—' : '${n(d.tMin!, 0)}–${n(d.tMax!, 0)}°',
                      '${n(s.dayCost(d))} $cur',
                    ])
                .toList(),
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'ملاحظة: الأسعار من إعدادات التطبيق. الكهرباء تُحسب من حساس الطاقة إن وُجد، وإلا تقديرياً من ساعات التشغيل وقدرة الأجهزة '
            '(المضخة ${n(s.prices.pumpW, 0)}W، المروحة ${n(s.prices.fanW, 0)}W، الإنارة ${n(s.prices.lightW, 0)}W، الضباب ${n(s.prices.mistW, 0)}W).',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
