import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/api_service.dart';
import '../../models/bill.dart';
import '../../models/bill_photo.dart';
import '../../models/read_draft.dart' show meterName;
import '../../models/room.dart';
import '../../utils/format.dart';
import '../../utils/meter_check.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'settle_screen.dart' show SettleDraft;

/// 검침 직접 입력. 종이 한 장(전기 또는 수도)만큼만 보이고, 저장 전에 소수점·감소를 확인한다.
class ReadingsStep extends StatefulWidget {
  final String month;
  final bool water; // 수도를 넣는다(아니면 전기) — 종이가 따로라 한 번에 한쪽만 보인다
  final VoidCallback onNext;
  const ReadingsStep({super.key, required this.month, required this.water, required this.onNext});

  @override
  State<ReadingsStep> createState() => _ReadingsStepState();
}

class _ReadingsStepState extends State<ReadingsStep> {
  bool _showHidden = false;
  bool _loading = true; // 첫 프레임부터 스피너(컨트롤러가 생기기 전에 카드를 그리지 않게)
  // 그 달을 불러오지 못함 — 이때는 카드를 숨기고 저장을 막는다. 실패한 채로 두면
  // 이전 달 숫자가 새 달 이름으로 저장됐다(2026-11 점검에서 재현).
  bool _loadFailed = false;
  int _loadSeq = 0; // 늦게 도착한 이전 달 응답을 버리기 위한 순번
  Map<int, BillInfo> _byRoom = {}; // roomId -> 이번달 청구
  Map<int, BillInfo> _lastByRoom = {}; // roomId -> 지난달 청구(검침값·사용량)
  final Map<int, TextEditingController> _water = {};
  final Map<int, TextEditingController> _elec = {};
  // 촬영/저장 사진. 키: 'roomId-water' | 'roomId-electricity'. 저장 시 S3 URL로 갱신.
  final Map<String, BillPhoto> _photos = {};
  // 저장된(불러온) 칸 값 — 지금 칸과 다르면 '저장 안 한 검침'(단계·탭을 옮기기 전에 묻는다)
  Map<int, (String, String)> _base = {};

  void _rebase(Iterable<int> roomIds) {
    for (final rid in roomIds) {
      _base[rid] = (_water[rid]?.text.trim() ?? '', _elec[rid]?.text.trim() ?? '');
    }
  }

  /// 저장하지 않은 계량기(칸을 고쳤거나 찍은 사진이 아직 안 올라감).
  List<int> get _unsaved {
    if (!_ready) return const [];
    final ids = {..._water.keys, ..._elec.keys};
    return [
      for (final rid in ids)
        if ((_water[rid]?.text.trim() ?? '') != (_base[rid]?.$1 ?? '') ||
            (_elec[rid]?.text.trim() ?? '') != (_base[rid]?.$2 ?? '') ||
            _photos['$rid-water']?.base64 != null ||
            _photos['$rid-electricity']?.base64 != null)
          rid,
    ];
  }

  static String _prevMonth(String yyyymm) {
    final y = int.parse(yyyymm.substring(0, 4));
    final m = int.parse(yyyymm.substring(4, 6));
    final d = DateTime(y, m - 1, 1);
    return '${d.year}${d.month.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    SettleDraft.claim(
      this,
      pending: () => _unsaved.isEmpty ? null : '검침 ${_unsaved.length}곳',
      save: () async {
        if (_saving) {
          // 저장 중이면 끝나기를 기다린다(그사이 나가도 남은 계량기는 계속 저장된다)
          showSnack(context, '저장하는 중입니다. 끝난 뒤 다시 눌러 주세요');
          return false;
        }
        await _saveAll();
        return mounted && _unsaved.isEmpty;
      },
      discard: () {
        _photos.removeWhere((_, ph) => ph.base64 != null);
        _rebase({..._water.keys, ..._elec.keys});
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant ReadingsStep old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _load();
  }

  @override
  void dispose() {
    SettleDraft.release(this);
    for (final c in _water.values) {
      c.dispose();
    }
    for (final c in _elec.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Map<int, TextEditingController> m, int roomId) =>
      m.putIfAbsent(roomId, () => TextEditingController());

  /// 그 달 검침을 불러온다. 먼저 입력을 비우고 시작한다 —
  /// 실패하거나 응답이 늦게 와도 이전 달 숫자가 새 달 이름으로 남지 않게.
  Future<void> _load() async {
    final p = context.read<AppProvider>();
    final seq = ++_loadSeq;
    final buildingId = p.building!.buildingId;
    final month = widget.month;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _byRoom = {};
      _lastByRoom = {};
      _photos.clear();
      _base = {};
      for (final c in [..._water.values, ..._elec.values]) {
        c.clear();
      }
    });
    try {
      final prev1 = _prevMonth(month);
      final results = await Future.wait([
        p.api.getBillsByCondition(month: month, buildingId: buildingId),
        p.api.getBillsByCondition(month: prev1, buildingId: buildingId),
      ]);
      if (!mounted || seq != _loadSeq) return; // 그새 달·건물이 바뀌었으면 버린다
      _byRoom = {for (final i in results[0]) i.roomId: i};
      _lastByRoom = {for (final i in results[1]) i.roomId: i};
      for (final r in p.rooms) {
        final info = _byRoom[r.roomId];
        _ctl(_water, r.roomId).text = info != null && info.waterMeasure > 0 ? num2(info.waterMeasure) : '';
        _ctl(_elec, r.roomId).text = info != null && info.electricityMeasure > 0 ? num2(info.electricityMeasure) : '';
        // 저장돼 있던 계량기 사진(S3 URL) 복원
        if (info?.waterMeterPhoto != null) _photos['${r.roomId}-water'] = BillPhoto(url: info!.waterMeterPhoto);
        if (info?.electricityMeterPhoto != null) {
          _photos['${r.roomId}-electricity'] = BillPhoto(url: info!.electricityMeterPhoto);
        }
      }
      _rebase(p.rooms.map((r) => r.roomId));
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  bool get _ready => !_loading && !_loadFailed;

  /// 콤마가 섞여 있어도 안전하게 파싱(빈칸이면 null).
  double? _parse(TextEditingController? c) {
    final t = c?.text.replaceAll(',', '').trim() ?? '';
    return t.isEmpty ? null : double.tryParse(t);
  }

  /// 칸에 뭔가 있는데 숫자가 아닌 것('53206..8') — 예전엔 빈칸으로 봐서 엉뚱한 안내가 나오거나 0으로 저장됐다.
  List<String> _badFields(Room r) => [
        if ((_water[r.roomId]?.text.trim().isNotEmpty ?? false) && _parse(_water[r.roomId]) == null) '수도',
        if ((_elec[r.roomId]?.text.trim().isNotEmpty ?? false) && _parse(_elec[r.roomId]) == null) '전기',
      ];

  /// 이번달/지난달 청구 맵만 다시 불러온다(입력 컨트롤러는 건드리지 않음).
  Future<void> _reloadMaps() async {
    final p = context.read<AppProvider>();
    final buildingId = p.building!.buildingId;
    final prev1 = _prevMonth(widget.month);
    final results = await Future.wait([
      p.api.getBillsByCondition(month: widget.month, buildingId: buildingId),
      p.api.getBillsByCondition(month: prev1, buildingId: buildingId),
    ]);
    _byRoom = {for (final i in results[0]) i.roomId: i};
    _lastByRoom = {for (final i in results[1]) i.roomId: i};
  }

  /// 저장 직후 "해당 호실만" 서버값으로 동기화. 나머지 호실의 미저장 입력은 보존된다.
  void _syncControllers(Iterable<int> roomIds) {
    for (final rid in roomIds) {
      final info = _byRoom[rid];
      if (info == null) continue;
      if (info.waterMeasure > 0) _water[rid]?.text = num2(info.waterMeasure);
      if (info.electricityMeasure > 0) _elec[rid]?.text = num2(info.electricityMeasure);
      _rebase([rid]);
    }
  }

  /// 해당 키의 사진이 base64면 S3 업로드 후 URL 반환(이미 URL이면 그대로). 업로드 후 재업로드 방지.
  Future<String?> _uploadIfNeeded(ApiService api, String key) async {
    final photo = _photos[key];
    if (photo == null || photo.base64 == null) return photo?.url;
    final url = await api.uploadImage('meter', photo.media, base64Decode(photo.base64!));
    _photos[key] = BillPhoto(url: url);
    return url;
  }

  Future<void> _persist(Room room, String month, ApiService api) async {
    final waterUrl = await _uploadIfNeeded(api, '${room.roomId}-water');
    final elecUrl = await _uploadIfNeeded(api, '${room.roomId}-electricity');
    await api.insertMeasure({
      'BuildingId': room.buildingId,
      'FloorId': room.floorId,
      'RoomId': room.roomId,
      // 전기와 수도는 따로 들어온다 — 빈칸은 보내지 않는다(서버가 '아직 없음'으로 둔다)
      'WaterMeasure': ?_parse(_water[room.roomId]),
      'ElectricityMeasure': ?_parse(_elec[room.roomId]),
      'ChargeMonth': month,
      'WaterMeterPhoto': waterUrl,
      'ElectricityMeterPhoto': elecUrl,
    });
  }

  /// 저장 전에 확인할 지침: 소수점이 빠진 것 같은 값(지난달의 10배 이상)과 지난달보다 작은 값.
  ({List<_DecimalSuspect> decimals, List<_Decrease> decreases}) _readingIssues(Iterable<Room> rooms) {
    final decimals = <_DecimalSuspect>[];
    final decreases = <_Decrease>[];
    for (final r in rooms) {
      final last = _lastByRoom[r.roomId];
      final multiply = r.measureMultiply > 0 ? r.measureMultiply : 1.0;
      for (final (kind, ctl, lastReading, multi) in [
        ('수도', _water[r.roomId], last?.waterMeasure, 1.0),
        ('전기', _elec[r.roomId], last?.electricityMeasure, multiply),
      ]) {
        final reading = _parse(ctl);
        if (ctl == null || reading == null) continue;
        final fix = suggestDecimalFix(reading, lastReading);
        if (fix != null) {
          decimals.add(_DecimalSuspect('${meterName(r)} $kind', ctl, reading, fix));
        } else if (lastReading != null && lastReading > 0 && reading < lastReading) {
          decreases.add(_Decrease('${meterName(r)} $kind', lastReading, reading, rolloverUsage(lastReading, reading, multi)));
        }
      }
    }
    return (decimals: decimals, decreases: decreases);
  }

  /// 확인할 지침이 있으면 고쳐서/그대로 저장할지 묻는다. 취소하면 false.
  /// (9월분이 소수점 없이 저장돼 계산이 막혔다 — 화면 경고만으로는 못 막았다.
  ///  지난달보다 작은 값은 서버가 '한 바퀴 돈 것'으로 읽어 큰 사용량을 만든다.)
  Future<bool> _confirmReadings(Iterable<Room> rooms) async {
    final (:decimals, :decreases) = _readingIssues(rooms);
    if (decimals.isEmpty && decreases.isEmpty) return true;
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final choice = await showDialog<_DecimalChoice>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(decreases.isEmpty ? '소수점이 빠졌나요?' : '확인이 필요한 검침값'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (decimals.isNotEmpty) ...[
              Text(keepAll('지난달 지침보다 10배 넘게 큰 값이 있습니다.')),
              const SizedBox(height: 4),
              for (final s in decimals)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _arrowLine('${s.label}  ${num2(s.reading)}', num2(s.fix), bold),
                ),
            ],
            if (decimals.isNotEmpty && decreases.isNotEmpty) const SizedBox(height: 14),
            if (decreases.isNotEmpty) ...[
              Text(keepAll('지난달보다 작은 지침이 있습니다. 그대로 저장하면 계량기가 한 바퀴 돈 것으로 계산됩니다.')),
              const SizedBox(height: 4),
              for (final d in decreases)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _arrowLine('${d.label}  ${num2(d.last)}', '${num2(d.reading)}  (사용량 ${num2(d.usage)})', bold),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(ctx, _DecimalChoice.asIs), child: const Text('그대로 저장')),
          if (decimals.isNotEmpty)
            FilledButton(onPressed: () => Navigator.pop(ctx, _DecimalChoice.fix), child: const Text('고쳐서 저장')),
        ],
      ),
    );
    if (choice == _DecimalChoice.fix) {
      for (final s in decimals) {
        s.controller.text = plainReading(s.fix);
      }
    }
    return choice != null;
  }

  /// 저장 중이면 true — 그동안 단계·탭을 옮기지 않게 한다(옮기면 남은 계량기 저장이 조용히 실패했다).
  bool _saving = false;

  /// 저장한 계량기만 서버값으로 맞춘다. 다시 불러오기가 실패해도 저장은 됐으니 그 칸은 '저장됨'으로 둔다
  /// (옛 값으로 덮어써 방금 넣은 숫자가 사라지지 않게).
  Future<void> _refreshAfterSave(Iterable<int> savedIds) async {
    try {
      await _reloadMaps();
      if (!mounted) return;
      _syncControllers(savedIds);
    } catch (_) {
      _rebase(savedIds);
    }
    if (mounted) setState(() {});
  }

  /// 입력된 모든 호실을 한 번에 저장(일괄 저장). 빈칸은 저장하지 않는다.
  Future<void> _saveAll() async {
    if (_saving) return;
    final p = context.read<AppProvider>();
    final api = p.api;
    final month = widget.month;
    if (!_ready) {
      showSnack(context, '이 달 검침을 불러온 뒤에 저장해주세요', error: true);
      return;
    }
    final invalid = [for (final r in p.rooms) if (_badFields(r).isNotEmpty) '${meterName(r)}(${_badFields(r).join('·')})'];
    if (invalid.isNotEmpty) {
      showSnack(context, '숫자가 아닌 지침이 있습니다: ${invalid.join(', ')}', error: true);
      return;
    }
    final targets = [for (final r in p.rooms) if (_parse(_water[r.roomId]) != null || _parse(_elec[r.roomId]) != null) r];
    if (targets.isEmpty) {
      showSnack(context, '입력된 검침값이 없습니다', error: true);
      return;
    }
    if (!await _confirmReadings(targets) || !mounted) return;
    setState(() => _saving = true);
    var ok = 0;
    final failed = <String>[];
    final saved = <int>[];
    try {
      for (final r in targets) {
        try {
          await _persist(r, month, api);
          ok++;
          saved.add(r.roomId);
        } catch (_) {
          failed.add(meterName(r));
        }
      }
      if (!mounted) return;
      await _refreshAfterSave(saved);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) {
      showSnack(context, failed.isEmpty ? '계량기 $ok개를 저장했습니다' : '$ok개 저장 · 실패: ${failed.join(', ')}', error: failed.isNotEmpty);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppProvider>();
    final water = widget.water;
    // 지난 지침이 있거나 이미 넣은 계량기만. 이쪽 계량기가 없거나 고정 사용량인 곳은 아래에 접어 둔다.
    bool hasMeter(Room r) {
      final last = _lastByRoom[r.roomId];
      if ((water ? r.strictWater : r.strictElectricity) > 0) return false;
      if ((_base[r.roomId] ?? ('', '')) case final b when (water ? b.$1 : b.$2).isNotEmpty) return true;
      return last == null || (water ? last.waterMeasure : last.electricityMeasure) > 0;
    }

    final shown = [for (final r in p.rooms) if (hasMeter(r)) r];
    final hidden = [for (final r in p.rooms) if (!hasMeter(r)) r];
    Widget field(Room r) {
      final last = _lastByRoom[r.roomId];
      return _ReadingField(
        key: ValueKey('${r.roomId}-$water'),
        name: meterName(r),
        controller: _ctl(water ? _water : _elec, r.roomId),
        // 서버는 전기 사용량에 계량기 배수를 곱해 저장한다
        multiply: !water && r.measureMultiply > 0 ? r.measureMultiply : 1,
        fixedUsage: water ? r.strictWater : r.strictElectricity,
        last: water ? last?.waterMeasure : last?.electricityMeasure,
        lastUsage: water ? last?.waterUsage : last?.electricityUsage,
        photo: _photos['${r.roomId}-${water ? 'water' : 'electricity'}'],
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.sm, BillySpace.gutter, BillySpace.xl),
            children: [
              ContentWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loading)
                      const LoadingView()
                    else if (_loadFailed)
                      ErrorBanner(message: '이 달 검침을 불러오지 못했습니다. 불러온 뒤에 입력·저장할 수 있습니다.', onRetry: _load)
                    else if (p.rooms.isEmpty)
                      const EmptyView(icon: Icons.meeting_room_outlined, message: '계량기가 없습니다.\n설정 › 호실에서 먼저 등록해 주세요.')
                    else ...[
                      for (final r in shown) field(r),
                      if (hidden.isNotEmpty && !_showHidden)
                        Padding(
                          padding: const EdgeInsets.only(top: BillySpace.md),
                          child: TextButton(
                              onPressed: () => setState(() => _showHidden = true),
                              child: Text('${water ? '수도' : '전기'}를 따로 읽지 않는 계량기 ${hidden.length}개')),
                        ),
                      if (_showHidden) for (final r in hidden) field(r),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        BottomAction(
          label: '저장',
          // 저장이 막히면(빈칸 등) 넘어가지 않는다
          onPressed: !_ready
              ? null
              : () async {
                  if (_unsaved.isNotEmpty) {
                    await _saveAll();
                    if (!mounted || _unsaved.isNotEmpty) return;
                  }
                  widget.onNext();
                },
        ),
      ],
    );
  }
}

/// 지침 한 칸 — 아래 한 줄에 지난달 지침과 이번 사용량, 이상하면 그 까닭만 보인다.
class _ReadingField extends StatelessWidget {
  final String name;
  final TextEditingController controller;
  final double multiply; // 계량기 배수(사용량 = 지침 차 × 배수)
  final double fixedUsage; // 고정 사용량(호실 설정, 0 이면 없음) — 있으면 서버가 지침과 상관없이 이 값을 쓴다
  final double? last; // 지난달 지침
  final double? lastUsage;
  final BillPhoto? photo;
  const _ReadingField({
    super.key,
    required this.name,
    required this.controller,
    this.multiply = 1,
    this.fixedUsage = 0,
    this.last,
    this.lastUsage,
    this.photo,
  });

  /// 사용량이 지난달의 이 배수를 넘으면 한 번 더 보게 한다(서버의 사진 점검과 같은 기준).
  static const _usageJump = 3;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, text, _) {
          final reading = double.tryParse(text.text.replaceAll(',', '').trim());
          final hasLast = (last ?? 0) > 0;
          final fix = suggestDecimalFix(reading, last);
          final usage = reading == null || !hasLast
              ? null
              : fixedUsage > 0
                  ? fixedUsage
                  : (reading - last!) * multiply;
          final warning = text.text.trim().isNotEmpty && reading == null
              ? '숫자만 넣어 주세요 (예: 53206.8)'
              : fix != null
                  ? '지난달보다 10배 넘게 큽니다. 소수점이 빠졌나요?'
                  : reading != null && hasLast && reading < last!
                      ? '지난달보다 작습니다'
                      : usage != null && (lastUsage ?? 0) > 0 && usage > lastUsage! * _usageJump
                          ? '사용량이 지난달의 $_usageJump배를 넘습니다'
                          : null;
          final hints = [
            if (hasLast) '지난달 ${num2(last)}',
            if (fixedUsage > 0) '고정 사용량 ${num2(fixedUsage)}' else if (usage != null && usage >= 0 && fix == null) '사용량 ${num2(usage)}',
          ];
          return Container(
            padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: BillyText.body),
                    for (final h in hints) Text(h, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                  ]),
                ),
                const SizedBox(width: BillySpace.md),
                SizedBox(
                  width: 156,
                  child: MergeSemantics(
                    child: Semantics(
                      label: name,
                      child: TextField(
                        controller: controller,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textInputAction: TextInputAction.next,
                        style: BillyText.money(17),
                        decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
                      ),
                    ),
                  ),
                ),
              ]),
              if (warning != null) Text(keepAll(warning), style: BillyText.caption.copyWith(color: BillyColors.warning)),
              if (fix != null) TextButton(onPressed: () => controller.text = plainReading(fix), child: Text('${num2(fix)}(으)로 고치기')),
              if (photo != null) TextButton(onPressed: () => _showPhotoDialog(context, photo!), child: const Text('사진 보기')),
            ]),
          );
        },
      );
}

/// 'A → B' 한 줄. 화살표는 아이콘으로(내장 글꼴에 → 글자가 없다).
Widget _arrowLine(String from, String to, TextStyle style) => Text.rich(TextSpan(style: style, children: [
      TextSpan(text: '$from '),
      const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.arrow_forward_rounded, size: 14)),
      TextSpan(text: ' $to'),
    ]));

/// 사진 표시(S3 URL 또는 방금 촬영한 base64). w/h 미지정 시 원본 크기.
Widget _photoImage(BillPhoto photo, {double? w, double? h}) {
  if (photo.url != null) {
    return Image.network(photo.url!,
        width: w,
        height: h,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
              width: w,
              height: h ?? 64,
              color: BillyColors.surfaceAlt,
              alignment: Alignment.center,
              child: const Icon(Icons.broken_image_outlined, size: 18, color: BillyColors.textHint),
            ));
  }
  return Image.memory(_bytesOf(photo), width: w, height: h, fit: BoxFit.cover, gaplessPlayback: true);
}

/// 찍은 사진(base64)을 한 번만 풀어 둔다 — 글자를 칠 때마다 다시 풀어 새 이미지로 깜빡였다.
final _decoded = Expando<Uint8List>();
Uint8List _bytesOf(BillPhoto photo) => _decoded[photo] ??= base64Decode(photo.base64!);

/// 큰 사진 보기 다이얼로그(확대/이동 가능).
void _showPhotoDialog(BuildContext context, BillPhoto photo) {
  showDialog(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: BillyColors.photoBackdrop,
      insetPadding: const EdgeInsets.all(16),
      child: InteractiveViewer(child: _photoImage(photo)),
    ),
  );
}

enum _DecimalChoice { fix, asIs }

/// 지난달보다 작은 지침 하나 — 그대로 저장하면 한 바퀴 돈 것으로 계산되는 사용량.
class _Decrease {
  final String label; // '고려신경-1 전기'
  final double last;
  final double reading;
  final double usage;
  const _Decrease(this.label, this.last, this.reading, this.usage);
}

/// 소수점이 빠진 것 같은 지침 하나 — 고칠 입력칸과 제안값.
class _DecimalSuspect {
  final String label; // '천리안안과-1 전기'
  final TextEditingController controller;
  final double reading;
  final double fix;
  const _DecimalSuspect(this.label, this.controller, this.reading, this.fix);
}

