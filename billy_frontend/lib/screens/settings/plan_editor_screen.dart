import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/shell.dart';
import '../../models/plan.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'plan_explain.dart';

/// 저장하지 않은 변경이 있는지 — 이 화면을 떠날 때(뒤로·아래 탭·주소) 라우터가 묻는 데 쓴다.
final planEditorDirty = ValueNotifier<bool>(false);

/// 관리비 항목(요금표) — 우리 건물 방식대로 항목·나누는 방식·금액·요율을 정한다.
///
/// 고른 달(예시 달)의 검침·고지서로 항목마다 실제 금액과 계산식을 보여 주고, 고치면 바로 다시 계산한다(저장하지 않음).
/// 숫자는 모두 서버 계산(미리보기)에서 온다 — 앱에서 보는 금액 = 명세서 금액.
/// 저장할 때 '몇 월부터' 적용할지 고른다(이미 확정한 달의 명세서는 그대로).
class PlanEditorScreen extends StatefulWidget {
  const PlanEditorScreen({super.key});

  @override
  State<PlanEditorScreen> createState() => _PlanEditorScreenState();
}

class _PlanEditorScreenState extends State<PlanEditorScreen> {
  PlanDef? _plan;
  String _savedJson = ''; // 불러온 요금표 — 되돌리기·'고친 뒤 변화'의 기준
  String? _month; // 이 달에 쓰이는 요금표를 보고 있다
  String _source = '';
  String? _effectiveFrom;
  List<String> _versions = []; // 저장된 버전의 적용 시작월(최근 것부터)
  double? _defaultRatio; // 서버 기본 사용량 검산 기준
  Object? _error;
  bool _dirtyValue = false;
  bool get _dirty => _dirtyValue;
  set _dirty(bool v) => planEditorDirty.value = _dirtyValue = v;

  // 예시 달 계산(쓰기 없음)
  String? _sample;
  PreviewV2? _savedCalc; // 불러온 요금표로 계산
  PreviewV2? _draftCalc; // 고친 요금표로 계산
  bool _calcLoading = false;
  Object? _calcError;
  int _calcSeq = 0; // 늦게 온 옛 계산이 새 계산을 덮지 않게
  Timer? _calcTimer;

  /// 순서 바꾸는 중인 묶음 — 끌어 옮기기 대신 [위로]·[아래로] 버튼(손이 떨려도 정확하게).
  String? _ordering;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    planEditorDirty.value = false;
    _calcTimer?.cancel();
    super.dispose();
  }

  /// [month]에 쓰이는 요금표를 연다. 처음 열 때는 앞으로 쓰일 가장 최근 버전을 보여준다.
  Future<void> _load([String? month]) async {
    final p = context.read<AppProvider>();
    setState(() => _error = null);
    try {
      var m = month ?? _month ?? p.workingMonth;
      var r = await p.api.getPlan(p.buildingId!, m);
      if (month == null && _month == null && r.versions.isNotEmpty && r.versions.first.compareTo(m) > 0) {
        m = r.versions.first;
        r = await p.api.getPlan(p.buildingId!, m);
      }
      final sample = _sample ?? await _pickSample();
      if (!mounted) return;
      setState(() {
        _month = m;
        _plan = r.plan;
        _savedJson = jsonEncode(r.plan.toJson());
        _source = r.source;
        _effectiveFrom = r.effectiveFrom;
        _versions = r.versions;
        _defaultRatio = r.defaultUsageCheckRatio;
        _dirty = false;
        _sample = sample;
      });
      await _recalc(fresh: true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// 예시 달 — 검침과 고지서 금액이 다 있는 가장 최근 달(정산할 달까지). 없으면 지난달.
  Future<String> _pickSample() async {
    final p = context.read<AppProvider>();
    final fallback = MonthStepper.shift(p.workingMonth, -1);
    try {
      final o = await p.api.getOverview(p.buildingId!, count: 12);
      final ready = o.months.where((m) => m.readingsEntered > 0 && m.inputsSaved).map((m) => m.month).toList()..sort();
      if (ready.isEmpty) return fallback;
      final upto = ready.where((m) => m.compareTo(p.workingMonth) <= 0).toList();
      return (upto.isNotEmpty ? upto : ready).last;
    } catch (_) {
      return fallback;
    }
  }

  /// 예시 달을 지금 요금표(그리고 불러온 요금표)로 다시 계산한다.
  Future<void> _recalc({bool fresh = false}) async {
    final plan = _plan;
    final month = _sample;
    if (plan == null || month == null || !mounted) return;
    final p = context.read<AppProvider>();
    final seq = ++_calcSeq;
    setState(() {
      _calcLoading = true;
      _calcError = null;
    });
    try {
      final saved = (fresh || _savedCalc?.month != month)
          ? await p.api.previewPlan(p.buildingId!, month, PlanDef.fromJson(jsonDecode(_savedJson) as Map<String, dynamic>))
          : _savedCalc!;
      final draft = _dirty ? await p.api.previewPlan(p.buildingId!, month, plan) : saved;
      if (!mounted || seq != _calcSeq) return;
      setState(() {
        _savedCalc = saved;
        _draftCalc = draft;
        _calcLoading = false;
      });
    } catch (e) {
      if (mounted && seq == _calcSeq) {
        setState(() {
          _calcError = e;
          _calcLoading = false;
        });
      }
    }
  }

  void _recalcSoon() {
    _calcTimer?.cancel();
    _calcTimer = Timer(const Duration(milliseconds: 350), _recalc);
  }

  /// 기다리는·보낸 계산을 버린다 — 늦게 온 옛 계산이 지금 숫자를 덮지 않게(되돌린 뒤 버린 설정의 금액이 다시 떴다).
  /// setState 안에서 부른다.
  void _dropPendingCalc() {
    _calcTimer?.cancel();
    _calcSeq++;
    _calcLoading = false;
  }

  /// 요금표를 고친다 — 불러온 것과 같아지면(되돌려 놓으면) '저장 안 한 변경'도 사라진다.
  void _changed(VoidCallback f) {
    setState(() {
      f();
      _dirty = jsonEncode(_plan!.toJson()) != _savedJson;
      if (!_dirty) {
        _dropPendingCalc();
        _draftCalc = _savedCalc;
      }
    });
    if (_dirty) _recalcSoon();
  }

  Future<void> _revert() async {
    final ok = await confirmAction(context, title: '고친 내용을 되돌릴까요?', message: '저장하지 않은 변경을 모두 버리고 불러온 요금표로 돌아갑니다.', ok: '되돌리기');
    if (!ok || !mounted) return;
    setState(() {
      _plan = PlanDef.fromJson(jsonDecode(_savedJson) as Map<String, dynamic>);
      _dirty = false;
      _dropPendingCalc();
      _draftCalc = _savedCalc;
    });
  }

  Future<void> _openVersion(String month) async {
    if (_dirty) {
      final ok = await confirmAction(context, title: '저장하지 않은 변경이 있습니다', message: '다른 버전을 열면 지금 고친 내용은 사라집니다.', ok: '버리고 열기');
      if (!ok || !mounted) return;
    }
    setState(() {
      _plan = null;
      _month = month; // 다시 시도해도 고른 버전을 연다
      _dirty = false; // 버리기로 했다
    });
    await _load(month);
  }

  Future<void> _fromPreset(String id, String name) async {
    final ok = await confirmAction(context,
        title: "'$name'으로 다시 시작할까요?", message: '지금 화면의 항목이 이 방식으로 바뀝니다. 저장하기 전까지는 실제 계산에 쓰이지 않습니다.', ok: '바꾸기');
    if (!ok || !mounted) return;
    final p = context.read<AppProvider>();
    try {
      final plan = await p.api.getPresetPlan(p.buildingId!, id);
      if (!mounted) return; // 그새 화면을 나갔으면 '고침' 표시를 되살리지 않는다
      _changed(() => _plan = plan);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  /// 다른 방식으로 다시 시작 — 고르는 창에 각 방식 설명을 같이 보여 준다.
  Future<void> _pickPreset() async {
    const options = [
      ('legacy-v1', '기존 방식', '예전 앱 계산 그대로. 관리비 7가지 + 화재보험료 + 전기(사용분·공동·부가세·기금·TV) + 수도(상수도·하수도·공동)'),
      ('basic-v1', '기본 상가형', '일반관리비·청소비·승강기(면적으로 나눔) + 전기 사용분·공용 + 수도'),
      ('blank', '빈 요금표', '항목 없이 시작해 하나씩 직접 만듭니다'),
    ];
    final id = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SimpleDialog(
        title: const Text('어떤 방식으로 다시 시작할까요?'),
        children: [
          for (final (id, name, detail) in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, id),
              padding: const EdgeInsets.symmetric(horizontal: BillySpace.xxl, vertical: BillySpace.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: BillyText.bodyStrong),
                Text(keepAll(detail), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BillySpace.lg),
            child: Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소'))),
          ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    await _fromPreset(id, options.firstWhere((o) => o.$1 == id).$2);
  }

  // ── 항목 편집 ──
  Future<void> _editItem({PlanItem? item, String? group}) async {
    final plan = _plan!;
    final index = item == null ? null : plan.items.indexOf(item);
    final draft = item?.copy() ??
        PlanItem(code: plan.newCode('item'), label: '', group: group ?? plan.groups.first.code, method: ChargeMethod.areaSplit, amount: 0);
    final before = index == null ? plan.items : plan.items.sublist(0, index);
    final result = await Navigator.of(context, rootNavigator: true).push<(PlanItem?, bool)>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ItemPage(item: draft, index: index, plan: plan, before: before, isNew: item == null, sample: _sample, current: _draftCalc),
      ),
    );
    if (result == null || !mounted) return;
    final (edited, deleted) = result;
    if (deleted && index != null) {
      final code = plan.items[index].code;
      final users = plan.items.where((x) => x.code != code && (x.refs.contains(code) || x.of == code)).map((x) => "'${x.label}'").toList();
      if (users.isNotEmpty) {
        showSnack(context, '${users.join('·')} 항목이 이 항목을 쓰고 있어 지울 수 없습니다. 먼저 그 항목에서 빼 주세요', error: true);
        return;
      }
    }
    _changed(() {
      if (deleted && index != null) {
        plan.items.removeAt(index);
      } else if (edited != null) {
        if (index != null) {
          plan.items[index] = edited;
        } else {
          // 맨 끝에 넣는다 — 화면은 묶음별로 보여 같은 묶음의 마지막에 보이고, 참조(%·남는 금액)할 항목은 모두 앞에 있게 된다
          plan.items.add(edited);
        }
      }
    });
  }

  /// 계산 순서 문제 — %·남는 금액 항목은 쓰는 항목보다 아래에 있어야 한다(위에서부터 계산).
  String? _orderProblem(List<PlanItem> items) {
    for (var i = 0; i < items.length; i++) {
      final x = items[i];
      for (final r in [...x.refs, if (x.of != null) x.of!]) {
        final j = items.indexWhere((y) => y.code == r);
        if (j > i) return "'${x.label}'은(는) '${items[j].label}'을(를) 쓰므로 그보다 아래에 있어야 합니다";
      }
    }
    return null;
  }

  /// 같은 묶음 안에서 한 칸 위(-1)·아래(+1)로 옮긴다(다른 묶음 항목 자리는 그대로).
  void _move(PlanItem item, int dir) {
    final items = _plan!.items;
    final i = items.indexOf(item);
    var j = i + dir;
    while (j >= 0 && j < items.length && items[j].group != item.group) {
      j += dir;
    }
    if (j < 0 || j >= items.length) return;
    final moved = [...items];
    moved[i] = items[j];
    moved[j] = item;
    final problem = _orderProblem(moved);
    if (problem != null) {
      showSnack(context, problem, error: true);
      return;
    }
    _changed(() {
      items[i] = items[j];
      items[j] = item;
    });
  }

  Future<void> _renameGroup(PlanGroup g) async {
    final ctl = TextEditingController(text: g.label);
    final name = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: const Text('묶음 이름'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          inputFormatters: [LengthLimitingTextInputFormatter(40)], // 서버가 40자에서 자른다
          decoration: const InputDecoration(helperText: '명세서의 소계 이름(예: 관리비, 전기료)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('확인')),
        ],
      ),
    );
    ctl.dispose();
    if (name != null && name.isNotEmpty && name != g.label) _changed(() => g.label = name);
  }

  void _addGroup() {
    final plan = _plan!;
    if (plan.groups.length >= 12) {
      showSnack(context, '묶음은 12개까지 만들 수 있습니다', error: true);
      return;
    }
    var i = plan.groups.length + 1;
    var code = 'group$i';
    while (plan.groups.any((g) => g.code == code)) {
      code = 'group${++i}';
    }
    _changed(() => plan.groups.add(PlanGroup(code, '새 묶음')));
  }

  void _removeGroup(PlanGroup g) {
    if (_plan!.items.any((x) => x.group == g.code)) {
      showSnack(context, '항목이 있는 묶음은 지울 수 없습니다. 항목을 먼저 옮기거나 지워주세요', error: true);
      return;
    }
    _changed(() => _plan!.groups.remove(g));
  }

  Future<void> _editRatio(PlanDef plan) async {
    final ctl = TextEditingController(text: num2(plan.usageCheckRatio ?? _defaultRatio ?? 0));
    final v = await showDialog<double?>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: const Text('사용량 검산 기준'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(keepAll('호실 사용량을 다 더한 값이 고지서 사용량의 몇 배를 넘으면 확정을 막을지 정합니다. 검침값 소수점이 빠지는 실수를 잡아 줍니다.'),
              style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
          const SizedBox(height: BillySpace.md),
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(suffixText: '배', helperText: '1.05~5 사이${_defaultRatio == null ? '' : ' · 기본 ${num2(_defaultRatio!)}배'}'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(ctl.text.replaceAll(',', '.').trim())), child: const Text('확인')),
        ],
      ),
    );
    ctl.dispose();
    if (v == null || !mounted) return;
    if (v < 1.05 || v > 5) {
      showSnack(context, '1.05~5배 사이로 넣어 주세요', error: true);
      return;
    }
    _changed(() => plan.usageCheckRatio = v);
  }

  // ── 미리보기·저장 ──
  Future<void> _preview() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => _PreviewSheet(plan: _plan!, month: _sample),
    );
  }

  /// 보고 있는 저장 버전을 지운다 — 잘못 저장한 요금표를 앱에서 치울 길(예전엔 DB 를 직접 고쳐야 했다).
  Future<void> _deleteVersion() async {
    final from = _effectiveFrom;
    if (_source != 'saved' || from == null) return;
    final older = _versions.where((v) => v.compareTo(from) < 0).toList()..sort();
    final fallback = older.isEmpty ? '기본 요금표' : '${monthLabel(older.last)}부터 쓰던 요금표';
    final ok = await confirmAction(
      context,
      title: '${monthLabel(from)}부터 쓰는 요금표를 지울까요?',
      message: '지우면 ${monthLabel(from)}부터는 $fallback로 계산합니다. 이미 확정한 명세서는 그대로입니다(다시 확정하면 바뀝니다).'
          '${_dirty ? ' 저장하지 않은 변경도 사라집니다.' : ''}',
      ok: '지우기',
    );
    if (!ok || !mounted) return;
    final p = context.read<AppProvider>();
    try {
      await p.api.deletePlan(p.buildingId!, from);
      if (!mounted) return;
      showSnack(context, '${monthLabel(from)}부터 쓰던 요금표를 지웠습니다 — 이제 $fallback를 씁니다');
      setState(() {
        _plan = null;
        _dirty = false;
        _month = from;
      });
      await _load(from);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  /// 저장하려는 달이 이미 저장된 버전과 겹치면 알려 준다.
  String? _saveNote(String month) {
    final later = _versions.where((v) => v.compareTo(month) > 0).toList()..sort();
    // 옛 버전(예: 3월분부터)을 열어 고친 뒤 더 뒤의 달로 저장하면, 그 사이 버전(9월분부터) 대신 이 내용이 쓰인다 — 말없이 바뀌지 않게
    final viewing = _source == 'saved' ? _effectiveFrom : null;
    final skipped = viewing == null
        ? const <String>[]
        : (_versions.where((v) => v.compareTo(viewing) > 0 && v.compareTo(month) <= 0 && v != month).toList()..sort());
    final notes = [
      if (skipped.isNotEmpty) '지금 고친 것은 ${monthLabel(viewing!)}부터 쓰던 옛 요금표입니다 — ${monthLabel(skipped.last)}부터 쓰던 요금표 대신 이 내용이 쓰입니다.',
      if (_versions.contains(month)) '${monthLabel(month)}부터 쓰던 요금표를 이 내용으로 바꿉니다.',
      if (later.isNotEmpty) '${monthLabel(later.first)}부터는 따로 저장한 요금표가 있어 그쪽을 씁니다.',
    ];
    return notes.isEmpty ? null : notes.join(' ');
  }

  Future<void> _save() async {
    final p = context.read<AppProvider>();
    // 정산할 달보다 뒤의 버전을 보고 있으면 그 버전을 고치는 것으로 본다
    final viewing = _source == 'saved' ? _effectiveFrom : null;
    var month = viewing != null && viewing.compareTo(p.workingMonth) > 0 ? viewing : p.workingMonth;
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final note = _saveNote(month);
        return AlertDialog(
          title: const Text('언제부터 적용할까요?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            MonthStepper(month: month, dense: true, onChanged: (m) => setD(() => month = m)),
            const SizedBox(height: BillySpace.md),
            Text(keepAll('${monthLabel(month)} 정산부터 이 요금표로 계산합니다. 이미 확정한 달의 명세서는 그대로입니다(다시 확정하면 바뀝니다).'),
                style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            if (note != null) ...[
              const SizedBox(height: BillySpace.sm),
              Text(note, style: BillyText.caption.copyWith(color: BillyColors.warning)),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('저장')),
          ],
        );
      }),
    );
    if (ok != true || !mounted) return;
    try {
      await p.api.savePlan(p.buildingId!, month, _plan!);
      if (!mounted) return;
      showSnack(context, '${monthLabel(month)}부터 새 요금표를 씁니다');
      await _load(month);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  // ── 화면 ──
  bool get _hasNumbers => _draftCalc != null && _draftCalc!.units.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final units = context.watch<AppProvider>().units;
    return Scaffold(
      appBar: buildingAppBar(context, '관리비 항목', back: '/b/${context.read<AppProvider>().buildingId}/settings'),
      body: _error != null
          ? Padding(padding: const EdgeInsets.all(BillySpace.gutter), child: ErrorBanner(message: '요금표를 불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load))
          : plan == null
              ? const LoadingView()
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.lg, BillySpace.gutter, BillySpace.xxxl),
                        children: [
                          ContentWidth(
                            max: 860,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _header(plan),
                                const SizedBox(height: BillySpace.md),
                                _sampleCard(),
                                for (final g in plan.groups) _groupSection(plan, g, units),
                                const SizedBox(height: BillySpace.md),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(onPressed: _addGroup, icon: const Icon(Icons.add_rounded), label: const Text('묶음 추가')),
                                ),
                                const SectionTitle('계산 규칙', subtitle: '모든 항목에 함께 적용됩니다'),
                                _rules(plan),
                                const SizedBox(height: BillySpace.md),
                                _statementLink(),
                                const SizedBox(height: BillySpace.xl),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    onPressed: _pickPreset,
                                    icon: const Icon(Icons.restart_alt_rounded),
                                    label: const Text('처음부터 다시 만들기'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _bottomBar(plan),
                  ],
                ),
    );
  }

  Widget _header(PlanDef plan) {
    final presetName = switch (plan.preset) { 'legacy-v1' => '기존 방식', 'basic-v1' => '기본 상가형', 'blank' => '빈 요금표', _ => '직접 만든 요금표' };
    final title = _source == 'saved' ? '${monthLabel(_effectiveFrom!)}부터 쓰는 요금표' : '기본 요금표';
    final next = _source == 'saved' ? (_versions.where((v) => v.compareTo(_effectiveFrom!) > 0).toList()..sort()).firstOrNull : null;
    final sub = _source == 'saved'
        ? '$presetName에서 시작 · ${next == null ? '지금까지' : '${monthLabel(MonthStepper.shift(next, -1))}까지'}'
        : _versions.isEmpty
            ? '$presetName · 아직 저장 안 함'
            : '$presetName · ${monthLabel(MonthStepper.shift(_versions.last, -1))}까지';
    return BillyCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: BillyColors.primarySoft, borderRadius: BorderRadius.circular(BillyRadius.md)),
            child: const Icon(Icons.receipt_long_rounded, color: BillyColors.primary, size: 20),
          ),
          const SizedBox(width: BillySpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: BillyText.bodyStrong),
              Text(sub, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            ]),
          ),
        ]),
        if (_source == 'saved') ...[
          const SizedBox(height: BillySpace.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: BillyColors.error),
              onPressed: _deleteVersion,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: Text('${monthLabel(_effectiveFrom!)}부터 쓰는 요금표 지우기'),
            ),
          ),
        ],
        if (_versions.isNotEmpty) ...[
          const SizedBox(height: BillySpace.md),
          Text('다른 기간 요금표 보기', style: BillyText.captionStrong.copyWith(color: BillyColors.textSecondary)),
          const SizedBox(height: BillySpace.xs),
          Wrap(spacing: BillySpace.xs, runSpacing: BillySpace.xs, children: [
            ChoiceChip(
              label: const Text('처음(기본)'),
              selected: _source != 'saved',
              onSelected: (_) => _source == 'saved' ? _openVersion(MonthStepper.shift(_versions.last, -1)) : null,
            ),
            for (final v in _versions.reversed)
              ChoiceChip(
                label: Text('${monthLabel(v)}부터'),
                selected: _source == 'saved' && _effectiveFrom == v,
                onSelected: (_) => _effectiveFrom == v && _source == 'saved' ? null : _openVersion(v),
              ),
          ]),
        ],
      ]),
    );
  }

  /// 예시 달 — 이 달 숫자로 항목마다 금액을 보여 준다.
  Widget _sampleCard() {
    final calc = _draftCalc;
    final saved = _savedCalc;
    final diff = (_dirty && _hasNumbers && saved != null && saved.units.isNotEmpty) ? calc!.total - saved.total : null;
    return BillyCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('실제 숫자로 계산해 보기', style: BillyText.subtitle),
        const SizedBox(height: 2),
        Text(keepAll('고른 달의 검침·고지서로 항목마다 얼마가 되는지 보여 줍니다. 고치면 바로 다시 계산하고, 저장 전에는 실제 명세서에 쓰이지 않습니다.'),
            style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        const SizedBox(height: BillySpace.md),
        Row(children: [
          if (_sample != null)
            MonthStepper(
              month: _sample!,
              dense: true,
              onChanged: (m) {
                setState(() {
                  _sample = m;
                  // 전 달 숫자가 새 달 이름 아래 남지 않게 비운다(계산하는 동안은 스피너, 실패하면 오류만)
                  _dropPendingCalc();
                  _savedCalc = null;
                  _draftCalc = null;
                });
                _recalc(fresh: true);
              },
            ),
          const SizedBox(width: BillySpace.md),
          if (_calcLoading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: BillySpace.md),
        if (_calcError != null)
          ErrorBanner(message: '계산하지 못했습니다: ${errorText(_calcError!)}', onRetry: () => _recalc(fresh: true))
        else if (calc != null && !_hasNumbers) ...[
          IssueList(calc.issues.isEmpty ? const [Issue(false, '이 달은 계산할 자료가 없습니다')] : calc.issues),
          Text(keepAll('검침과 고지서 금액을 넣은 달을 고르면 항목마다 금액이 보입니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        ] else if (calc != null) ...[
          Wrap(spacing: BillySpace.xl, runSpacing: BillySpace.md, children: [
            _stat('건물 합계', MoneyText(calc.total, size: 20)),
            _stat('청구 호실', Text('${calc.units.length}곳', style: BillyText.money(20))),
            if (diff != null)
              _stat('고친 뒤 변화',
                  MoneyText(diff, size: 20, signed: true, color: diff == 0 ? BillyColors.textHint : (diff > 0 ? BillyColors.error : BillyColors.success))),
          ]),
          if (calc.issues.isNotEmpty) ...[const SizedBox(height: BillySpace.md), IssueList(calc.issues)],
        ],
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: BillySpace.sm),
            title: Text('관리비는 이렇게 계산돼요', style: BillyText.captionStrong.copyWith(color: BillyColors.primary)),
            children: const [
              _FlowStep(n: 1, text: '검침값으로 호실마다 전기·수도 사용량을 냅니다(계량기 배수 반영).'),
              _FlowStep(n: 2, text: '정산 2단계에서 고지서 금액(전기요금·수도요금 등)을 넣습니다.'),
              _FlowStep(n: 3, text: "아래 항목을 위에서부터 차례로 계산해 호실에 나눕니다. '다른 항목의 %'와 '남는 금액'은 위 항목 결과를 씁니다."),
              _FlowStep(n: 4, text: '묶음(관리비·전기료·수도료…)마다 소계를 내고, 아래 계산 규칙대로 끝자리를 맞춰 호실 합계를 냅니다.'),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _stat(String label, Widget value) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        value,
      ]);

  Widget _groupSection(PlanDef plan, PlanGroup g, List<UnitV2> units) {
    final items = plan.items.where((x) => x.group == g.code).toList();
    final calc = _hasNumbers ? _draftCalc : null;
    final saved = (_savedCalc?.units.isNotEmpty ?? false) ? _savedCalc : null;
    // 묶음 합계 = 호실별 묶음 금액의 합(명세서 소계와 같은 숫자). 항목 합을 더하면 '끝에서 반올림'일 때 몇 원 어긋난다.
    final groupTotal = calc?.units.fold<double>(0, (s, u) => s + u.groups.where((x) => x.group == g.code).fold<double>(0, (a, x) => a + x.amount));
    final color = BillyColors.group(g.code);
    final ordering = _ordering == g.code;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, BillySpace.xxl, 2, BillySpace.xs),
        child: Row(children: [
          Container(width: 5, height: 24, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: BillySpace.sm),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: g.label, style: BillyText.title),
                TextSpan(text: '  ${items.length}개', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (groupTotal != null) MoneyText(groupTotal, size: 17, color: color),
        ]),
      ),
      // 묶음 버튼 — 숨은 메뉴 대신 글자 버튼으로
      Wrap(spacing: BillySpace.xs, children: [
        TextButton.icon(onPressed: () => _renameGroup(g), icon: const Icon(Icons.edit_outlined, size: 20), label: const Text('이름 바꾸기')),
        if (items.length > 1)
          TextButton.icon(
            onPressed: () => setState(() => _ordering = ordering ? null : g.code),
            icon: Icon(ordering ? Icons.check_rounded : Icons.swap_vert_rounded, size: 20),
            label: Text(ordering ? '순서 다 바꿨어요' : '순서 바꾸기'),
          ),
        if (items.isEmpty)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: BillyColors.error),
            onPressed: () => _removeGroup(g),
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            label: const Text('묶음 지우기'),
          ),
      ]),
      BillyCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(BillySpace.lg),
              child: Text('항목이 없습니다', style: BillyText.body.copyWith(color: BillyColors.textHint)),
            ),
          for (var k = 0; k < items.length; k++)
            _ItemRow(
              key: ValueKey(items[k].code),
              item: items[k],
              color: color,
              calc: explainItem(items[k], plan, calc, units),
              diff: _itemDiff(items[k], calc, saved),
              ordering: ordering,
              onTap: () => _editItem(item: items[k]),
              onUp: k == 0 ? null : () => _move(items[k], -1),
              onDown: k == items.length - 1 ? null : () => _move(items[k], 1),
            ),
          if (!ordering)
            InkWell(
              onTap: () => _editItem(group: g.code),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: BillySpace.lg, vertical: BillySpace.lg),
                child: Row(children: [
                  const Icon(Icons.add_circle_outline_rounded, size: 24, color: BillyColors.primary),
                  const SizedBox(width: BillySpace.sm),
                  Flexible(child: Text('${g.label}에 항목 추가', style: BillyText.bodyStrong.copyWith(color: BillyColors.primary))),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }

  /// 고친 뒤 이 항목 건물 합계가 얼마나 바뀌었나(새 항목이면 그 금액). 안 고쳤으면 null.
  double? _itemDiff(PlanItem item, PreviewV2? calc, PreviewV2? saved) {
    if (!_dirty || calc == null || saved == null) return null;
    final now = calc.itemTotal(item.code)?.allocated;
    if (now == null) return null;
    final before = saved.itemTotal(item.code)?.allocated ?? 0;
    return now - before;
  }

  Widget _rules(PlanDef plan) => BillyCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('끝자리(원 아래) 처리', style: BillyText.bodyStrong),
          const SizedBox(height: BillySpace.xs),
          _Choice(
            selected: plan.roundingMode == 'end',
            title: '소계에서 한 번에 반올림 (예전 계산)',
            detail: '항목마다 반올림하지 않고 묶음 소계에서 반올림합니다. 명세서 줄은 원 단위로 보이고, 소계·합계는 줄의 합에서 끝자리를 버립니다.',
            onTap: () => _changed(() => plan.roundingMode = 'end'),
          ),
          _Choice(
            selected: plan.roundingMode == 'item',
            title: '항목마다 반올림',
            detail: '항목 금액을 원 단위로 반올림해서 더합니다. 명세서 줄을 더하면 소계와 똑같습니다.',
            onTap: () => _changed(() => plan.roundingMode = 'item'),
          ),
          const Divider(height: BillySpace.xxl),
          Text('청구할 호실', style: BillyText.bodyStrong),
          const SizedBox(height: BillySpace.xs),
          _Choice(
            selected: plan.billedUnits == 'with_meters',
            title: '그달 검침한 호실만 (예전 계산)',
            detail: '검침값이 없는 호실은 그달 명세서를 만들지 않습니다.',
            onTap: () => _changed(() => plan.billedUnits = 'with_meters'),
          ),
          _Choice(
            selected: plan.billedUnits == 'all',
            title: '모든 호실',
            detail: '검침이 없어도 모든 호실에 명세서를 만듭니다(사용량은 0).',
            onTap: () => _changed(() => plan.billedUnits = 'all'),
          ),
          const Divider(height: BillySpace.xxl),
          InkWell(
            borderRadius: BorderRadius.circular(BillyRadius.md),
            onTap: () => _editRatio(plan),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: BillySpace.xs),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('사용량 검산 기준', style: BillyText.bodyStrong),
                    Text(keepAll('호실 사용량 합계가 고지서 사용량보다 이만큼 크면 확정을 막습니다(검침값 소수점 빠짐 등). 금액 계산에는 영향이 없습니다.'),
                        style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                  ]),
                ),
                const SizedBox(width: BillySpace.md),
                Text(
                  plan.usageCheckRatio != null ? '${num2(plan.usageCheckRatio!)}배' : (_defaultRatio != null ? '${num2(_defaultRatio!)}배(기본)' : '기본'),
                  style: BillyText.bodyStrong.copyWith(color: BillyColors.primary),
                ),
                const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
              ]),
            ),
          ),
        ]),
      );

  /// 명세서 문구·납기·연체율·끝자리 단위는 명세서 설정에 있다 — 여기서 바로 가게.
  Widget _statementLink() => BillyCard(
        onTap: () => context.go('/b/${context.read<AppProvider>().buildingId}/settings/statement'),
        child: Row(children: [
          const Icon(Icons.description_outlined, color: BillyColors.primary),
          const SizedBox(width: BillySpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('명세서 설정', style: BillyText.bodyStrong),
              Text(keepAll('납부 계좌·납기일·연체율·금액 끝자리 단위·검침일·안내 문구는 여기서 바꿉니다.'),
                  style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
        ]),
      );

  Widget _bottomBar(PlanDef plan) {
    final saved = _savedCalc;
    final diff = _dirty && _hasNumbers && saved != null && saved.units.isNotEmpty ? _draftCalc!.total - saved.total : null;
    final status = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(_dirty ? '저장 안 한 변경이 있어요' : '저장됨 · 항목 ${plan.items.length}개',
          style: BillyText.bodyStrong.copyWith(color: _dirty ? BillyColors.warning : BillyColors.textSecondary)),
      if (diff != null)
        Text('${shortMonth(_sample!)} 건물 합계 ${diff > 0 ? '+' : ''}${wonText(diff)}', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
    ]);
    final buttons = [
      if (_dirty) TextButton.icon(onPressed: _revert, icon: const Icon(Icons.undo_rounded), label: const Text('되돌리기')),
      OutlinedButton(onPressed: _preview, child: const Text('호실별 합계')),
      // 고친 게 없으면 이 요금표를 그대로 다른 달부터 쓰기(복사) — 옛 요금표를 되살릴 길
      FilledButton(onPressed: _save, child: Text(_dirty ? '저장' : '다른 달부터 쓰기')),
    ];
    return Material(
      color: BillyColors.surface,
      child: Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: BillyColors.border))),
        padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.md, BillySpace.gutter, BillySpace.md),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 640) {
              return Row(children: [
                Expanded(child: status),
                for (final b in buttons) ...[const SizedBox(width: BillySpace.sm), b],
              ]);
            }
            // 폰: 위 줄에 상태(+되돌리기), 아래 줄에 큰 버튼 두 개 — 버튼 글이 두 줄로 꺾이지 않게
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [Expanded(child: status), if (_dirty) buttons[0]]),
              const SizedBox(height: BillySpace.sm),
              Row(children: [
                Expanded(child: buttons[_dirty ? 1 : 0]),
                const SizedBox(width: BillySpace.sm),
                Expanded(child: buttons[_dirty ? 2 : 1]),
              ]),
            ]);
          }),
        ),
      ),
    );
  }
}

class _FlowStep extends StatelessWidget {
  final int n;
  final String text;
  const _FlowStep({required this.n, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: BillySpace.sm),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: BillyColors.primarySoft, shape: BoxShape.circle),
            child: Text('$n', style: BillyText.tiny.copyWith(color: BillyColors.primary)),
          ),
          const SizedBox(width: BillySpace.sm),
          Expanded(child: Text(keepAll(text), style: BillyText.caption)),
        ]),
      );
}

/// 둘 중 하나 고르기(설명이 긴 선택지).
class _Choice extends StatelessWidget {
  final bool selected;
  final String title;
  final String detail;
  final VoidCallback onTap;
  const _Choice({required this.selected, required this.title, required this.detail, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(BillyRadius.md),
        onTap: selected ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                size: 20, color: selected ? BillyColors.primary : BillyColors.textHint),
            const SizedBox(width: BillySpace.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: BillyText.body.copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w400)),
                Text(keepAll(detail), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
              ]),
            ),
          ]),
        ),
      );
}

/// 항목 한 줄 — 이름·방식·계산식(실제 숫자)·건물 합계. 누르면 고치기 화면.
/// 순서 바꾸기 중에는 [위로]·[아래로] 버튼이 나온다.
class _ItemRow extends StatelessWidget {
  final PlanItem item;
  final Color color;
  final ItemCalc calc;
  final double? diff;
  final bool ordering;
  final VoidCallback onTap;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  const _ItemRow(
      {super.key, required this.item, required this.color, required this.calc, required this.diff, required this.ordering, required this.onTap, this.onUp, this.onDown});

  @override
  Widget build(BuildContext context) {
    final scope = scopeText(item);
    final monthly = item.cost?.input?.startsWith('IN_') == true;
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: BillySpace.xs, runSpacing: BillySpace.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(item.label.isEmpty ? '(이름 없음)' : item.label, style: BillyText.subtitle),
        if (item.hidden) const StatusChip('명세서에 안 보임'),
        if (scope != null) StatusChip(scope, tone: Tone.info),
        if (monthly) const StatusChip('매달 입력', tone: Tone.warn),
      ]),
      const SizedBox(height: 2),
      Text(calc.chip, style: BillyText.captionStrong.copyWith(color: color)),
      Text(keepAll(calc.formula), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
    ]);
    final amount = Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      calc.total == null ? Text('-', style: BillyText.body.copyWith(color: BillyColors.textHint)) : MoneyText(calc.total!, size: 16),
      if (diff != null && diff!.round() != 0) MoneyText(diff!, size: 13, signed: true, color: diff! > 0 ? BillyColors.error : BillyColors.success),
    ]);
    return Material(
      color: ordering ? BillyColors.surfaceAlt : BillyColors.surface,
      child: InkWell(
        onTap: ordering ? null : onTap,
        child: Container(
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
          padding: const EdgeInsets.fromLTRB(BillySpace.lg, BillySpace.md, BillySpace.sm, BillySpace.md),
          child: Row(children: [
            Expanded(child: info),
            const SizedBox(width: BillySpace.md),
            if (ordering) ...[
              Column(mainAxisSize: MainAxisSize.min, children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(96, 44), padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: onUp,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                  label: const Text('위로'),
                ),
                const SizedBox(height: BillySpace.xs),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(96, 44), padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: onDown,
                  icon: const Icon(Icons.arrow_downward_rounded, size: 20),
                  label: const Text('아래로'),
                ),
              ]),
            ] else ...[
              ConstrainedBox(constraints: const BoxConstraints(minWidth: 80, maxWidth: 120), child: amount),
              const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint, size: 28),
            ],
          ]),
        ),
      ),
    );
  }
}

// ── 항목 고치기 ────────────────────────────────────────────────────────────

IconData _methodIcon(ChargeMethod m) => switch (m) {
      ChargeMethod.areaSplit => Icons.square_foot_rounded,
      ChargeMethod.equalSplit => Icons.view_week_rounded,
      ChargeMethod.usageSplit => Icons.pie_chart_outline_rounded,
      ChargeMethod.unitPrice => Icons.bolt_rounded,
      ChargeMethod.remainder => Icons.call_split_rounded,
      ChargeMethod.fixedPerUnit => Icons.payments_outlined,
      ChargeMethod.percentOf => Icons.percent_rounded,
      ChargeMethod.unitAttr => Icons.home_work_outlined,
      ChargeMethod.direct => Icons.edit_note_rounded,
    };

/// 항목 고치기 화면 — 왼쪽(폰은 위)에서 설정을 바꾸면, 고른 달 숫자로 바로 다시 계산해 호실별 금액을 보여 준다.
/// 결과: (고친 항목, 삭제 여부). 요금표 저장은 앞 화면에서 한다.
class _ItemPage extends StatefulWidget {
  final PlanItem item; // 고칠 사본
  final int? index; // 요금표 안 자리(새 항목이면 null — 맨 끝에 들어간다)
  final PlanDef plan;
  final List<PlanItem> before; // 이 항목보다 앞의 항목(% · 남는 금액이 참조할 수 있는 것)
  final bool isNew;
  final String? sample; // 예시 달
  final PreviewV2? current; // 고치기 전 요금표로 계산한 예시 달(호실별 '변화' 기준)
  const _ItemPage({required this.item, required this.index, required this.plan, required this.before, required this.isNew, this.sample, this.current});

  @override
  State<_ItemPage> createState() => _ItemPageState();
}

class _ItemPageState extends State<_ItemPage> {
  late final PlanItem it = widget.item;
  late final String _originalJson = jsonEncode(widget.item.toJson());
  late final _label = TextEditingController(text: it.label);
  late final _amount = TextEditingController(text: _fmt(it.cost?.amount ?? it.amount));
  late final _rate = TextEditingController(text: it.rate == null ? '' : num2(it.rate! * 100));
  final Map<int, TextEditingController> _perUnit = {};
  late final Map<int, int> _qty;
  late bool _byQty = it.perUnitQty.isNotEmpty;
  late bool _monthly = it.cost?.input != null && (it.method == ChargeMethod.areaSplit || it.method == ChargeMethod.equalSplit);

  PreviewV2? _calc;
  PlanItem? _calcItem;
  PlanDef? _calcPlan;
  bool _loading = false;
  String? _problem;
  int _seq = 0;
  Timer? _timer;

  static String _fmt(double? v) => v == null || v == 0 ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  // 호실별 금액은 0 도 뜻이 있다(그 호실은 안 냄) — 빈칸(=기본 금액)과 구분해 보인다
  static String _fmtKeep0(double? v) => v == null ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

  List<UnitV2> get _units => context.read<AppProvider>().units;

  @override
  void initState() {
    super.initState();
    _qty = {for (final u in context.read<AppProvider>().units) u.unitNumber: it.perUnitQty['${u.unitNumber}'] ?? 1};
    WidgetsBinding.instance.addPostFrameCallback((_) => _recalc());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _label.dispose();
    _amount.dispose();
    _rate.dispose();
    for (final c in _perUnit.values) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) {
    final t = c.text.replaceAll(',', '').replaceAll('원', '').trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  /// 요율은 '2,7' 을 2.7 로 읽는다(쉼표를 지우면 27% 가 됐다).
  double? _rateNum() {
    final t = _rate.text.replaceAll('%', '').replaceAll(',', '.').trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  /// 칸에 뭔가 있는데 숫자가 아님 — 예전엔 조용히 0 이 됐다('15,000원' 은 이제 읽는다).
  bool _bad(TextEditingController c) => c.text.trim().isNotEmpty && _num(c) == null;

  /// 설정을 바꿨다 — 화면을 그리고 잠시 뒤 다시 계산한다.
  void _touch([VoidCallback? f]) {
    setState(f ?? () {});
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), _recalc);
  }

  /// 지금 칸들로 항목을 만든다(원본은 그대로). 잘못된 칸이 있으면 (null, 이유).
  (PlanItem?, String?) _compose() {
    final x = it.copy();
    if (_label.text.trim().isEmpty) return (null, '항목 이름을 넣어 주세요');
    if (_bad(_amount) || _perUnit.values.any(_bad)) return (null, '금액은 숫자로 넣어 주세요(예: 30000)');
    x.label = _label.text.trim();
    switch (x.method) {
      case ChargeMethod.areaSplit:
      case ChargeMethod.equalSplit:
        if (_monthly) {
          x.cost = AmountSource(input: 'IN_${x.code.toUpperCase()}');
          x.amount = null;
        } else {
          x.cost = null;
          x.amount = _num(_amount) ?? 0;
        }
      case ChargeMethod.fixedPerUnit:
        x.amount = _num(_amount) ?? 0;
        // 대수로 받으면 호실별 금액은 쓰지 않는다(금액이 있으면 대수보다 먼저라 헷갈렸다)
        x.perUnit = _byQty ? {} : {for (final e in _perUnit.entries) if (_num(e.value) != null) '${e.key}': _num(e.value)!};
        // 대수로 받기: 모든 호실의 대수를 적어 둔다(어느 호실이 몇 대인지 저장된 값만 봐도 알게)
        x.perUnitQty = _byQty ? {for (final u in _units) '${u.unitNumber}': _qty[u.unitNumber] ?? 1} : {};
        x.cost = null;
      case ChargeMethod.percentOf:
        final r = _rateNum();
        if (r == null) return (null, '요율(%)을 숫자로 넣어 주세요(예: 10, 2.7)');
        // 지운 항목을 가리키던 참조는 버린다(남아 있으면 저장이 계속 실패했다)
        x.refs.removeWhere((c) => !widget.before.any((b) => b.code == c));
        if (x.refs.isEmpty) return (null, '요율을 곱할 항목을 하나 이상 고르세요');
        x.rate = r / 100;
      case ChargeMethod.remainder:
        // 화면 드롭다운에 보이는 항목으로 맞춘다 — 지운 항목을 가리키면 저장이 계속 실패했다
        final prices = widget.before.where((b) => b.method == ChargeMethod.unitPrice).toList();
        if (!prices.any((b) => b.code == x.of)) x.of = prices.firstOrNull?.code;
        if (x.of == null) return (null, "먼저 앞에 '사용량 × 단가' 항목이 있어야 합니다");
      default:
        break;
    }
    // 방식에 안 쓰는 칸은 지운다(서버에 쓰레기 값이 남지 않게)
    if (x.method != ChargeMethod.percentOf) {
      x.refs = [];
      x.rate = null;
    }
    if (x.method != ChargeMethod.remainder) {
      x.of = null;
      x.split = null;
    }
    if (x.method != ChargeMethod.unitPrice) x.usageInput = null;
    if (x.method != ChargeMethod.unitPrice && x.method != ChargeMethod.usageSplit && x.method != ChargeMethod.remainder) x.utility = null;
    if (x.method == ChargeMethod.unitAttr || x.method == ChargeMethod.direct || x.method == ChargeMethod.percentOf) {
      x.cost = null;
      x.amount = null;
    }
    if (x.method != ChargeMethod.fixedPerUnit) {
      x.perUnit = {};
      x.perUnitQty = {};
    }
    return (x, null);
  }

  /// 고친 항목을 넣은 요금표로 예시 달을 계산한다(쓰기 없음).
  Future<void> _recalc() async {
    final month = widget.sample;
    if (month == null || !mounted) return;
    final (x, err) = _compose();
    if (x == null) {
      setState(() => _problem = err);
      return;
    }
    final plan = widget.plan.copy();
    if (widget.index != null) {
      plan.items[widget.index!] = x;
    } else {
      plan.items.add(x);
    }
    final p = context.read<AppProvider>();
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final r = await p.api.previewPlan(p.buildingId!, month, plan);
      if (!mounted || seq != _seq) return;
      setState(() {
        _calc = r;
        _calcItem = x;
        _calcPlan = plan;
        _loading = false;
      });
    } catch (e) {
      if (mounted && seq == _seq) {
        setState(() {
          _problem = errorText(e);
          _loading = false;
        });
      }
    }
  }

  void _apply() {
    final (x, err) = _compose();
    if (x == null) {
      showSnack(context, err!, error: true);
      return;
    }
    Navigator.pop(context, (x, false));
  }

  bool get _changed {
    final (x, _) = _compose();
    return x == null || jsonEncode(x.toJson()) != _originalJson;
  }

  Future<void> _close() async {
    if (_changed && !widget.isNew || (widget.isNew && _label.text.trim().isNotEmpty)) {
      final ok = await confirmAction(context, title: '고친 내용을 버릴까요?', message: '적용하지 않고 닫으면 이 항목에서 바꾼 내용이 사라집니다.', ok: '버리기');
      if (!ok || !mounted) return;
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirmAction(context, title: "'${it.label}' 항목을 지울까요?", message: '요금표에서 빠집니다. 저장하기 전까지는 실제 계산에 쓰이지 않습니다.', ok: '지우기');
    if (ok && mounted) Navigator.pop(context, (null, true));
  }

  void _setMethod(ChargeMethod m) {
    _touch(() {
      it.method = m;
      // 방식마다 필요한 기본값
      switch (m) {
        case ChargeMethod.unitPrice:
          it.utility ??= 'electricity';
          it.cost = AmountSource(input: it.utility == 'water' ? 'W_TOTAL' : 'E_COST');
          it.usageInput = it.utility == 'water' ? 'W_USAGE' : 'E_USAGE';
        case ChargeMethod.usageSplit:
          it.utility ??= 'water';
          it.cost ??= AmountSource(input: it.utility == 'water' ? 'W_TOTAL' : 'E_COST');
        case ChargeMethod.remainder:
          final firstPrice = widget.before.where((x) => x.method == ChargeMethod.unitPrice).firstOrNull;
          it.of = firstPrice?.code;
          it.cost = AmountSource(input: firstPrice?.cost?.input ?? 'E_COST');
          it.split ??= 'area';
        case ChargeMethod.percentOf:
          if (_rate.text.trim().isEmpty) _rate.text = '10';
        default:
          break;
      }
    });
  }

  Future<void> _pickMethod() async {
    Widget section(String title, List<ChargeMethod> ms, BuildContext ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BillySpace.xl, BillySpace.lg, BillySpace.xl, BillySpace.xs),
            child: Text(title, style: BillyText.captionStrong.copyWith(color: BillyColors.textSecondary)),
          ),
          for (final m in ms)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: BillySpace.xl),
              leading: Icon(_methodIcon(m), color: m == it.method ? BillyColors.primary : BillyColors.textSecondary),
              title: Text(m.label, style: BillyText.bodyStrong),
              subtitle: Text(keepAll('${m.help}\n${m.example}'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
              isThreeLine: true,
              trailing: m == it.method ? const Icon(Icons.check_rounded, color: BillyColors.primary) : null,
              onTap: () => Navigator.pop(ctx, m),
            ),
        ]);
    final m = await showModalBottomSheet<ChargeMethod>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.85,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BillySpace.xl, 0, BillySpace.xl, 0),
            child: Text('어떻게 나눌까요?', style: BillyText.title),
          ),
          section('고지서 금액을 호실에 나누기', const [ChargeMethod.unitPrice, ChargeMethod.remainder, ChargeMethod.usageSplit], ctx),
          section('정해 둔 금액을 호실에 나누기', const [ChargeMethod.areaSplit, ChargeMethod.equalSplit], ctx),
          section('호실마다 받는 금액', const [ChargeMethod.fixedPerUnit, ChargeMethod.unitAttr, ChargeMethod.direct], ctx),
          section('다른 항목에 붙는 금액', const [ChargeMethod.percentOf], ctx),
          const SizedBox(height: BillySpace.xl),
        ]),
      ),
    );
    if (m != null && m != it.method) _setMethod(m);
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<AppProvider>().units;
    final ex = explainItem(_calcItem ?? it, _calcPlan ?? widget.plan, _calc, units);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: 88,
          leading: TextButton.icon(onPressed: _close, icon: const Icon(Icons.close_rounded), label: const Text('닫기')),
          title: Text(widget.isNew ? '항목 추가' : '항목 고치기'),
        ),
        // 적용 버튼은 화면 아래 크게 — 위 구석의 작은 버튼은 찾기 어렵다
        bottomNavigationBar: Material(
          color: BillyColors.surface,
          child: Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: BillyColors.border))),
            padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.md, BillySpace.gutter, BillySpace.md),
            child: SafeArea(
              top: false,
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(widget.sample == null ? '건물 합계' : '${shortMonth(widget.sample!)} 이 항목 건물 합계',
                        style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                    ex.total == null ? Text('-', style: BillyText.bodyStrong) : Align(alignment: Alignment.centerLeft, child: MoneyText(ex.total!, size: 19)),
                  ]),
                ),
                const SizedBox(width: BillySpace.md),
                SizedBox(width: 140, child: FilledButton(onPressed: _apply, child: Text(widget.isNew ? '추가하기' : '적용하기'))),
              ]),
            ),
          ),
        ),
        body: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 920;
          final settings = _settings(units);
          final result = _resultPanel(ex, units);
          if (wide) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 11,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(BillySpace.gutter, 0, BillySpace.sm, BillySpace.xxxl),
                      children: settings,
                    ),
                  ),
                  Expanded(
                    flex: 9,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(BillySpace.sm, BillySpace.lg, BillySpace.gutter, BillySpace.xxxl),
                      children: [result],
                    ),
                  ),
                ]),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(BillySpace.gutter, 0, BillySpace.gutter, BillySpace.xxxl),
            children: [
              ContentWidth(
                max: 720,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: BillySpace.md),
                  _summaryStrip(ex),
                  ...settings,
                  const SizedBox(height: BillySpace.xl),
                  result,
                ]),
              ),
            ],
          );
        }),
      ),
    );
  }

  /// 폰 화면 맨 위 — 고칠 때마다 바뀌는 건물 합계와 계산식 한 줄.
  Widget _summaryStrip(ItemCalc ex) => Container(
        padding: const EdgeInsets.all(BillySpace.md),
        decoration: BoxDecoration(color: BillyColors.primarySoft, borderRadius: BorderRadius.circular(BillyRadius.md)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.sample == null ? '계산식' : '${shortMonth(widget.sample!)} 기준 건물 합계',
                  style: BillyText.caption.copyWith(color: BillyColors.primaryDark)),
              Text(keepAll(ex.formula), style: BillyText.caption.copyWith(color: BillyColors.primaryDark), maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: BillySpace.md),
          if (_loading)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else if (ex.total != null)
            MoneyText(ex.total!, size: 18, color: BillyColors.primaryDark),
        ]),
      );

  Widget _section(String title, List<Widget> children, {String? subtitle}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle(title, subtitle: subtitle),
        BillyCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
      ]);

  List<Widget> _settings(List<UnitV2> units) {
    final plan = widget.plan;
    return [
      _section('이름과 묶음', [
        TextField(
          controller: _label,
          inputFormatters: [LengthLimitingTextInputFormatter(60)], // 서버가 60자에서 자른다
          decoration: const InputDecoration(labelText: '항목 이름', hintText: '예: 청소비', helperText: '명세서 줄에 이 이름으로 나옵니다'),
          onChanged: (_) => _touch(),
        ),
        const SizedBox(height: BillySpace.md),
        DropdownButtonFormField<String>(
          initialValue: plan.groups.any((g) => g.code == it.group) ? it.group : plan.groups.first.code,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '묶음(명세서 소계)'),
          items: [for (final g in plan.groups) DropdownMenuItem(value: g.code, child: Text(g.label))],
          onChanged: (v) => _touch(() => it.group = v ?? it.group),
        ),
      ]),
      _section('어떻게 나눌까요', [
        InkWell(
          borderRadius: BorderRadius.circular(BillyRadius.md),
          onTap: _pickMethod,
          child: Container(
            padding: const EdgeInsets.all(BillySpace.md),
            decoration: BoxDecoration(border: Border.all(color: BillyColors.border), borderRadius: BorderRadius.circular(BillyRadius.md)),
            child: Row(children: [
              Icon(_methodIcon(it.method), color: BillyColors.primary),
              const SizedBox(width: BillySpace.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.method.label, style: BillyText.bodyStrong),
                  Text(keepAll(it.method.help), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                ]),
              ),
              Text('바꾸기', style: BillyText.captionStrong.copyWith(color: BillyColors.primary)),
            ]),
          ),
        ),
        const SizedBox(height: BillySpace.lg),
        ..._methodFields(units),
      ]),
      _section('대상 호실', subtitle: '켜진 호실에만 받습니다. 뺄 호실은 눌러서 끄세요', [
        Wrap(spacing: BillySpace.xs, runSpacing: BillySpace.xs, children: [
          for (final u in units)
            FilterChip(
              label: Text('${u.unitNumber}호'),
              selected: inScope(it, u.unitNumber),
              onSelected: (on) => _touch(() => it.setInScope(u.unitNumber, on, units.map((x) => x.unitNumber))),
            ),
        ]),
        if (it.scopeOnly.isNotEmpty || it.scopeExclude.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _touch(() {
                it.scopeOnly.clear();
                it.scopeExclude.clear();
              }),
              child: const Text('모든 호실 켜기'),
            ),
          ),
      ]),
      _section('명세서', [
        DropdownButtonFormField<String>(
          initialValue: legalCategories.contains(it.category) ? it.category : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: '법정 관리비 분류', helperText: '상가임대차법 14항목 — 임차인이 요청하면 내역을 줄 때 씁니다'),
          items: [const DropdownMenuItem(value: '', child: Text('(분류 없음)')), for (final c in legalCategories) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) => setState(() => it.category = (v == null || v.isEmpty) ? null : v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('명세서 줄에서 숨기기'),
          subtitle: Text('합계에는 들어갑니다', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
          value: it.hidden,
          onChanged: (v) => setState(() => it.hidden = v),
        ),
      ]),
      if (!widget.isNew) ...[
        const SizedBox(height: BillySpace.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: BillyColors.error),
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('이 항목 지우기'),
          ),
        ),
      ],
    ];
  }

  /// 선택 가능한 월 입력 키(기본 키 + 이 항목 전용 키).
  List<(String, String)> _inputOptions(String? utility) {
    final own = 'IN_${it.code.toUpperCase()}';
    final std = utility == 'water'
        ? const ['W_TOTAL', 'W_SUPPLY', 'W_SEWER', 'W_USAGE']
        : utility == 'electricity'
            ? const ['E_COST', 'E_USAGE']
            : const ['E_COST', 'W_TOTAL'];
    return [for (final k in std) (k, inputLabels[k]!.$1), (own, '이 항목 금액을 매달 입력')];
  }

  List<Widget> _methodFields(List<UnitV2> units) {
    Widget utilityPicker() => SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'electricity', label: Text('전기')), ButtonSegment(value: 'water', label: Text('수도'))],
          selected: {it.utility ?? 'electricity'},
          onSelectionChanged: (s) => _touch(() {
            it.utility = s.first;
            if (it.method == ChargeMethod.unitPrice) {
              it.cost = AmountSource(input: s.first == 'water' ? 'W_TOTAL' : 'E_COST');
              it.usageInput = s.first == 'water' ? 'W_USAGE' : 'E_USAGE';
            }
          }),
        );
    Widget inputPicker(String label, String? value, ValueChanged<String> onChanged, {String? utility, String? helper}) {
      final opts = _inputOptions(utility);
      final v = opts.any((o) => o.$1 == value) ? value : null;
      return DropdownButtonFormField<String>(
        initialValue: v,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, helperText: helper),
        items: [for (final o in opts) DropdownMenuItem(value: o.$1, child: Text(o.$2))],
        onChanged: (x) => x == null ? null : _touch(() => onChanged(x)),
      );
    }

    final amountNow = _num(_amount) ?? 0;
    switch (it.method) {
      case ChargeMethod.areaSplit:
      case ChargeMethod.equalSplit:
        return [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('매달 같은 금액')), ButtonSegment(value: true, label: Text('매달 입력'))],
            selected: {_monthly},
            onSelectionChanged: (s) => _touch(() => _monthly = s.first),
          ),
          const SizedBox(height: BillySpace.md),
          if (!_monthly)
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '한 달 전체 금액', suffixText: '원', helperText: '이 금액을 호실에 나눕니다'),
              onChanged: (_) => _touch(),
            )
          else
            Text(keepAll('정산 2단계(고지서) 화면에 이 항목 금액 칸이 생깁니다. 그달 넣은 금액을 나눕니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        ];
      case ChargeMethod.usageSplit:
        return [
          utilityPicker(),
          const SizedBox(height: BillySpace.md),
          if (it.cost?.minusInputs.isNotEmpty == true)
            Text('나눌 금액: ${inputName(it.cost?.input, it)} − (${it.cost!.minusInputs.map((k) => inputName(k, it)).join(' + ')}) — 기존 공동요금 식',
                style: BillyText.caption.copyWith(color: BillyColors.textSecondary))
          else
            inputPicker('나눌 금액(고지서)', it.cost?.input, (x) => it.cost = AmountSource(input: x), utility: it.utility, helper: '정산 2단계에서 그달 넣는 금액'),
        ];
      case ChargeMethod.unitPrice:
        return [
          utilityPicker(),
          const SizedBox(height: BillySpace.md),
          inputPicker('고지서 금액', it.cost?.input, (x) => it.cost = AmountSource(input: x), utility: it.utility),
          const SizedBox(height: BillySpace.md),
          inputPicker('고지서 총 사용량', it.usageInput, (x) => it.usageInput = x, utility: it.utility, helper: '단가 = 고지서 금액 ÷ 고지서 총 사용량'),
        ];
      case ChargeMethod.remainder:
        final prices = widget.before.where((x) => x.method == ChargeMethod.unitPrice).toList();
        return [
          if (prices.isEmpty)
            Text(keepAll("이 항목보다 앞에 '사용량 × 단가' 항목을 먼저 만들어 주세요."), style: BillyText.caption.copyWith(color: BillyColors.error))
          else
            DropdownButtonFormField<String>(
              initialValue: prices.any((x) => x.code == it.of) ? it.of : prices.first.code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '빼는 사용분 항목', helperText: '고지서 금액에서 이 항목(호실 사용분) 합계를 뺀 나머지를 나눕니다'),
              items: [for (final x in prices) DropdownMenuItem(value: x.code, child: Text(x.label))],
              onChanged: (v) => _touch(() => it.of = v),
            ),
          const SizedBox(height: BillySpace.md),
          inputPicker('전체 금액(고지서)', it.cost?.input, (x) => it.cost = AmountSource(input: x)),
          const SizedBox(height: BillySpace.md),
          Text('남는 금액을 나누는 기준', style: BillyText.captionStrong),
          const SizedBox(height: BillySpace.xs),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'area', label: Text('면적')), ButtonSegment(value: 'usage', label: Text('사용량')), ButtonSegment(value: 'equal', label: Text('똑같이'))],
            selected: {it.split ?? 'area'},
            onSelectionChanged: (s) => _touch(() => it.split = s.first),
          ),
        ];
      case ChargeMethod.fixedPerUnit:
        return [
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: _byQty ? '1대당 금액' : '호실마다 금액', suffixText: '원'),
            onChanged: (_) => _touch(),
          ),
          const SizedBox(height: BillySpace.md),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('모두 같은 금액')), ButtonSegment(value: true, label: Text('호실별 대수만큼'))],
            selected: {_byQty},
            onSelectionChanged: (s) => _touch(() => _byQty = s.first),
          ),
          const SizedBox(height: BillySpace.sm),
          if (_byQty) ...[
            Text(keepAll("호실마다 대수를 정하세요. 0대면 그 호실은 내지 않습니다. 명세서에 '${_label.text.trim().isEmpty ? '항목' : _label.text.trim()}(2대)'처럼 보입니다."),
                style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            const SizedBox(height: BillySpace.sm),
            for (final u in units)
              _QtyRow(
                title: u.title,
                qty: _qty[u.unitNumber] ?? 1,
                amount: amountNow * (_qty[u.unitNumber] ?? 1),
                enabled: inScope(it, u.unitNumber),
                onChanged: (v) => _touch(() => _qty[u.unitNumber] = v),
              ),
          ] else
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: it.perUnit.isNotEmpty,
                title: Text('호실별로 다른 금액', style: BillyText.bodyStrong),
                subtitle: Text('비우면 위 금액 · 0이면 그 호실은 안 냄', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                children: [
                  for (final u in units)
                    Padding(
                      padding: const EdgeInsets.only(bottom: BillySpace.sm),
                      child: TextField(
                        controller: _perUnit.putIfAbsent(u.unitNumber, () => TextEditingController(text: _fmtKeep0(it.perUnit['${u.unitNumber}']))),
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: u.title, suffixText: '원', hintText: amountNow == 0 ? null : '${wonText(amountNow)}(기본)'),
                        onChanged: (_) => _touch(),
                      ),
                    ),
                ],
              ),
            ),
        ];
      case ChargeMethod.percentOf:
        final candidates = widget.before.where((x) => x.code != it.code).toList();
        return [
          Text('요율을 곱할 항목', style: BillyText.captionStrong),
          const SizedBox(height: BillySpace.xs),
          if (candidates.isEmpty)
            Text(keepAll('앞에 있는 항목이 없습니다. 이 항목을 대상 항목들 뒤에 두세요.'), style: BillyText.caption.copyWith(color: BillyColors.error))
          else
            Wrap(spacing: BillySpace.xs, runSpacing: BillySpace.xs, children: [
              for (final x in candidates)
                FilterChip(
                  label: Text(x.label),
                  selected: it.refs.contains(x.code),
                  onSelected: (v) => _touch(() => v ? it.refs.add(x.code) : it.refs.remove(x.code)),
                ),
              // 지운 항목(또는 이 항목보다 아래로 간 항목)을 가리키는 참조 — 적용하면 빠진다
              for (final r in it.refs.where((r) => !candidates.any((x) => x.code == r)).toList())
                FilterChip(label: const Text('없는 항목'), selected: true, onSelected: (_) => _touch(() => it.refs.remove(r))),
            ]),
          const SizedBox(height: BillySpace.md),
          TextField(
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '요율', suffixText: '%', helperText: '예: 부가세 10, 전력산업기반기금 2.7'),
            onChanged: (_) => _touch(),
          ),
        ];
      case ChargeMethod.unitAttr:
        return [Text(keepAll("호실 화면 › 호실의 '고정 금액'(화재보험료 등)을 그대로 받습니다. 금액은 호실 화면에서 바꿉니다."), style: BillyText.caption.copyWith(color: BillyColors.textSecondary))];
      case ChargeMethod.direct:
        return [Text(keepAll('정산 2단계(고지서) 화면에서 그달 호실별 금액을 직접 넣습니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary))];
    }
  }

  /// 계산 결과 — 풀이(실제 숫자) + 호실별 금액 표.
  Widget _resultPanel(ItemCalc ex, List<UnitV2> units) {
    final month = widget.sample;
    final before = <int, double?>{
      if (!widget.isNew && (widget.current?.units.isNotEmpty ?? false))
        for (final u in widget.current!.units) u.unitNumber: u.lines.where((l) => l.code == it.code).firstOrNull?.amount,
    };
    final beforeTotal = widget.isNew ? null : widget.current?.itemTotal(it.code)?.allocated;
    final totalDiff = (ex.total != null && beforeTotal != null) ? ex.total! - beforeTotal : null;
    return BillyCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(month == null ? '계산 풀이' : '${shortMonth(month)} 숫자로 계산하면', style: BillyText.subtitle)),
          if (_loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 2),
        Text(keepAll('설정을 바꾸면 바로 다시 계산합니다. 요금표 저장은 앞 화면에서 합니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        const SizedBox(height: BillySpace.md),
        if (_problem != null)
          IssueList([Issue(false, _problem!)])
        else if (_calc != null && _calc!.units.isEmpty)
          IssueList(_calc!.issues.isEmpty ? const [Issue(false, '이 달은 계산할 자료가 없습니다')] : _calc!.issues),
        if (ex.total != null) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('건물 합계', style: BillyText.captionStrong),
            const Spacer(),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              MoneyText(ex.total!, size: 22),
              if (totalDiff != null && totalDiff.round() != 0)
                MoneyText(totalDiff, size: 12, signed: true, color: totalDiff > 0 ? BillyColors.error : BillyColors.success),
            ]),
          ]),
          const SizedBox(height: BillySpace.md),
        ],
        Container(
          padding: const EdgeInsets.all(BillySpace.md),
          decoration: BoxDecoration(color: BillyColors.surfaceAlt, borderRadius: BorderRadius.circular(BillyRadius.md)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var k = 0; k < ex.steps.length; k++) _FlowStep(n: k + 1, text: ex.steps[k]),
          ]),
        ),
        const SizedBox(height: BillySpace.lg),
        _unitTable(ex, before),
      ]),
    );
  }

  Widget _unitTable(ItemCalc ex, Map<int, double?> before) {
    Widget cell(String text, {double width = 88, TextStyle? style, TextAlign align = TextAlign.right}) =>
        SizedBox(width: width, child: Text(text, textAlign: align, style: style ?? BillyText.caption, maxLines: 1, overflow: TextOverflow.ellipsis));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: BillySpace.xs),
        child: Row(children: [
          Expanded(child: Text('호실', style: BillyText.captionStrong)),
          cell(ex.basisLabel, style: BillyText.captionStrong),
          cell('금액', width: 96, style: BillyText.captionStrong),
        ]),
      ),
      const Divider(height: 1),
      for (final r in ex.rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
          child: Row(children: [
            Expanded(
              child: Text(r.title,
                  style: BillyText.caption.copyWith(color: r.status == RowStatus.billed || r.status == RowStatus.unknown ? null : BillyColors.textHint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
            cell(r.basis, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            SizedBox(
              width: 96,
              child: switch (r.status) {
                RowStatus.outOfScope => Text('대상 아님', textAlign: TextAlign.right, style: BillyText.caption.copyWith(color: BillyColors.textHint)),
                RowStatus.notBilled => Text('청구 안 함', textAlign: TextAlign.right, style: BillyText.caption.copyWith(color: BillyColors.textHint)),
                RowStatus.unknown => Text('-', textAlign: TextAlign.right, style: BillyText.caption.copyWith(color: BillyColors.textHint)),
                RowStatus.billed => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    MoneyText(r.amount ?? 0, size: 13),
                    if (before[r.unitNumber] != null && ((r.amount ?? 0) - before[r.unitNumber]!).round() != 0)
                      MoneyText((r.amount ?? 0) - before[r.unitNumber]!, size: 11, signed: true,
                          color: (r.amount ?? 0) > before[r.unitNumber]! ? BillyColors.error : BillyColors.success),
                  ]),
              },
            ),
          ]),
        ),
      if (ex.total != null) ...[
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
          child: Row(children: [
            Expanded(child: Text('합계', style: BillyText.bodyStrong)),
            SizedBox(width: 96, child: MoneyText(ex.total!, size: 14)),
          ]),
        ),
      ],
    ]);
  }
}

/// 호실 대수 한 줄: 호실 · [−] n대 [+] · 금액.
class _QtyRow extends StatelessWidget {
  final String title;
  final int qty;
  final double amount;
  final bool enabled;
  final ValueChanged<int> onChanged;
  const _QtyRow({required this.title, required this.qty, required this.amount, required this.enabled, required this.onChanged});

  @override
  // 호실 이름·금액을 왼쪽에 두 줄로, −/+ 는 오른쪽에 — 폰 폭에서 호실 이름이 '…'로 잘리지 않게
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border, width: 0.6))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: BillyText.bodyStrong.copyWith(color: enabled ? null : BillyColors.textHint), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              if (!enabled)
                Text('대상 아님', style: BillyText.caption.copyWith(color: BillyColors.textHint))
              else
                Text(qty == 0 ? '안 냄' : won(amount), style: BillyText.caption.copyWith(color: qty == 0 ? BillyColors.textHint : BillyColors.textSecondary)),
            ]),
          ),
          if (enabled) ...[
            IconButton(
              tooltip: '한 대 빼기',
              onPressed: qty > 0 ? () => onChanged(qty - 1) : null,
              icon: const Icon(Icons.remove_circle_outline_rounded, size: 32),
            ),
            SizedBox(width: 52, child: Text('$qty대', textAlign: TextAlign.center, style: BillyText.title)),
            IconButton(
              tooltip: '한 대 더하기',
              onPressed: qty < 999 ? () => onChanged(qty + 1) : null,
              icon: const Icon(Icons.add_circle_outline_rounded, size: 32),
            ),
          ],
        ]),
      );
}

/// 호실별 합계 비교 — 고른 달에 지금 요금표와 고친 요금표를 적용한 호실별 금액(아무것도 저장하지 않는다).
class _PreviewSheet extends StatefulWidget {
  final PlanDef plan;
  final String? month;
  const _PreviewSheet({required this.plan, this.month});

  @override
  State<_PreviewSheet> createState() => _PreviewSheetState();
}

class _PreviewSheetState extends State<_PreviewSheet> {
  late String _month = widget.month ?? MonthStepper.shift(context.read<AppProvider>().workingMonth, -1);
  PreviewV2? _now;
  PreviewV2? _draft;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  int _seq = 0; // 달을 빠르게 넘기면 늦게 온 옛 달 응답이 새 달 이름 아래 보였다

  Future<void> _run() async {
    final p = context.read<AppProvider>();
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([p.api.previewMonth(p.buildingId!, _month), p.api.previewPlan(p.buildingId!, _month, widget.plan)]);
      if (!mounted || seq != _seq) return;
      setState(() {
        _now = results[0];
        _draft = results[1];
        _loading = false;
      });
    } catch (e) {
      if (mounted && seq == _seq) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Widget _diff(double? before, double after) => before == null
      ? const SizedBox()
      : MoneyText(after - before, size: 13, signed: true,
          color: after - before == 0 ? BillyColors.textHint : (after > before ? BillyColors.error : BillyColors.success));

  /// 호실별 비교표. 폰처럼 좁으면 '지금' 칸을 호실 이름 아래로 내린다.
  Widget _table(Map<int, double> now, List<UnitBill> draft, bool narrow) {
    final nowTotal = now.values.fold(0.0, (s, v) => s + v);
    Widget row(Widget title, double? before, double after, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
          child: Row(children: [
            Expanded(child: title),
            if (!narrow)
              SizedBox(width: 96, child: before == null ? const Text('-', textAlign: TextAlign.right) : MoneyText(before, size: 13, weight: FontWeight.w400)),
            SizedBox(width: narrow ? 92 : 96, child: MoneyText(after, size: 13)),
            SizedBox(width: narrow ? 80 : 88, child: _diff(before, after)),
          ]),
        );
    Widget title(String text, double? before, {TextStyle? style}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: style ?? BillyText.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (narrow && before != null) Text('지금 ${wonText(before)}', style: BillyText.tiny.copyWith(color: BillyColors.textSecondary, fontWeight: FontWeight.w400)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
        child: Row(children: [
          Expanded(child: Text('호실', style: BillyText.captionStrong)),
          if (!narrow) SizedBox(width: 96, child: Text('지금', textAlign: TextAlign.right, style: BillyText.captionStrong)),
          SizedBox(width: narrow ? 92 : 96, child: Text('바꾸면', textAlign: TextAlign.right, style: BillyText.captionStrong)),
          SizedBox(width: narrow ? 80 : 88, child: Text('차이', textAlign: TextAlign.right, style: BillyText.captionStrong)),
        ]),
      ),
      const Divider(height: 1),
      for (final u in draft) row(title(u.title, now[u.unitNumber]), now[u.unitNumber], u.total),
      const Divider(height: 1),
      row(title('합계', nowTotal, style: BillyText.bodyStrong), nowTotal, _draft!.total),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final now = {for (final u in _now?.units ?? const <UnitBill>[]) u.unitNumber: u.total};
    final draft = _draft?.units ?? const <UnitBill>[];
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BillySpace.xl, 0, BillySpace.xl, BillySpace.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('호실별 합계 비교', style: BillyText.title),
          const SizedBox(height: BillySpace.xs),
          Text(keepAll('고른 달에 지금 쓰는 요금표와 고친 요금표를 적용한 호실별 합계입니다. 저장하지 않습니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
          const SizedBox(height: BillySpace.md),
          Align(
            alignment: Alignment.centerLeft,
            child: MonthStepper(month: _month, dense: true, onChanged: (m) {
              setState(() => _month = m);
              _run();
            }),
          ),
          const SizedBox(height: BillySpace.md),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                    ? ErrorBanner(message: errorText(_error!), onRetry: _run)
                    : LayoutBuilder(
                        builder: (context, c) => ListView(children: [
                          if (_draft != null) IssueList(_draft!.issues),
                          if (draft.isNotEmpty) _table(now, draft, c.maxWidth < 440),
                        ]),
                      ),
          ),
        ]),
      ),
    );
  }
}
