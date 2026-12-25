import 'package:flutter/material.dart';
import '../../models/read_draft.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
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
  final _open = <String>{};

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
                _PhotoStrip(photos),
                const SizedBox(height: BillySpace.md),
                for (final n in d.notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
                    child: Text(keepAll(n), style: BillyText.body.copyWith(color: BillyColors.warning)),
                  ),
                for (final v in d.toCheck) _ValueRow(v, highlight: true),
                if (check > 0) const SizedBox(height: BillySpace.lg),
                for (final (name, all) in d.groups)
                  if (all.where((v) => !d.toCheck.contains(v)).toList() case final ok when ok.isNotEmpty) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.check_circle_rounded, color: BillyColors.success),
                      horizontalTitleGap: BillySpace.md,
                      minLeadingWidth: 0,
                      title: Text('$name ${ok.length}개'),
                      trailing: Icon(_open.contains(name) ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                      onTap: () => setState(() => _open.contains(name) ? _open.remove(name) : _open.add(name)),
                    ),
                    if (_open.contains(name)) for (final v in ok) _ValueRow(v, short: true),
                  ],
                if (d.unchecked.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: BillySpace.md),
                    child: Text(keepAll('사진에 내역이 안 보여 맞는지 계산해 보지 못했습니다: ${d.unchecked.join(', ')}'),
                        style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                  ),
                const SizedBox(height: BillySpace.sm),
                Wrap(spacing: BillySpace.sm, children: [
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

/// 올린 사진 — 숫자와 견줘 보게 결과 위에 늘 있다. 누르면 크게.
class _PhotoStrip extends StatelessWidget {
  final List<String> photos;
  const _PhotoStrip(this.photos);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 88,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, _) => const SizedBox(width: BillySpace.sm),
          itemBuilder: (context, i) => Semantics(
            button: true,
            label: '사진 ${i + 1} 크게 보기',
            child: Material(
              color: BillyColors.surfaceAlt,
              borderRadius: BorderRadius.circular(BillyRadius.sm),
              clipBehavior: Clip.antiAlias,
              child: Ink.image(
                image: NetworkImage(photos[i]),
                width: 88,
                height: 88,
                fit: BoxFit.cover,
                onImageError: (_, _) {}, // 못 열면 회색 칸으로 둔다
                child: InkWell(onTap: () => showPhotos(context, photos, at: i)),
              ),
            ),
          ),
        ),
      );
}

/// 이름 · 숫자 한 줄. 숫자를 누르면 바로 고친다.
class _ValueRow extends StatelessWidget {
  final DraftValue value;
  final bool highlight;
  final bool short; // 묶음 제목 아래라 '전기'·'수도'를 되풀이하지 않는다
  const _ValueRow(this.value, {this.highlight = false, this.short = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: value.ctl,
          builder: (context, _, field) {
            final remarks = value.remarks;
            final usage = value.usage;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(short ? value.label.replaceFirst(RegExp(r' (전기|수도)$'), '') : value.label, style: BillyText.body),
                    if (usage != null)
                      Text(keepAll('사용량 ${num2(usage)}${(value.lastUsage ?? 0) > 0 ? ' (지난달 ${num2(value.lastUsage)})' : ''}'),
                          style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                  ]),
                ),
                const SizedBox(width: BillySpace.md),
                SizedBox(width: 156, child: field),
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
void showPhotos(BuildContext context, List<String> urls, {int at = 0}) => showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: BillyColors.photoBackdrop,
        child: Stack(children: [
          PageView(controller: PageController(initialPage: at), children: [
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
