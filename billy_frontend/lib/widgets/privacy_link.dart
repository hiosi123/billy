import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// 스토어 등록 정보에 적는 주소와 같아야 한다(play_store/store_listing.md).
const privacyUrl = 'https://billy-building.up.railway.app/privacy.html';

/// 개인정보처리방침 링크 — 구글 플레이는 앱 안에서도 방침을 볼 수 있기를 요구한다.
class PrivacyLink extends StatelessWidget {
  const PrivacyLink({super.key});

  Future<void> _open(BuildContext context) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && context.mounted) showSnack(context, '열지 못했습니다. 브라우저에서 $privacyUrl 을 열어 주세요', error: true);
  }

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => _open(context),
        style: TextButton.styleFrom(foregroundColor: BillyColors.textSecondary),
        child: const Text('개인정보처리방침'),
      );
}
