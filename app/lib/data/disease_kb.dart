/// قاعدة معرفة مختصرة لأشهر أمراض الطماطم والخيار والبطاطا
/// بروتوكولات العلاج (Protocol) مأخوذة من قاعدة بيانات مشروع smart-crop-doctor
/// (plant_diseases.csv / plant_treatments.csv)
/// (معلومات إرشادية عامة — يجب مراجعة مهندس زراعي والالتزام بملصق المبيد)

/// بروتوكول علاج موثّق: مادة فعالة + اسم تجاري + جرعة + فترة الأمان قبل الحصاد (PHI)
class Protocol {
  final String type;
  final String active;
  final String trade;
  final String dosage;
  final int? phiDays;
  final String instructions;
  const Protocol({
    required this.type,
    required this.active,
    this.trade = '',
    required this.dosage,
    this.phiDays,
    this.instructions = '',
  });

  String get phiLabel => phiDays == null ? '—' : (phiDays == 0 ? 'بدون انتظار' : '$phiDays يوم');
}
class TreatmentPhase {
  final String title;
  final String when;
  final List<String> steps;
  const TreatmentPhase(this.title, this.when, this.steps);
}

class Disease {
  final String key;
  final String nameAr;
  final String nameEn;
  final String scientific;
  final int severity; // 0 سليمة، 1 منخفضة، 2 متوسطة، 3 عالية
  final String recovery;
  final List<String> overview;
  final List<TreatmentPhase> plan;
  final List<String> prevention;
  final List<Protocol> protocols;
  const Disease({
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.scientific,
    required this.severity,
    required this.recovery,
    required this.overview,
    required this.plan,
    required this.prevention,
    this.protocols = const [],
  });

  bool get healthy => severity == 0;
  String get severityLabel => const ['لا يوجد', 'منخفضة', 'متوسطة', 'عالية'][severity];
}

const _hygiene = TreatmentPhase('تحسين الظروف', 'مستمر', [
  'اسقِ عند قاعدة النبات صباحاً وتجنّب بلل الأوراق',
  'حسّن التهوية وقلّل الرطوبة حول الأوراق (شغّل المروحة من التطبيق)',
]);

const diseases = <Disease>[
  Disease(
    key: 'early_blight',
    nameAr: 'اللفحة المبكرة',
    nameEn: 'Early Blight',
    scientific: 'Alternaria solani',
    severity: 2,
    recovery: '2–3 أسابيع',
    overview: [
      'بقع بنية داكنة بحلقات متداخلة تشبه الهدف',
      'اصفرار حول البقع يبدأ من الأوراق السفلية القديمة',
      'تنتشر مع الحرارة والرطوبة العالية',
    ],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', [
        'اقطع الأوراق المصابة وأتلفها بعيداً عن المزرعة',
        'عقّم المقص بالكحول بين كل نبتة وأخرى',
      ]),
      TreatmentPhase('بدء العلاج', '24–48 ساعة', [
        'عضوي: مركبات النحاس أو Bacillus subtilis',
        'كيميائي: مبيد فطري مرخص (مثل كلوروثالونيل أو أزوكسيستروبين) بالتناوب',
      ]),
      TreatmentPhase('المتابعة', 'كل 7–10 أيام', ['كرّر الرش حسب الملصق وصوّر النبات للمقارنة']),
      _hygiene,
    ],
    protocols: [
      Protocol(
        type: 'مبيد فطري',
        active: 'كلوروثالونيل (Chlorothalonil)',
        trade: 'Daconil',
        dosage: '2.0 مل/لتر',
        phiDays: 7,
        instructions: 'رش عند ظهور أول البقع، وكرّر كل 7–10 أيام في الجو الرطب',
      ),
    ],
    prevention: [
      'لا تزرع الطماطم أو البطاطا في نفس التربة موسمين متتاليين',
      'أزل بقايا النباتات المصابة من الأرض',
      'استخدم تغطية للتربة لمنع رذاذ التربة على الأوراق',
    ],
  ),
  Disease(
    key: 'late_blight',
    nameAr: 'اللفحة المتأخرة',
    nameEn: 'Late Blight',
    scientific: 'Phytophthora infestans',
    severity: 3,
    recovery: 'سريع الانتشار — تدخّل فوراً',
    overview: [
      'بقع مائية رمادية أو بنية كبيرة غير منتظمة',
      'زغب أبيض على السطح السفلي للورقة في الرطوبة العالية',
      'قد يقضي على النباتات خلال أيام في الجو البارد الرطب',
    ],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', [
        'اقلع النباتات شديدة الإصابة وضعها في أكياس مغلقة',
        'أوقف الري بالرش وقلّل الرطوبة فوراً',
      ]),
      TreatmentPhase('بدء العلاج', 'خلال 24 ساعة', [
        'مبيد فطري مرخص مخصص للبياض الزغبي/اللفحة (مثل مانكوزيب أو مركبات النحاس) حسب الملصق',
      ]),
      TreatmentPhase('المتابعة', 'كل 5–7 أيام', ['افحص النباتات المجاورة يومياً']),
      _hygiene,
    ],
    protocols: [
      Protocol(
        type: 'مبيد فطري وقائي',
        active: 'هيدروكسيد النحاس (Copper Hydroxide)',
        trade: 'Kocide 3000',
        dosage: '2.0 غم/لتر',
        phiDays: 3,
        instructions: 'رش وقائياً قبل الأمطار أو فور ملاحظة اللفحة',
      ),
    ],
    prevention: ['استخدم أصنافاً مقاومة', 'تجنّب الري المسائي', 'باعد بين النباتات'],
  ),
  Disease(
    key: 'septoria',
    nameAr: 'التبقع السبتوري',
    nameEn: 'Septoria Leaf Spot',
    scientific: 'Septoria lycopersici',
    severity: 2,
    recovery: '2–3 أسابيع',
    overview: ['بقع صغيرة دائرية بمركز رمادي وحافة داكنة', 'نقاط سوداء دقيقة داخل البقع', 'تبدأ من الأوراق السفلية'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['أزل الأوراق السفلية المصابة']),
      TreatmentPhase('بدء العلاج', '24–48 ساعة', ['مبيد فطري نحاسي أو كلوروثالونيل حسب الملصق']),
      _hygiene,
    ],
    prevention: ['دورة زراعية', 'إزالة الأعشاب الضارة', 'عدم العمل بين النباتات وهي مبللة'],
  ),
  Disease(
    key: 'bacterial_spot',
    nameAr: 'التبقع البكتيري',
    nameEn: 'Bacterial Spot',
    scientific: 'Xanthomonas spp.',
    severity: 2,
    recovery: '3–4 أسابيع',
    overview: ['بقع صغيرة مائية تتحول للبني الداكن', 'قد تظهر على الثمار كبقع خشنة'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['أزل الأجزاء المصابة وعقّم الأدوات']),
      TreatmentPhase('بدء العلاج', '24–48 ساعة', ['مركبات النحاس المرخصة (لا تعالج المضادات الحيوية دون استشارة)']),
      _hygiene,
    ],
    prevention: ['بذور وشتلات سليمة معتمدة', 'تجنّب الري بالرش'],
  ),
  Disease(
    key: 'leaf_mold',
    nameAr: 'عفن الأوراق',
    nameEn: 'Leaf Mold',
    scientific: 'Passalora fulva',
    severity: 1,
    recovery: '1–2 أسبوع',
    overview: ['بقع صفراء باهتة على السطح العلوي', 'نمو زيتوني مخملي على السطح السفلي', 'شائع في البيوت المحمية الرطبة'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['خفّض الرطوبة تحت 85% وزِد التهوية']),
      TreatmentPhase('بدء العلاج', '48 ساعة', ['مبيد فطري مرخص عند انتشار الإصابة']),
      _hygiene,
    ],
    prevention: ['تهوية جيدة للبيت المحمي', 'تقليم الأوراق السفلية'],
  ),
  Disease(
    key: 'target_spot',
    nameAr: 'التبقع الهدفي',
    nameEn: 'Target Spot',
    scientific: 'Corynespora cassiicola',
    severity: 2,
    recovery: '2–3 أسابيع',
    overview: ['بقع بنية بحلقات متحدة المركز', 'قد تصيب الثمار والسيقان'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['أزل الأوراق المصابة']),
      TreatmentPhase('بدء العلاج', '24–48 ساعة', ['مبيد فطري مرخص بالتناوب']),
      _hygiene,
    ],
    prevention: ['تقليم لتحسين التهوية', 'إزالة البقايا النباتية'],
  ),
  Disease(
    key: 'spider_mite',
    nameAr: 'العنكبوت الأحمر',
    nameEn: 'Spider Mites',
    scientific: 'Tetranychus urticae',
    severity: 2,
    recovery: '1–2 أسبوع',
    overview: ['تنقيط أصفر دقيق على الأوراق', 'خيوط عنكبوتية رفيعة على السطح السفلي', 'ينتشر في الجو الحار الجاف'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['اغسل الأوراق برذاذ ماء على السطح السفلي', 'ارفع الرطوبة قليلاً']),
      TreatmentPhase('بدء العلاج', '24–48 ساعة', ['زيت النيم أو صابون زراعي، أو مبيد أكاروسي مرخص']),
      TreatmentPhase('المتابعة', 'كل 5–7 أيام', ['كرّر حسب الملصق وراقب السطح السفلي للأوراق']),
    ],
    prevention: ['تجنّب الجفاف الشديد', 'مراقبة دورية بعدسة مكبرة'],
  ),
  Disease(
    key: 'yellow_leaf_curl',
    nameAr: 'فيروس تجعد واصفرار الأوراق',
    nameEn: 'Tomato Yellow Leaf Curl Virus',
    scientific: 'TYLCV',
    severity: 3,
    recovery: 'لا يوجد علاج للفيروس',
    overview: ['تجعد الأوراق للأعلى واصفرار حوافها', 'تقزم النبات وضعف العقد', 'تنقله الذبابة البيضاء'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['اقلع النباتات المصابة وأتلفها بعيداً']),
      TreatmentPhase('مكافحة الناقل', 'فوراً', ['مصائد صفراء لاصقة ومكافحة الذبابة البيضاء بمبيد مرخص']),
    ],
    prevention: ['شباك حشرية 50 mesh على البيت المحمي', 'أصناف متحملة للفيروس'],
  ),
  Disease(
    key: 'mosaic',
    nameAr: 'فيروس الموزاييك',
    nameEn: 'Mosaic Virus',
    scientific: 'ToMV / ToBRFV',
    severity: 3,
    recovery: 'لا يوجد علاج للفيروس',
    overview: ['تبرقش الأوراق بالأخضر الفاتح والداكن', 'تشوه الأوراق والثمار'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['اقلع النباتات المصابة', 'اغسل اليدين وعقّم الأدوات (ينتقل باللمس)']),
    ],
    prevention: ['بذور معتمدة', 'منع التدخين داخل البيت المحمي', 'تعقيم الأدوات باستمرار'],
  ),
  Disease(
    key: 'powdery_mildew',
    nameAr: 'البياض الدقيقي',
    nameEn: 'Powdery Mildew',
    scientific: 'Podosphaera / Leveillula',
    severity: 2,
    recovery: '1–2 أسبوع',
    overview: ['مسحوق أبيض على سطح الأوراق', 'اصفرار وجفاف الأوراق لاحقاً'],
    plan: [
      TreatmentPhase('بدء العلاج', '24 ساعة', ['كبريت ميكروني أو بيكربونات البوتاسيوم أو مبيد مرخص حسب الملصق']),
      _hygiene,
    ],
    protocols: [
      Protocol(
        type: 'حيوي / كيميائي',
        active: 'كبريت ميكروني أو بيكربونات البوتاسيوم',
        trade: 'Thiovit Jet',
        dosage: '3.0 غم/لتر',
        phiDays: 1,
        instructions: 'رش صباحاً باكراً أو مساءً، ولا ترش إذا زادت الحرارة عن 30°م',
      ),
    ],
    prevention: ['تهوية جيدة', 'تجنب التسميد الآزوتي الزائد'],
  ),
  Disease(
    key: 'downy_mildew',
    nameAr: 'البياض الزغبي',
    nameEn: 'Downy Mildew',
    scientific: 'Pseudoperonospora cubensis',
    severity: 3,
    recovery: '2–3 أسابيع',
    overview: ['بقع صفراء زاوية بين العروق', 'زغب رمادي على السطح السفلي'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['خفّض الرطوبة وأزل الأوراق المصابة بشدة']),
      TreatmentPhase('بدء العلاج', '24 ساعة', ['مبيد فطري مرخص للبياض الزغبي بالتناوب']),
      _hygiene,
    ],
    protocols: [
      Protocol(
        type: 'مبيد فطري جهازي',
        active: 'ميفينوكسام + مانكوزيب (Mefenoxam + Mancozeb)',
        trade: 'Ridomil Gold',
        dosage: '2.5 غم/لتر',
        phiDays: 14,
        instructions: 'غطِّ السطحين العلوي والسفلي للأوراق جيداً',
      ),
    ],
    prevention: ['ري صباحي', 'تهوية ليلية للبيت المحمي'],
  ),
  Disease(
    key: 'blossom_end_rot',
    nameAr: 'تعفن الطرف الزهري',
    nameEn: 'Blossom End Rot',
    scientific: 'نقص كالسيوم فسيولوجي',
    severity: 1,
    recovery: 'الثمار الجديدة تسلم خلال 1–2 أسبوع',
    overview: [
      'بقعة غائرة بنية أو سوداء في طرف الثمرة المقابل للعنق',
      'سببها نقص الكالسيوم في الثمرة بسبب تذبذب الري، لا مرض معدٍ',
      'تزيد مع ارتفاع EC أو الجفاف ثم الري الغزير',
    ],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', [
        'أزل الثمار المصابة',
        'ثبّت رطوبة التربة: ري منتظم بكميات صغيرة (راجع وضع الري التلقائي للقطاع)',
      ]),
      TreatmentPhase('التغذية', 'خلال 48 ساعة', [
        'رش ورقي بالكالسيوم على العناقيد النامية',
        'تأكد أن EC المحلول ليس مرتفعاً وأن pH بين 5.8 و6.5',
      ]),
    ],
    protocols: [
      Protocol(
        type: 'تغذية ورقية',
        active: 'كلوريد الكالسيوم / نترات الكالسيوم',
        trade: 'Cal-Max Pro',
        dosage: '4.0 مل/لتر',
        phiDays: 0,
        instructions: 'رش مباشرة على العناقيد النامية، واضبط خطوط الري بالتنقيط',
      ),
    ],
    prevention: ['ري منتظم دون جفاف ثم غمر', 'تسميد متوازن بالكالسيوم', 'تجنب الإفراط في الأمونيوم'],
  ),
  Disease(
    key: 'black_spot',
    nameAr: 'التبقع الأسود',
    nameEn: 'Black Spot',
    scientific: 'Diplocarpon / Alternaria spp.',
    severity: 2,
    recovery: '2–3 أسابيع',
    overview: ['بقع سوداء دائرية بحواف غير منتظمة', 'اصفرار حول البقع وتساقط الأوراق', 'تنتشر في الطقس الرطب'],
    plan: [
      TreatmentPhase('إجراءات فورية', 'اليوم', ['أزل الأوراق المصابة والمتساقطة']),
      TreatmentPhase('بدء العلاج', 'عند أول ظهور', ['مبيد فطري جهازي مرخص، وكرّر كل 10–14 يوماً إن استمر الطقس الرطب']),
      _hygiene,
    ],
    protocols: [
      Protocol(
        type: 'مبيد فطري جهازي',
        active: 'تيبوكونازول / دايفينوكونازول',
        trade: 'Score 250 EC',
        dosage: '0.5 مل/لتر',
        phiDays: 14,
        instructions: 'رش جيداً عند أول ظهور للبقع، وكرّر كل 10–14 يوماً',
      ),
    ],
    prevention: ['تجنّب بلل الأوراق', 'تهوية جيدة', 'إزالة البقايا المصابة'],
  ),
  Disease(
    key: 'healthy',
    nameAr: 'سليمة',
    nameEn: 'Healthy',
    scientific: '—',
    severity: 0,
    recovery: '—',
    overview: ['لا توجد أعراض مرضية واضحة', 'استمر بالمراقبة الدورية'],
    plan: [],
    prevention: ['حافظ على برنامج ري وتسميد منتظم', 'افحص النباتات أسبوعياً'],
  ),
];

Disease? diseaseForLabel(String label) {
  final l = label.toLowerCase().replaceAll(' ', '_');
  for (final d in diseases) {
    if (l.contains(d.key)) return d;
  }
  if (l.contains('mite')) return diseases.firstWhere((d) => d.key == 'spider_mite');
  if (l.contains('curl')) return diseases.firstWhere((d) => d.key == 'yellow_leaf_curl');
  if (l.contains('blossom')) return diseases.firstWhere((d) => d.key == 'blossom_end_rot');
  return null;
}

Disease? diseaseByKey(String? key) {
  if (key == null) return null;
  for (final d in diseases) {
    if (d.key == key) return d;
  }
  return null;
}

/// نص قاعدة المعرفة الذي يُرسل لنموذج الذكاء الاصطناعي (مثل الاسترجاع RAG في smart-crop-doctor)
String kbForPrompt() {
  final b = StringBuffer();
  for (final d in diseases) {
    b.write('- key=${d.key} | ${d.nameEn} | ${d.nameAr}');
    for (final p in d.protocols) {
      b.write(' | protocol: ${p.active} (${p.trade}) ${p.dosage}, PHI ${p.phiDays ?? '-'} days');
    }
    b.writeln();
  }
  return b.toString();
}

const generalTips = [
  ('الري', 'اسقِ صباحاً عند قاعدة النبات وتجنّب بلل الأوراق.'),
  ('التهوية', 'حافظ على مسافات زراعة تسمح بتدفق الهواء بين النباتات.'),
  ('النظافة', 'عقّم الأدوات وأزل بقايا النباتات المصابة من الأرض.'),
  ('الدورة الزراعية', 'لا تزرع الطماطم أو البطاطا في نفس التربة موسمين متتاليين.'),
];
