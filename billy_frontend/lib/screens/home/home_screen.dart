import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/shell.dart';
import '../../models/read_draft.dart';
import '../../models/read_request.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/image_pick.dart';
import '../../utils/read_handled.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'read_result.dart';
import 'review_view.dart';
import 'statements_view.dart';

/// 첫 화면 — 한 달에 할 일을 하나씩만 보인다: 사진 올리기 → 처리 중 → 결과 → 금액 확정 → 명세서.
/// 무엇을 보일지는 그달 상태로 정한다. 사용자가 단계를 고르지 않는다.
class HomeScreen extends StatefulWidget {
  final String? month;

  /// 이 화면이 맨 위인가. 직접 입력·설정에서 돌아오면 다시 불러온다.
  final bool active;

  /// 직접 입력을 마치고 왔다 — 확정한 달이어도 고친 값으로 다시 계산한 금액을 보인다.
  final bool review;
  const HomeScreen({super.key, this.month, required this.active, this.review = false});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _View { upload, processing, result, review, statements }

class _HomeScreenState extends State<HomeScreen> {
  static const _poll = Duration(seconds: 10);
  static const _slow = Duration(minutes: 5);
  static const _maxPhotos = 20;

  late String _month;
  bool _loading = true;
  Object? _error;
  MonthStatus? _status;
  PreviewV2? _preview;
  LedgerV2? _ledger; // 지난 달까지의 미납
  bool _canRead = false; // 사진 읽는 작업이 준비된 서버인가
  List<ReadRequest> _requests = [];
  Set<int> _handled = {}; // 이 기기에서 이미 처리한 요청
  ReadDraft? _draft;
  int _uploading = 0; // 올리는 중인 사진 수
  bool _forceReview = false; // 확정한 달을 고친 값으로 다시 계산한다
  Timer? _timer;
  int _seq = 0;
  int _visit = 0; // 돌아올 때마다 올려 금액·명세서를 새로 불러온다

  @override
  void initState() {
    super.initState();
    _month = _pickMonth();
    _forceReview = widget.review;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant HomeScreen old) {
    super.didUpdateWidget(old);
    if (!widget.active) {
      _timer?.cancel();
      return;
    }
    final month = _pickMonth();
    if (month != _month) {
      _month = month;
      _reset();
    } else if (old.active) {
      return;
    }
    _visit++;
    _forceReview = widget.review;
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _draft?.dispose();
    super.dispose();
  }

  String _pickMonth() {
    final m = widget.month;
    return m != null && RegExp(r'^\d{4}(0[1-9]|1[0-2])$').hasMatch(m) ? m : context.read<AppProvider>().workingMonth;
  }

  void _reset() {
    _loading = true;
    _error = null;
    _status = null;
    _preview = null;
    _requests = [];
    _forceReview = false;
    _setDraft(null);
  }

  void _setDraft(ReadDraft? d) {
    final old = _draft;
    _draft = d;
    // 이 프레임에 아직 붙어 있는 입력칸이 있어 다음 프레임에 버린다
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _goMonth(String m) {
    final p = context.read<AppProvider>();
    context.go('/b/${p.buildingId}?m=$m');
  }

  Future<void> _load() async {
    if (!mounted) return;
    _timer?.cancel();
    final p = context.read<AppProvider>();
    final bid = p.buildingId;
    if (bid == null) return;
    final seq = ++_seq;
    final month = _month;
    // 안쪽 화면에서 돌아올 때 주소에 달이 없어도 보던 달로 돌아오게
    if (p.workingMonth != month) p.setWorkingMonth(month);
    try {
      final (overview, preview, reads, handled, ledger) = await (
        p.api.getOverview(bid, count: 1, until: month),
        p.api.previewMonth(bid, month),
        // 읽기 기능이 아직 없는 서버여도 직접 입력은 된다
        p.api.getReadRequests(bid, month).then<({bool enabled, List<ReadRequest> requests})?>((r) => r).catchError((_) => null),
        ReadHandled.load(),
        // 장부를 못 불러와도 이번 달 일은 된다
        p.api.getLedger(bid).then<LedgerV2?>((r) => r).catchError((_) => null),
      ).wait;
      final status = overview.months.firstOrNull;
      final requests = reads?.requests ?? _requests;
      final issuedAt = DateTime.tryParse(status?.statements?.issuedAt ?? '');
      final pending = [
        for (final r in requests.reversed)
          if (r.done && !handled.contains(r.id) && (issuedAt == null || (r.createdAt?.isAfter(issuedAt) ?? true))) r,
      ];
      final same = _draft != null && [for (final r in _draft!.requests) r.id].join(',') == [for (final r in pending) r.id].join(',');
      ReadDraft? draft = same ? _draft : null;
      if (!same && pending.isNotEmpty) {
        final (inputs, bills, lastBills) = await (
          p.api.getMonthInputs(bid, month),
          p.api.getBillsByCondition(month: month, buildingId: bid),
          p.api.getBillsByCondition(month: MonthStepper.shift(month, -1), buildingId: bid),
        ).wait;
        draft = ReadDraft.from(
            requests: pending, required: preview.required, savedInputs: inputs.values, rooms: p.rooms, bills: bills, lastBills: lastBills);
        if (draft.alreadySaved && draft.notes.isEmpty) {
          draft.dispose();
          draft = null;
        }
      }
      if (!mounted || seq != _seq) {
        if (!same) draft?.dispose();
        return;
      }
      setState(() {
        _status = status;
        _preview = preview;
        _ledger = ledger ?? _ledger;
        _requests = requests;
        _handled = handled;
        if (reads != null) _canRead = reads.enabled;
        if (!identical(draft, _draft)) _setDraft(draft);
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      // 기다리는 동안 한 번 끊긴 것은 다음 차례에 다시 묻는다
      if (_status == null) {
        setState(() {
          _error = e is ParallelWaitError ? _firstError(e) : e;
          _loading = false;
        });
      }
    }
    if (_waiting.isNotEmpty && widget.active) _timer = Timer(_poll, _load);
  }

  static Object _firstError(ParallelWaitError e) {
    final errors = e.errors;
    final list = switch (errors) {
      (final a, final b, final c, final d, final e) => [a, b, c, d, e],
      (final a, final b, final c) => [a, b, c],
      _ => const <Object?>[],
    };
    final first = list.whereType<AsyncError>().firstOrNull;
    return first?.error ?? e;
  }

  // ── 무엇을 보일까 ─────────────────────────────────────────

  List<ReadRequest> get _waiting => [for (final r in _requests) if (r.waiting) r];

  /// 가장 최근 요청을 못 읽었는데 아직 아무 말도 안 한 것 — 확정 전후 화면에서는 이 알림이 없으면 조용히 지나간다.
  ReadRequest? get _failedRead {
    final r = _requests.firstOrNull;
    if (r == null || r.status != 'failed' || _handled.contains(r.id)) return null;
    // 그 뒤에 확정했으면 지난 일이다
    final issuedAt = DateTime.tryParse(_status?.statements?.issuedAt ?? '');
    return issuedAt == null || (r.createdAt?.isAfter(issuedAt) ?? true) ? r : null;
  }

  /// 확정한 명세서의 금액이 지금 저장된 숫자로 계산한 금액과 다르다(확정 뒤에 지침·고지서를 고치고 다시 확정하지 않은 달).
  bool get _stale {
    final pv = _preview;
    if (_status?.statements?.savedSinceIssue != true || pv == null || pv.hasErrors || pv.units.isEmpty) return false;
    final issued = {for (final s in _ledger?.statements ?? const <UnitBill>[]) if (s.month == _month) s.unitNumber: s.due.round()};
    return issued.isNotEmpty && pv.units.any((u) => issued[u.unitNumber] != u.due.round());
  }

  Future<void> _dismiss(ReadRequest r) async {
    await ReadHandled.add([r.id]);
    if (mounted) setState(() => _handled = {..._handled, r.id});
  }

  bool _isSlow(ReadRequest r) => r.createdAt != null && DateTime.now().difference(r.createdAt!) > _slow;

  /// 한 달에 모아야 하는 것 — 사람이 챙길 종이 단위로(칸 이름을 늘어놓지 않는다).
  List<_Paper> get _papers {
    final pv = _preview;
    if (pv == null) return const [];
    String? count(int entered, int total) => entered == 0 ? null : entered >= total ? '$total개 모두' : '$total개 중 $entered개';
    _Paper reading(String name, ReadingSide side, [String? step]) => _Paper(name, side.done, side.entered > 0, count(side.entered, side.total), step: step);
    _Paper? invoice(String name, String prefix, String costKey) {
      final keys = [for (final i in pv.required) if (i.key.startsWith(prefix)) i];
      if (keys.isEmpty) return null;
      final has = [for (final i in keys) if ((i.value ?? 0) > 0) i];
      final cost = has.where((i) => i.key == costKey).firstOrNull;
      return _Paper(name, has.length == keys.length, has.isNotEmpty, cost != null ? wonText(cost.value!) : has.isEmpty ? null : '일부만 있음', step: 'invoice');
    }

    // 지난 기록이 없는 새 계량기는 전기·수도를 나눠 셀 수 없다 — 계량기 수로 본다
    final split = pv.electricity.total + pv.water.total > 0;
    final others = pv.electricity.done && pv.water.done && pv.readingsEntered < pv.readingsTotal;
    return [
      if (pv.readingsTotal == 0)
        const _Paper('계량기 등록', false, false, null, step: 'units')
      else if (!split || others)
        _Paper('검침', pv.readingsEntered >= pv.readingsTotal, pv.readingsEntered > 0, count(pv.readingsEntered, pv.readingsTotal))
      else ...[
        if (pv.electricity.total > 0) reading('전기 검침', pv.electricity),
        if (pv.water.total > 0) reading('수도 검침', pv.water, 'water'),
      ],
      ?invoice('전기 고지서', 'E_', 'E_COST'),
      ?invoice('수도 고지서', 'W_', 'W_TOTAL'),
      for (final i in pv.required)
        if (!i.key.startsWith('E_') && !i.key.startsWith('W_'))
          _Paper(i.label, (i.value ?? 0) > 0, (i.value ?? 0) > 0, (i.value ?? 0) > 0 ? wonText(i.value!) : null, step: 'invoice'),
    ];
  }

  _View get _view {
    if (_uploading > 0) return _View.processing;
    final settled = _status?.issued == true || _status?.legacyTotal != null || _papers.every((p) => p.done);
    // 오래 답이 없는 요청이, 직접 입력해 끝낸 달을 가로막지 않게 한다
    if (_waiting.any((r) => !settled || !_isSlow(r))) return _View.processing;
    if (_draft != null) return _View.result;
    if (_forceReview && settled) return _View.review;
    if (_status?.issued == true) return _View.statements;
    return settled ? _View.review : _View.upload;
  }

  // ── 하는 일 ───────────────────────────────────────────────

  Future<void> _upload() async {
    final List<({String data, String media})> images;
    try {
      images = await pickImagesBase64(context);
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
    final bid = p.buildingId!;
    final month = _month; // 올리는 사이 달을 옮겨도 고른 달로 부탁한다
    setState(() => _uploading = images.length);
    try {
      final urls = await Future.wait([for (final i in images) p.api.uploadImage('bill', i.media, base64Decode(i.data))]);
      await p.api.createReadRequest(bid, month, urls);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _uploading = 0);
    }
  }

  Future<void> _saveDraft() async {
    final d = _draft!;
    // 빈칸은 '아직 없음'이다 — 저장하지 않고 이번 달 화면에 남은 것으로 보인다
    final bad = [for (final v in d.values) if (!v.blank && v.missing) v.label];
    if (bad.isNotEmpty) {
      showSnack(context, '숫자가 아닌 칸이 있습니다: ${bad.join(', ')}', error: true);
      return;
    }
    final doubtful = [for (final v in d.values) if (v.doubtful) '${v.label} ${v.ctl.text}'];
    if (doubtful.isNotEmpty) {
      final ok = await confirmAction(context,
          title: '이대로 저장할까요?', message: '지난달 지침과 맞지 않는 값이 있습니다. 그대로 저장하면 사용량이 크게 잡힙니다.\n\n${doubtful.join('\n')}', ok: '저장');
      if (!ok || !mounted) return;
    }
    final p = context.read<AppProvider>();
    final bid = p.buildingId!;
    final month = _month;
    try {
      if (d.invoices.isNotEmpty) {
        // 사진은 수도·전기를 함께 덮어쓰므로 이번에 안 올린 쪽은 저장된 것을 그대로 보낸다
        final now = await p.api.getMonthInputs(bid, month);
        await p.api.saveMonthInputs(bid, month, {for (final e in d.invoices.entries) if (!e.value.blank) e.key: e.value.value!},
            waterPhoto: d.waterPhoto ?? now.waterPhoto, elecPhotos: d.electricityPhotos.isEmpty ? now.elecPhotos : d.electricityPhotos);
      }
      final failed = <String>[];
      for (final m in d.meters) {
        final water = m.water?.value, electricity = m.electricity?.value;
        if (water == null && electricity == null) continue;
        try {
          await p.api.insertMeasure({
            'BuildingId': m.room.buildingId,
            'FloorId': m.room.floorId,
            'RoomId': m.room.roomId,
            'WaterMeasure': ?water,
            'ElectricityMeasure': ?electricity,
            'ChargeMonth': month,
            'WaterMeterPhoto': ?m.waterPhoto,
            'ElectricityMeterPhoto': ?m.electricityPhoto,
          });
        } catch (_) {
          failed.add(meterName(m.room));
        }
      }
      if (failed.isNotEmpty) {
        if (mounted) showSnack(context, '저장하지 못한 계량기가 있습니다. 다시 눌러 주세요: ${failed.join(', ')}', error: true);
        return;
      }
      await ReadHandled.add([for (final r in d.requests) r.id]);
      if (mounted) showSnack(context, '저장했습니다');
      if (_status?.issued == true) _forceReview = true; // 확정한 뒤 고친 달은 다시 확정해야 명세서가 바뀐다
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  Future<void> _dropDraft() async {
    final d = _draft!;
    final ok = await confirmAction(context, title: '이 결과를 지울까요?', message: '올린 사진과 읽은 값을 지우고 사진 올리기로 돌아갑니다.', ok: '지우기');
    if (!ok || !mounted) return;
    final p = context.read<AppProvider>();
    final bid = p.buildingId!;
    final month = _month;
    try {
      for (final r in d.requests) {
        await p.api.deleteReadRequest(bid, month, r.id);
        await ReadHandled.add([r.id]);
      }
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
    await _load();
  }

  /// 직접 넣거나 고치는 화면 — [step] 은 이번 달 줄이 가리키는 곳(없으면 검침).
  void _manual([String? step]) {
    final b = '/b/${context.read<AppProvider>().buildingId}';
    context.go(step == 'units' ? '$b/settings/units' : '$b/settle/$_month${step == null ? '' : '?step=$step'}');
  }

  void _openLedger() => context.go('/b/${context.read<AppProvider>().buildingId}/ledger');

  // ── 화면 ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bid = context.watch<AppProvider>().buildingId;
    final ready = !_loading && _error == null;
    final view = ready ? _view : null;
    return Scaffold(
      appBar: homeAppBar(context, actions: [
        TextButton(onPressed: _openLedger, child: const Text('지난 달들')),
        if (view == _View.review || view == _View.statements)
          PopupMenuButton<VoidCallback>(
            tooltip: '더보기',
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              if (_canRead) PopupMenuItem(value: _upload, child: const Text('사진 더 올리기')),
              PopupMenuItem(value: () => _manual(), child: const Text('직접 고치기')),
              if (view == _View.statements) PopupMenuItem(value: () => setState(() => _forceReview = true), child: const Text('다시 계산하기')),
            ],
          ),
        IconButton(tooltip: '설정', onPressed: () => context.go('/b/$bid/settings'), icon: const Icon(Icons.settings_outlined)),
      ]),
      body: Column(children: [
        Align(
          // 넓은 창에서는 왼쪽 요약과 나란히(화살표 단추의 안쪽 여백만큼 밖으로)
          alignment: isWide(context) ? Alignment.centerLeft : Alignment.center,
          child: Padding(
            padding: EdgeInsets.only(left: isWide(context) ? sidePadding(context) - BillySpace.sm : 0),
            child: MonthStepper(month: _month, onChanged: _uploading > 0 ? (_) {} : _goMonth),
          ),
        ),
        if (view == _View.review || view == _View.statements) ...[
          if (_failedRead case final r?)
            _Notice('사진을 읽지 못했습니다. ${r.error ?? ''}', action: '다시 올리기', onAction: () async {
              await _dismiss(r);
              await _upload();
            }, onClose: () => _dismiss(r)),
          if (view == _View.statements && _stale)
            _Notice('확정한 뒤에 숫자가 바뀌었습니다. 다시 확정해야 명세서에 들어갑니다.', action: '다시 계산하기', onAction: () => setState(() => _forceReview = true)),
        ],
        Expanded(
          child: _loading
              ? const LoadingView()
              : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(BillySpace.gutter),
                      child: Align(alignment: Alignment.topCenter, child: ErrorBanner(message: '불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load)))
                  : switch (view!) {
                      _View.upload => _uploadView(),
                      _View.processing => _processingView(),
                      _View.result => ReadResultView(key: ObjectKey(_draft), draft: _draft!, onSave: _saveDraft, onAddPhotos: _upload, onDrop: _dropDraft),
                      _View.review => ReviewView(
                          key: ValueKey('v$_month-$_visit'),
                          month: _month,
                          legacyTotal: _status?.issued == true ? null : _status?.legacyTotal,
                          onIssued: () {
                            _forceReview = false;
                            _load();
                          }),
                      _View.statements => StatementsView(key: ValueKey('s$_month-$_visit'), month: _month),
                    },
        ),
      ]),
    );
  }

  /// 이번 달 — 들어온 것과 남은 것. 줄을 누르면 그 숫자를 보거나 고친다.
  Widget _uploadView() {
    final latest = _requests.firstOrNull;
    final failed = latest?.status == 'failed' ? latest!.error ?? '사진을 읽지 못했습니다' : null;
    final papers = _papers;
    final left = [for (final p in papers) if (!p.done) p];
    final fresh = papers.every((p) => !p.started);
    final owed = (_ledger?.owing ?? const <UnitBill>[]).where((s) => s.month.compareTo(_month) < 0).fold(0.0, (a, s) => a + s.unpaid);
    final title = failed != null
        ? '사진을 다시 올려 주세요'
        : fresh
            ? (_canRead ? '사진을 올리세요' : '숫자를 넣어 주세요')
            : left.length == 1
                ? '${left.first.name}만 남았습니다'
                : '${left.length}가지 남았습니다';
    return SplitPage(
      onRefresh: _load,
      label: _canRead ? '사진 올리기' : '직접 입력하기',
      onPressed: _canRead ? _upload : () async => _manual(left.firstOrNull?.step),
      lead: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(keepAll(title), style: BillyText.display),
        const SizedBox(height: BillySpace.sm),
        Text(keepAll(failed ?? (_canRead ? '들어오는 대로 하나씩 올려도 되고, 모아서 한꺼번에 올려도 됩니다.' : '검침과 고지서 금액을 넣으면 관리비가 계산됩니다.')),
            style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
        if (!isWide(context)) const SizedBox(height: BillySpace.xl),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final p in papers) _PaperRow(p, onTap: () => _manual(p.step)),
        if (owed > 0) ...[
          const SizedBox(height: BillySpace.xxl),
          BillyCard(
            onTap: _openLedger,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('지난 달까지 못 받은 돈', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                  Text(wonText(owed), style: BillyText.money(19)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _processingView() {
    final waiting = _waiting;
    final slow = waiting.isNotEmpty && waiting.every(_isSlow);
    final count = _uploading > 0 ? _uploading : waiting.fold(0, (s, r) => s + r.photos.length);
    return _Moment(
      busy: true,
      title: '처리 중입니다',
      body: _uploading > 0
          ? '사진 $count장을 올리고 있습니다.'
          : slow
              ? '평소보다 오래 걸립니다. 기다리거나 직접 입력할 수 있습니다.'
              : '사진 $count장을 읽고 있습니다. 보통 1~2분 걸리고, 화면을 닫아도 됩니다.',
      action: _uploading > 0
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: BillySpace.lg),
                child: TextButton(onPressed: () => _manual(), child: const Text('직접 입력하기')),
              )),
    );
  }
}

/// 화면 위 알림 한 줄 — 그냥 지나치면 금액이 틀리는 일에만 쓴다.
class _Notice extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback onAction;
  final VoidCallback? onClose;
  const _Notice(this.text, {required this.action, required this.onAction, this.onClose});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(sidePadding(context), BillySpace.sm, sidePadding(context), 0),
        child: Container(
          padding: const EdgeInsets.fromLTRB(BillySpace.lg, BillySpace.md, BillySpace.sm, BillySpace.xs),
          decoration: BoxDecoration(color: BillyColors.surfaceAlt, borderRadius: BorderRadius.circular(BillyRadius.md)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(keepAll(text.trim()), style: BillyText.body.copyWith(color: BillyColors.warning)),
            Wrap(alignment: WrapAlignment.end, children: [
              if (onClose != null)
                TextButton(onPressed: onClose, style: TextButton.styleFrom(foregroundColor: BillyColors.textSecondary), child: const Text('닫기')),
              TextButton(onPressed: onAction, child: Text(action)),
            ]),
          ]),
        ),
      );
}

/// 모아야 하는 종이 하나. [step] 은 직접 고치는 화면의 단계.
class _Paper {
  final String name;
  final bool done;
  final bool started;
  final String? detail;
  final String? step;
  const _Paper(this.name, this.done, this.started, this.detail, {this.step});
}

class _PaperRow extends StatelessWidget {
  final _Paper paper;
  final VoidCallback onTap;
  const _PaperRow(this.paper, {required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
          child: Row(children: [
            Icon(paper.done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: paper.done ? BillyColors.success : paper.started ? BillyColors.warning : BillyColors.textHint, size: 26),
            const SizedBox(width: BillySpace.md),
            Expanded(child: Text(paper.name, style: BillyText.subtitle)),
            const SizedBox(width: BillySpace.sm),
            Text(paper.detail ?? '아직 없음',
                style: BillyText.body.copyWith(color: paper.done ? BillyColors.textPrimary : paper.started ? BillyColors.warning : BillyColors.textHint)),
            const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
          ]),
        ),
      );
}

/// 말 한마디와 단추 하나뿐인 화면.
class _Moment extends StatelessWidget {
  final String title;
  final String body;
  final bool busy;
  final Widget? action;
  const _Moment({required this.title, required this.body, this.busy = false, this.action});

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: BillySpace.xl),
              child: ContentWidth(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (busy) ...[
                    const SizedBox(width: 36, height: 36, child: CircularProgressIndicator(strokeWidth: 3)),
                    const SizedBox(height: BillySpace.xxl),
                  ],
                  Text(keepAll(title), textAlign: TextAlign.center, style: BillyText.display),
                  const SizedBox(height: BillySpace.md),
                  Text(keepAll(body), textAlign: TextAlign.center, style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
                ]),
              ),
            ),
          ),
        ),
        ?action,
      ]);
}
