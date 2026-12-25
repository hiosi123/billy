import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/router.dart';
import '../../app/shell.dart';
import '../../app/text_size.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/privacy_link.dart';
import '../../widgets/ui.dart';

/// 설정 — 처음 한 번 맞춰 두면 매달 볼 일이 없는 것들.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _build = String.fromEnvironment('BUILD_NUMBER');

  @override
  Widget build(BuildContext context) {
    final bid = context.watch<AppProvider>().buildingId;
    Widget tile(String title, String path) => ListTile(
          title: Text(title),
          trailing: const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
          onTap: () => context.go('/b/$bid/settings/$path'),
        );
    return Scaffold(
      appBar: buildingAppBar(context, '설정', back: '/b/$bid'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.lg, BillySpace.gutter, BillySpace.xxxl),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BillyCard(
                  padding: const EdgeInsets.symmetric(vertical: BillySpace.xs),
                  child: Column(children: [
                    tile('호실', 'units'),
                    tile('관리비 항목', 'plan'),
                    tile('명세서', 'statement'),
                    tile('건물 정보', 'building'),
                    tile('내 계정', 'account'),
                  ]),
                ),
                const SizedBox(height: BillySpace.xxl),
                Text('글자 크기', style: BillyText.bodyStrong),
                const SizedBox(height: BillySpace.sm),
                const _TextSizePicker(),
                const SizedBox(height: BillySpace.xxl),
                TextButton(
                  onPressed: () => signOut(context),
                  style: TextButton.styleFrom(foregroundColor: BillyColors.textSecondary),
                  child: const Text('로그아웃'),
                ),
                const PrivacyLink(),
                Center(child: Text('Billy${_build.isEmpty ? '' : ' · 빌드 $_build'}', style: BillyText.caption.copyWith(color: BillyColors.textHint))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 글자 크기 — 이 기기에서 앱 글자를 더 키운다(눈이 편하게).
class _TextSizePicker extends StatelessWidget {
  const _TextSizePicker();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: TextSize.scale,
        builder: (context, s, _) => SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [for (final (name, v) in TextSize.steps) ButtonSegment(value: v, label: Text(name))],
          selected: {s},
          onSelectionChanged: (v) => TextSize.set(v.first),
        ),
      );
}
