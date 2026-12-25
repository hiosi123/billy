import 'package:shared_preferences/shared_preferences.dart';

/// 마지막에 연 건물 — 건물이 여럿이어도 다음에 켤 때 고르지 않고 바로 들어가게.
class LastBuilding {
  LastBuilding._();
  static const _key = 'billy_last_building';

  static Future<int?> load() async {
    try {
      return (await SharedPreferences.getInstance()).getInt(_key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(int id) async {
    try {
      await (await SharedPreferences.getInstance()).setInt(_key, id);
    } catch (_) {
      // 못 적으면 다음에 목록에서 고르면 된다
    }
  }
}
