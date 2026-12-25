import 'package:shared_preferences/shared_preferences.dart';

/// 저장했거나 지운 읽기 결과 — 다시 보여 주지 않으려고 이 기기에 적어 둔다.
class ReadHandled {
  ReadHandled._();
  static const _key = 'billy_read_handled';
  static const _keep = 200;

  static Future<Set<int>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return {for (final s in p.getStringList(_key) ?? const <String>[]) ?int.tryParse(s)};
    } catch (_) {
      return {};
    }
  }

  static Future<void> add(Iterable<int> ids) async {
    final all = {...await load(), ...ids}.toList()..sort();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, [for (final id in all.skip(all.length > _keep ? all.length - _keep : 0)) '$id']);
    } catch (_) {
      // 못 적어도 저장은 이미 됐다 — 다음에 한 번 더 보일 뿐이다
    }
  }
}
