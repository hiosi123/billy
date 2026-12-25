import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../services/auth_service.dart';
import '../screens/auth/login_screen.dart';
import '../screens/buildings/buildings_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/ledger/ledger_screen.dart';
import '../screens/ledger/unit_screen.dart';
import '../screens/settle/settle_screen.dart';
import '../screens/units/units_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/settings/plan_editor_screen.dart';
import '../screens/settings/statement_settings_screen.dart';
import '../screens/settings/building_info_screen.dart';
import '../screens/settings/account_screen.dart';
import '../widgets/common.dart' show ModalWatch;
import '../widgets/ui.dart' show confirmAction;
import 'shell.dart';

/// 주소 체계 — 새로고침·뒤로가기·링크가 그대로 동작한다.
///   /login · / (건물 목록) · /b/:bid?m=YYYYMM (첫 화면)
///   그 위에 쌓이는 화면: settle/:month?step=electricity|water|invoice · unit/:no?m= · ledger · settings(/units|/plan|/statement|/building|/account)
final authState = ValueNotifier<bool>(AuthService.isLoggedIn);

/// 로그아웃 — 토큰·건물 상태를 지우고 로그인 화면으로(설정·내 계정 공용).
Future<void> signOut(BuildContext context) async {
  await AuthService.clear();
  if (!context.mounted) return;
  context.read<AppProvider>().clear();
  BuildingsScreen.autoOpened = false; // 다시 로그인하면 건물이 하나일 때 바로 들어가게
  authState.value = false;
  context.go('/login');
}

final router = GoRouter(
  initialLocation: '/',
  refreshListenable: authState,
  // 예전 주소(#/home 등 북마크)나 없는 주소는 건물 목록으로 — 기본 영어 'Page Not Found' 화면을 띄우지 않는다.
  onException: (_, __, router) => router.go('/'),
  observers: [ModalWatch.instance],
  redirect: (context, state) {
    final loggedIn = AuthService.isLoggedIn;
    final atLogin = state.matchedLocation == '/login';
    if (!loggedIn && !atLogin) return '/login';
    if (loggedIn && atLogin) return '/';
    return null;
  },
  routes: [
    GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
    GoRoute(path: '/', builder: (_, __) => const BuildingsScreen()),
    // 예전 주소
    GoRoute(path: '/b/:bid/home', redirect: (_, s) => '/b/${s.pathParameters['bid']}${s.uri.hasQuery ? '?${s.uri.query}' : ''}'),
    GoRoute(path: '/b/:bid/units', redirect: (_, s) => '/b/${s.pathParameters['bid']}/settings/units'),
    ShellRoute(
      builder: (context, state, child) => BuildingShell(buildingId: int.tryParse(state.pathParameters['bid'] ?? '') ?? 0, child: child),
      routes: [
        GoRoute(
          path: '/b/:bid',
          builder: (_, s) => HomeScreen(
            month: s.uri.queryParameters['m'] ?? s.pathParameters['month'],
            active: s.uri.path == s.matchedLocation,
            review: s.uri.queryParameters['view'] == 'review',
          ),
          // 안쪽 화면은 첫 화면 위에 쌓는다 — 안드로이드 뒤로 키가 앱을 끄지 않고 돌아가게
          routes: [
            GoRoute(
              path: 'settle/:month',
              // 금액·명세서는 이제 첫 화면에 있다
              redirect: (_, s) => const {'review', 'statements'}.contains(s.uri.queryParameters['step'])
                  ? '/b/${s.pathParameters['bid']}?m=${s.pathParameters['month']}'
                  : null,
              // 뒤로가기로 나갈 때도 저장 안 한 숫자를 묻는다(검침 ↔ 고지서 이동은 SettleScreen 이 묻는다)
              onExit: (context, _) => confirmLeaveSettle(context),
              builder: (_, s) => SettleScreen(month: s.pathParameters['month']!, step: s.uri.queryParameters['step']),
            ),
            GoRoute(path: 'ledger', builder: (_, _) => const LedgerScreen()),
            GoRoute(
              path: 'unit/:no',
              builder: (_, s) => UnitScreen(unitNumber: int.tryParse(s.pathParameters['no']!) ?? 0, month: s.uri.queryParameters['m']),
            ),
            GoRoute(
              path: 'settings',
              builder: (_, _) => const SettingsScreen(),
              routes: [
                GoRoute(path: 'units', builder: (_, _) => const UnitsScreen()),
                GoRoute(
                  path: 'plan',
                  // 세션이 끝나 로그인으로 보낼 때는 묻지 않는다
                  onExit: (context, _) async =>
                      !AuthService.isLoggedIn ||
                      !planEditorDirty.value ||
                      await confirmAction(context, title: '저장하지 않은 변경이 있습니다', message: '이 화면을 나가면 고친 내용은 사라집니다.', ok: '나가기'),
                  builder: (_, _) => const PlanEditorScreen(),
                ),
                GoRoute(path: 'statement', builder: (_, _) => const StatementSettingsScreen()),
                GoRoute(path: 'building', builder: (_, _) => const BuildingInfoScreen()),
                GoRoute(path: 'account', builder: (_, _) => const AccountScreen()),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);
