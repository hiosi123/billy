import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/read_request.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/image_pick.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// 사진 아무거나 올리기 — 고지서·손글씨 검침표·계량기를 섞어 올리면 종류를 알아서 읽어 온다.
/// 읽은 값은 '칸에 채우기'를 눌러야 들어가고, 저장은 사람이 확인한 뒤 원래 버튼으로 한다.
/// 읽는 작업이 준비되지 않은 서버에서는 아무것도 보이지 않는다.
class PhotoReadCard extends StatefulWidget {
  final String month;

  /// 이 단계에서 채울 칸 수(0 이면 채우기 버튼 대신 안내만).
  final int Function(ReadRequest) countFor;
  final void Function(ReadRequest) onFill;

  /// 이 단계에 채울 것이 없을 때 — 어디로 가야 하는지.
  final String elsewhere;

  const PhotoReadCard({super.key, required this.month, required this.countFor, required this.onFill, required this.elsewhere});

  @override
  State<PhotoReadCard> createState() => _PhotoReadCardState();
}

class _PhotoReadCardState extends State<PhotoReadCard> {
  static const _poll = Duration(seconds: 10);
  static const _shown = 3; // 옛 요청은 접어 둔다
  static const _maxPhotos = 20;
  bool _enabled = false;
  List<ReadRequest> _requests = [];
  Timer? _timer;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant PhotoReadCard old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) {
      _requests = [];
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    _timer?.cancel();
    final p = context.read<AppProvider>();
    final seq = ++_seq;
    try {
      final r = await p.api.getReadRequests(p.buildingId!, widget.month);
      if (!mounted || seq != _seq) return;
      setState(() {
        _enabled = r.enabled;
        _requests = r.requests;
      });
    } catch (_) {
      // 곁다리 기능이라 화면을 막지 않는다. 기다리던 요청이 있으면 다음 차례에 다시 묻는다.
      if (!mounted || seq != _seq) return;
    }
    if (_requests.any((r) => r.waiting)) _timer = Timer(_poll, _load);
  }

  Future<void> _upload() async {
    final List<({String data, String media})> images;
    try {
      images = await pickImagesBase64(maxWidth: 2400);
    } catch (_) {
      if (mounted) showSnack(context, '사진을 가져오지 못했습니다. 사진 권한을 확인해 주세요', error: true);
      return;
    }
    if (images.isEmpty || !mounted) return;
    if (images.length > _maxPhotos) {
      showSnack(context, '한 번에 $_maxPhotos장까지 올릴 수 있습니다', error: true);
      return;
    }
    final p = context.read<AppProvider>();
    final month = widget.month; // 올리는 사이 달을 옮겨도 고른 달로 부탁한다
    final buildingId = p.buildingId!;
    try {
      final urls = await Future.wait([for (final i in images) p.api.uploadImage('bill', i.media, base64Decode(i.data))]);
      await p.api.createReadRequest(buildingId, month, urls);
      if (!mounted) return;
      showSnack(context, '사진 ${images.length}장을 올렸습니다. 다 읽으면 여기에 나타납니다');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: BillySpace.md),
      child: BillyCard(
        color: BillyColors.primarySoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('사진으로 채우기', style: BillyText.captionStrong.copyWith(color: BillyColors.primaryDark)),
            const SizedBox(height: 2),
            Text(keepAll('고지서, 손글씨 검침표, 계량기 사진을 섞어 올려도 됩니다. 읽는 데 몇 분 걸립니다.'),
                style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            const SizedBox(height: BillySpace.md),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(height: 44, child: AsyncButton(label: '사진 올리기', icon: Icons.add_a_photo_rounded, onPressed: _upload)),
            ),
            for (final r in _requests.take(_shown)) ...[
              const SizedBox(height: BillySpace.md),
              _RequestTile(key: ValueKey(r.id), request: r, count: widget.countFor(r), elsewhere: widget.elsewhere, onFill: () => widget.onFill(r)),
            ],
          ],
        ),
      ),
    );
  }
}

class _RequestTile extends StatelessWidget {
  final ReadRequest request;
  final int count;
  final String elsewhere;
  final VoidCallback onFill;
  const _RequestTile({super.key, required this.request, required this.count, required this.elsewhere, required this.onFill});

  @override
  Widget build(BuildContext context) {
    final r = request;
    final at = r.createdAt;
    final when = at == null ? '' : '${at.month}/${at.day} ${at.hour}:${at.minute.toString().padLeft(2, '0')} · ';
    final (state, color) = r.waiting
        ? ('읽는 중', BillyColors.primary)
        : r.done
            ? (r.problems.isEmpty && r.warnings.isEmpty ? ('다 읽음', BillyColors.success) : ('확인 필요', BillyColors.warning))
            : ('못 읽음', BillyColors.error);
    return Container(
      padding: const EdgeInsets.all(BillySpace.md),
      decoration: BoxDecoration(color: BillyColors.surface, borderRadius: BorderRadius.circular(BillyRadius.sm)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('$when사진 ${r.photos.length}장', style: BillyText.captionStrong)),
            BillyBadge(state, color: color),
          ]),
          if (r.status == 'failed') _line(r.error ?? '사진을 읽지 못했습니다', BillyColors.error),
          if (r.done) ...[
            for (final s in r.problems) _line(s, BillyColors.error),
            for (final s in r.warnings) _line(s, BillyColors.textPrimary),
            for (final s in r.leftovers) _line('넣을 곳을 찾지 못한 값: $s', BillyColors.textSecondary),
            const SizedBox(height: BillySpace.sm),
            if (count > 0)
              SizedBox(
                height: 44,
                child: AsyncButton(label: '$count칸에 채우기', icon: Icons.edit_note_rounded, outlined: true, onPressed: () async => onFill()),
              )
            else
              Text(keepAll(elsewhere), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
          ],
        ],
      ),
    );
  }

  Widget _line(String text, Color color) => Padding(
        padding: const EdgeInsets.only(top: BillySpace.xs),
        child: Text(keepAll(text), style: BillyText.caption.copyWith(color: color)),
      );
}
