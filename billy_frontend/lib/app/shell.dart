import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

/// 건물 화면 틀 — 주소의 건물을 열고, 여는 동안·실패했을 때의 화면을 맡는다.
class BuildingShell extends StatefulWidget {
  final int buildingId;
  final Widget child;
  const BuildingShell({super.key, required this.buildingId, required this.child});

  @override
  State<BuildingShell> createState() => _BuildingShellState();
}

class _BuildingShellState extends State<BuildingShell> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant BuildingShell old) {
    super.didUpdateWidget(old);
    if (old.buildingId != widget.buildingId) _open();
  }

  void _open() => WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AppProvider>().openBuilding(widget.buildingId));

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppProvider>();
    final ready = p.building?.buildingId == widget.buildingId && !p.loadingBuilding;
    // 불러오는 중·실패 화면에도 건물 목록으로 나가는 길을 둔다(예전엔 '다시 시도'만 있는 막다른 화면이었다)
    final toList = IconButton(tooltip: '건물 목록', onPressed: () => context.go('/?list'), icon: const Icon(Icons.arrow_back_rounded));
    if (p.buildingError != null && !p.loadingBuilding) {
      return Scaffold(
        appBar: AppBar(leading: toList, title: const Text('건물')),
        body: ListView(
          padding: const EdgeInsets.all(BillySpace.lg),
          children: [
            ErrorBanner(message: '건물을 불러오지 못했습니다: ${errorText(p.buildingError!)}', onRetry: () => p.openBuilding(widget.buildingId, force: true)),
            const SizedBox(height: BillySpace.md),
            Center(child: OutlinedButton.icon(onPressed: () => context.go('/?list'), icon: const Icon(Icons.apartment_rounded), label: const Text('건물 목록으로'))),
          ],
        ),
      );
    }
    if (!ready) return Scaffold(appBar: AppBar(leading: toList), body: const LoadingView());
    return widget.child;
  }
}

/// 넓은 창에서 위 줄을 내용 폭에 맞춘다 — 이름과 단추가 창 양 끝으로 흩어지지 않게.
PreferredSizeWidget _fit(BuildContext context, double content, AppBar bar) {
  final side = sidePadding(context, content);
  return side <= BillySpace.gutter
      ? bar
      : PreferredSize(
          preferredSize: bar.preferredSize,
          // 단추 안쪽 여백만큼 밖으로 내어 글자가 내용과 나란하게
          child: ColoredBox(color: BillyColors.surface, child: Padding(padding: EdgeInsets.symmetric(horizontal: side - BillySpace.gutter), child: bar)),
        );
}

/// 첫 화면 위 줄 — 건물 이름(누르면 건물 목록)과 동작만.
PreferredSizeWidget homeAppBar(BuildContext context, {List<Widget>? actions}) => _fit(
      context,
      BillySpace.wideContent,
      AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: BillySpace.md,
        title: TextButton(
          onPressed: () => context.go('/?list'),
          style: TextButton.styleFrom(foregroundColor: BillyColors.textPrimary, padding: const EdgeInsets.symmetric(horizontal: BillySpace.sm)),
          child: Text(context.watch<AppProvider>().building?.buildingName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        actions: [...?actions, const SizedBox(width: BillySpace.xs)],
      ),
    );

/// 안쪽 화면 위 줄 — 뒤로 단추와 제목. [back] 은 주소로 바로 들어와 돌아갈 화면이 없을 때 갈 곳, [content] 는 아래 내용의 폭.
PreferredSizeWidget buildingAppBar(BuildContext context, String title, {List<Widget>? actions, required String back, double content = BillySpace.maxContent}) => _fit(
      context,
      content,
      AppBar(
        // 첫 화면 위에 쌓여 있다 — 꺼내서 돌아간다(새 주소로 가면 브라우저 뒤로가 다시 안쪽으로 돌아왔다)
        leading: IconButton(tooltip: '뒤로', onPressed: () => context.canPop() ? context.pop() : context.go(back), icon: const Icon(Icons.arrow_back_rounded)),
        titleSpacing: 0,
        title: Text(title, style: BillyText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
    );
