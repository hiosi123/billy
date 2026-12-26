import 'package:flutter/material.dart';
import '../../models/read_draft.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../utils/meter_check.dart';
import '../../widgets/common.dart' show AsyncButton;
import '../../widgets/photo_crop.dart';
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
    final wide = isWide(context);
    // 한 장뿐이면 옆에 이미 크게 떠 있다
    final show = wide && photos.length == 1 ? null : _show;
    return SplitPage(
      // 넓은 창에서는 사진을 크게 띄워 두고 숫자와 나란히 견준다
      leadWidth: 520,
      label: '확인하고 저장',
      actionInBody: true,
      onPressed: widget.onSave,
      lead: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(keepAll(check == 0 ? '다 읽었습니다' : '$check곳만 확인해 주세요'), style: BillyText.display),
        const SizedBox(height: BillySpace.xs),
        Text(keepAll('사진 ${photos.length}장에서 숫자 ${d.values.where((v) => v.read != null).length}개를 읽었습니다.'),
            style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
        const SizedBox(height: BillySpace.lg),
        if (wide && photos.isNotEmpty) ...[
          _BigPhoto(photos[_photo.clamp(0, photos.length - 1)], onOpen: () => showPhotos(context, photos, at: _photo)),
          const SizedBox(height: BillySpace.sm),
        ],
        if (!wide || photos.length > 1) _PhotoStrip(photos, onTap: wide ? (i) => setState(() => _photo = i) : null),
        const SizedBox(height: BillySpace.md),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final n in d.notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
            child: Text(keepAll(n), style: BillyText.body.copyWith(color: BillyColors.warning)),
          ),
        for (final v in d.toCheck) _ValueRow(v, highlight: true, onPhoto: show),
        // 넓은 창의 저장 단추 — 숫자를 다 본 눈길이 멈추는 곳
        if (wide) ...[
          const SizedBox(height: BillySpace.lg),
          AsyncButton(label: '확인하고 저장', onPressed: widget.onSave),
        ],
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
            if (_open.contains(name)) for (final v in ok) _ValueRow(v, short: true, onPhoto: show),
          ],
        for (final t in [
          if (d.ignored.isNotEmpty) '빌리에 없는 계량기라 저장하지 않습니다: ${d.ignored.join(', ')}',
          if (d.unchecked.isNotEmpty) '사진에 내역이 안 보여 맞는지 계산해 보지 못했습니다: ${d.unchecked.join(', ')}',
        ])
          Padding(
            padding: const EdgeInsets.only(top: BillySpace.md),
            child: Text(keepAll(t), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
          ),
        const SizedBox(height: BillySpace.sm),
        Wrap(spacing: BillySpace.sm, children: [
          TextButton(onPressed: widget.onAddPhotos, child: const Text('사진 더 올리기')),
          TextButton(onPressed: widget.onDrop, style: TextButton.styleFrom(foregroundColor: BillyColors.textSecondary), child: const Text('지우기')),
        ]),
      ]),
    );
  }

  int _photo = 0; // 넓은 창에서 크게 띄운 사진

  /// 값 옆 '사진' — 넓은 창이면 옆의 큰 사진을 바꾸고, 폰이면 크게 연다.
  void _show(String url) {
    final at = [for (final r in widget.draft.requests) ...r.photos].indexOf(url);
    isWide(context) && at >= 0 ? setState(() => _photo = at) : showPhotos(context, [url]);
  }
}

/// 넓은 창의 큰 사진 — 끌고 굴려 작은 글씨를 키워 본다.
class _BigPhoto extends StatelessWidget {
  final String url;
  final VoidCallback onOpen;
  const _BigPhoto(this.url, {required this.onOpen});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(BillyRadius.md),
        child: Container(
          height: (MediaQuery.sizeOf(context).height * 0.5).clamp(240.0, 640.0),
          color: BillyColors.surfaceAlt,
          child: Stack(fit: StackFit.expand, children: [
            InteractiveViewer(
              key: ValueKey(url),
              maxScale: 6,
              child: Image.network(url,
                  fit: BoxFit.contain, errorBuilder: (_, _, _) => Center(child: Text('사진을 열지 못했습니다', style: BillyText.body))),
            ),
            Align(
              alignment: Alignment.topRight,
              child: IconButton.filled(
                tooltip: '크게 보기',
                onPressed: onOpen,
                style: IconButton.styleFrom(backgroundColor: BillyColors.surface, foregroundColor: BillyColors.textPrimary),
                icon: const Icon(Icons.open_in_full_rounded, size: 20),
              ),
            ),
          ]),
        ),
      );
}

/// 올린 사진 — 숫자와 견줘 보게 결과 위에 늘 있다. 누르면 크게.
class _PhotoStrip extends StatelessWidget {
  final List<String> photos;
  final void Function(int)? onTap; // 없으면 크게 연다
  const _PhotoStrip(this.photos, {this.onTap});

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
                child: InkWell(onTap: () => onTap == null ? showPhotos(context, photos, at: i) : onTap!(i)),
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
  final void Function(String url)? onPhoto;
  const _ValueRow(this.value, {this.highlight = false, this.short = false, required this.onPhoto});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: value.ctl,
          builder: (context, _, field) {
            final remarks = value.remarks;
            final usage = value.usage;
            final fix = value.doubtful ? suggestReadingFix(value.value, value.last) : null;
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
                // 큰 글씨에서도 45,469.7 이 잘리지 않게 글씨와 함께 넓힌다
                SizedBox(width: MediaQuery.textScalerOf(context).scale(value.meter ? 132 : 168), child: field),
              ]),
              if (highlight && value.box != null && value.photoUrl != null)
                Padding(
                  padding: const EdgeInsets.only(top: BillySpace.sm),
                  child: PhotoCrop(url: value.photoUrl!, box: value.box!, label: '${value.label} 사진 크게 보기', onTap: () => showPhotos(context, [value.photoUrl!])),
                ),
              if (fix != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: BillySpace.sm),
                    child: OutlinedButton(onPressed: () => value.ctl.text = num2(fix), child: Text('${num2(fix)}(으)로 고치기')),
                  ),
                ),
              if (remarks.isNotEmpty)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: BillySpace.xs),
                      child: Text(keepAll(remarks.join('\n')), style: BillyText.caption.copyWith(color: BillyColors.warning)),
                    ),
                  ),
                  if (value.photoUrl != null && onPhoto != null && !(highlight && value.box != null)) TextButton(onPressed: () => onPhoto!(value.photoUrl!), child: const Text('사진')),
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
              suffixText: value.meter ? null : value.unit, // 지침은 이름에 전기·수도가 있다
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
