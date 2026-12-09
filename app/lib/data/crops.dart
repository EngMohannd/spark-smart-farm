/// جداول المحاصيل ومراحل النمو — نفس قيم crops.h في برنامج ESP32
/// (الجهاز هو من يطبقها على الأتمتة؛ هنا للعرض والوضع التجريبي)
class CropStage {
  final int until; // آخر يوم في المرحلة
  final double ec, phMin, phMax;
  final int minM, maxM;
  final String name;
  const CropStage(this.until, this.ec, this.phMin, this.phMax, this.minM, this.maxM, this.name);
}

class CropInfo {
  final String key;
  final String nameAr;
  final String emoji;
  final List<CropStage> stages;
  const CropInfo(this.key, this.nameAr, this.emoji, this.stages);

  int stageFor(int day) {
    if (day < 0) return -1;
    for (var i = 0; i < stages.length; i++) {
      if (day <= stages[i].until) return i;
    }
    return stages.length - 1;
  }

  int get seasonDays => stages.last.until;
}

const crops = <CropInfo>[
  CropInfo('tomato', 'طماطم', '🍅', [
    CropStage(14, 1.2, 5.8, 6.5, 45, 65, 'شتل'),
    CropStage(40, 1.8, 5.8, 6.5, 40, 60, 'نمو خضري'),
    CropStage(70, 2.2, 5.8, 6.5, 40, 60, 'إزهار'),
    CropStage(240, 2.5, 5.8, 6.5, 38, 58, 'إثمار'),
  ]),
  CropInfo('cucumber', 'خيار', '🥒', [
    CropStage(10, 1.1, 5.8, 6.3, 50, 70, 'شتل'),
    CropStage(30, 1.6, 5.8, 6.3, 45, 68, 'نمو خضري'),
    CropStage(45, 1.9, 5.8, 6.3, 45, 68, 'إزهار'),
    CropStage(150, 2.0, 5.8, 6.3, 45, 68, 'إثمار'),
  ]),
  CropInfo('pepper', 'فلفل', '🫑', [
    CropStage(14, 1.2, 5.8, 6.5, 45, 65, 'شتل'),
    CropStage(45, 1.8, 5.8, 6.5, 40, 62, 'نمو خضري'),
    CropStage(75, 2.0, 5.8, 6.5, 40, 62, 'إزهار'),
    CropStage(240, 2.2, 5.8, 6.5, 40, 60, 'إثمار'),
  ]),
  CropInfo('eggplant', 'باذنجان', '🍆', [
    CropStage(14, 1.2, 5.8, 6.5, 45, 65, 'شتل'),
    CropStage(45, 2.0, 5.8, 6.5, 40, 62, 'نمو خضري'),
    CropStage(80, 2.3, 5.8, 6.5, 40, 62, 'إزهار'),
    CropStage(240, 2.5, 5.8, 6.5, 40, 60, 'إثمار'),
  ]),
  CropInfo('strawberry', 'فراولة', '🍓', [
    CropStage(20, 0.9, 5.5, 6.2, 50, 70, 'تجذير'),
    CropStage(50, 1.2, 5.5, 6.2, 45, 65, 'نمو خضري'),
    CropStage(90, 1.4, 5.5, 6.2, 45, 65, 'إزهار'),
    CropStage(300, 1.6, 5.5, 6.2, 45, 65, 'إثمار'),
  ]),
  CropInfo('lettuce', 'خس', '🥬', [
    CropStage(10, 0.8, 5.6, 6.2, 55, 75, 'شتل'),
    CropStage(30, 1.2, 5.6, 6.2, 50, 72, 'نمو'),
    CropStage(70, 1.4, 5.6, 6.2, 50, 72, 'اكتمال'),
  ]),
];

CropInfo? cropByKey(String? k) {
  if (k == null || k.isEmpty) return null;
  for (final c in crops) {
    if (c.key == k) return c;
  }
  return null;
}
