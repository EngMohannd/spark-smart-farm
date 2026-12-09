import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/farm_profile.dart';

/// حفظ المزارع المضافة على الجوال
class ProfileStore {
  static const _kProfiles = 'farm_profiles';
  static const _kCurrent = 'current_farm';
  static const _kOnboarded = 'onboarded';
  static const _kNotify = 'notify_alerts';

  Future<List<FarmProfile>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kProfiles);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => FarmProfile.fromJson((e as Map).cast<String, dynamic>())).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<FarmProfile> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kProfiles, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  Future<String?> currentId() async => (await SharedPreferences.getInstance()).getString(_kCurrent);
  Future<void> setCurrentId(String id) async => (await SharedPreferences.getInstance()).setString(_kCurrent, id);

  Future<bool> onboarded() async => (await SharedPreferences.getInstance()).getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded() async => (await SharedPreferences.getInstance()).setBool(_kOnboarded, true);

  Future<bool> notify() async => (await SharedPreferences.getInstance()).getBool(_kNotify) ?? true;
  Future<void> setNotify(bool v) async => (await SharedPreferences.getInstance()).setBool(_kNotify, v);
}
