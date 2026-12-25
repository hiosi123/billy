import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import '../widgets/privacy_link.dart';
import '../widgets/ui.dart';

/// 사진을 외부 AI 로 보내기 전에 한 번 알리고 허락받는다(앱스토어 심사 지침 5.1.2(i)).
/// 허락은 이 기기에 계정마다 남긴다. 거절하면 남기지 않아 다음에 다시 묻는다.
Future<bool> ensurePhotoConsent(BuildContext context) async {
  final key = 'billy_photo_ai_consent_${AuthService.currentUser?.userId ?? 0}';
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) ?? false) return true;
  } catch (_) {
    // 저장소를 못 읽으면 매번 묻는다
  }
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialog) => AlertDialog(
      title: const Text('사진을 AI로 보내 숫자를 읽습니다'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(keepAll('올린 사진과 같은 건물의 지난 고지서 사진, 계량기 이름, 호실 번호, 지난 검침값이 미국 회사 Anthropic의 AI(Claude)로 전달됩니다. '
              '고지서에 적힌 이름이나 주소가 함께 보일 수 있습니다.')),
          const SizedBox(height: 12),
          Text(keepAll('동의하지 않아도 숫자를 직접 넣어 쓸 수 있습니다.')),
          const PrivacyLink(),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('동의 안 함')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('동의하고 계속')),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await prefs?.setBool(key, true);
  } catch (_) {}
  return true;
}
