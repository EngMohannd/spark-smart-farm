import 'farm_controller.dart';
import 'prediction_service.dart';

/// يجمع السجل اللازم من الجهاز ويحسب التوقعات (يُستخدم في شاشة التوقعات والمساعد الزراعي)
Future<List<Prediction>> loadPredictions(FarmController c) async {
  final st = c.state;
  if (st == null) return [];
  const metrics = ['lvl', 's1', 's2', 's3', 'ec', 'ph', 't', 'h'];
  final results = await Future.wait(metrics.map((m) => c.history(m, 'day')));
  final hist = {for (var i = 0; i < metrics.length; i++) metrics[i]: results[i]};
  final days = await c.daylog(7);
  return PredictionService.compute(st: st, config: c.config, hist: hist, days: days, zoneName: c.zoneName);
}
