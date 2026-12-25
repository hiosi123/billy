import 'package:flutter/material.dart';
import '../../models/read_draft.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';

/// 결과 — 의심되는 칸만 펼쳐 보이고 나머지는 접어 둔다. 저장은 이 단추를 눌러야만 된다.
class ReadResultView extends StatefulWidget {
  final ReadDraft draft;
  final Future<void> Function() onSave;
  final VoidCallback onAddPhotos;
  final VoidCallback onDrop;
  const ReadResultView({super.key, required this.draft, required this.onSave, required this.onAddPhotos, required this.onDrop});

  @override
  State<ReadResultView> createState() => _ReadResultViewState();
}

class _ReadResultViewState extends State<ReadResultView> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final photos = [for (final r in d.requests) ...r.photos];
    final check = d.toCheck.length + d.notes.length;
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.xl, BillySpace.gutter, BillySpace.xl),
          children: [
            ContentWidth(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(keepAll(check == 0 ? '다 읽었습니다' : '$check곳만 확인해 주세요'), style: BillyText.display),
                const SizedBox(height: BillySpace.xs),
                Text(keepAll('사진 ${photos.length}장에서 숫자 ${d.values.where((v) => v.read != null).length}개를 읽었습니다.'),
                    style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
                const SizedBox(height: BillySpace.lg),
                for (final n in d.notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
                    child: Text(keepAll(n), style: BillyText.body.copyWith(color: BillyColors.warning)),
                  ),
                for (final v in d.toCheck) _ValueRow(v, highlight: true),
                if (d.rest.isNotEmpty) ...[
                  if (check > 0) const SizedBox(height: BillySpace.sm),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(check == 0 ? '읽은 숫자 ${d.rest.length}개' : '나머지 ${d.rest.length}개'),
                    trailing: Icon(_all ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                    onTap: () => setState(() => _all = !_all),
                  ),
                  if (_all) for (final v in d.rest) _ValueRow(v),
                ],
                const SizedBox(height: BillySpace.sm),
                Wrap(spacing: BillySpace.sm, children: [
                  TextButton(onPressed: () => showPhotos(context, photos), child: const Text('사진 보기')),
                  TextButton(onPressed: widget.onAddPhotos, child: const Text('사진 더 올리기')),
                  TextButton(
                      onPressed: widget.onDrop, style: TextButton.styleFrom(foregroundColor: BillyColors.textSecondary), child: const Text('지우기')),
                ]),
              ]),
            ),
          ],
        ),
      ),
      BottomAction(label: '확인하고 저장', onPressed: widget.onSave),
    ]);
  }
}

/// 이름 · 숫자 한 줄. 숫자를 누르면 바로 고친다.
class _ValueRow extends StatelessWidget {
  final DraftValue value;
  final bool highlight;
  const _ValueRow(this.value, {this.highlight = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: value.ctl,
          builder: (context, _, field) {
            final remarks = value.remarks;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(value.label, style: BillyText.body)),
                const SizedBox(width: BillySpace.md),
                SizedBox(width: 168, child: field),
              ]),
              if (remarks.isNotEmpty)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: BillySpace.xs),
                      child: Text(keepAll(remarks.join('\n')), style: BillyText.caption.copyWith(color: BillyColors.warning)),
                    ),
                  ),
                  if (value.photoUrl != null) TextButton(onPressed: () => showPhotos(context, [value.photoUrl!]), child: const Text('사진')),
                ]),
            ]);
          },
          child: TextField(
            controller: value.ctl,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            style: BillyText.money(17),
            decoration: InputDecoration(
              isDense: true,
              suffixText: value.unit,
              filled: highlight,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              enabledBorder: highlight ? null : InputBorder.none,
            ),
          ),
        ),
      );
}

/// 사진 크게 보기 — 여러 장이면 옆으로 넘긴다.
void showPhotos(BuildContext context, List<String> urls) => showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: BillyColors.photoBackdrop,
        child: Stack(children: [
          PageView(children: [
            for (final u in urls)
              InteractiveViewer(
                maxScale: 6,
                child: Center(
                  child: Image.network(u,
                      errorBuilder: (_, _, _) => Text('사진을 열지 못했습니다', style: BillyText.body.copyWith(color: BillyColors.onDark))),
                ),
              ),
          ]),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(tooltip: '닫기', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: BillyColors.onDark)),
            ),
          ),
        ]),
      ),
    );
