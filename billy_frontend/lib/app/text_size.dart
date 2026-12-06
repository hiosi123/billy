import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 글자 크기(설정 › 글자 크기) — 기기 글자 크기 설정 위에 한 번 더 곱한다. 이 기기에만 저장한다.
class TextSize {
  TextSize._();

  static const _key = 'billy_text_scale';

  /// 고를 수 있는 단계(이름, 배수).
  static const steps = [('보통', 1.0), ('크게', 1.15), ('아주 크게', 1.3)];

  static final scale = ValueNotifier<double>(1.0);

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getDouble(_key);
      if (v != null && steps.any((s) => s.$2 == v)) scale.value = v;
    } catch (_) {
      // 저장소를 못 읽어도 기본 크기로 연다
    }
  }

  static Future<void> set(double v) async {
    scale.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(_key, v);
    } catch (_) {}
  }

  /// 앱 전체에 글자 배수를 건다(MaterialApp.builder).
  static Widget apply(BuildContext context, Widget? child) => ValueListenableBuilder<double>(
        valueListenable: scale,
        builder: (context, s, _) {
          final mq = MediaQuery.of(context);
          if (s == 1.0) return child ?? const SizedBox.shrink();
          final system = mq.textScaler.scale(16) / 16;
          return MediaQuery(data: mq.copyWith(textScaler: TextScaler.linear(system * s)), child: child ?? const SizedBox.shrink());
        },
      );
}
