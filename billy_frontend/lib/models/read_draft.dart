import 'package:flutter/widgets.dart';
import '../utils/format.dart';
import '../utils/meter_check.dart';
import 'bill.dart';
import 'plan.dart' show inputLabels;
import 'read_request.dart';
import 'room.dart';
import 'v2.dart';

/// 결과 화면의 숫자 칸 하나 — 고지서 금액 또는 계량기 지침.
class DraftValue {
  final String label;
  final String unit;

  /// 사진에서 읽은 값(없으면 null)과 지금 저장돼 있는 값(없으면 null).
  final double? read;
  final double? saved;

  /// 지난달 지침(계량기만).
  final double? last;

  /// 읽은 값에 붙은 서버 점검 말. 값을 고치면 더는 맞지 않아 보이지 않는다.
  final List<String> notes;
  final String? photoUrl;
  final TextEditingController ctl = TextEditingController();
  late final String _initial;

  DraftValue({required this.label, required this.unit, this.read, this.saved, this.last, this.notes = const [], this.photoUrl}) {
    final v = read ?? saved;
    _initial = v == null ? '' : num2(v);
    ctl.text = _initial;
  }

  double? get value => double.tryParse(ctl.text.replaceAll(',', '').trim());
  bool get missing => value == null || value! < 0;

  /// 지난달보다 작거나 소수점이 빠진 듯한 지침 — 그대로 저장하면 사용량이 크게 틀린다.
  bool get doubtful {
    final v = value, l = last;
    if (v == null || l == null || l <= 0) return false;
    return v < l || suggestDecimalFix(v, l) != null;
  }

  /// 이 칸 아래 보여 줄 말. 없으면 볼 것이 없는 칸이다.
  List<String> get remarks {
    if (ctl.text.trim().isEmpty) return ['사진에서 찾지 못했습니다. 직접 넣어 주세요'];
    if (missing) return ['숫자만 넣어 주세요 (예: 53206.8)'];
    if (ctl.text == _initial && notes.isNotEmpty) return notes;
    return [
      if (doubtful) value! < last! ? '지난달 ${num2(last)}보다 작습니다' : '지난달 ${num2(last)}보다 너무 큽니다. 소수점이 빠졌나요?',
      if (saved != null && value != saved) '지금 저장된 값은 ${num2(saved)}입니다',
    ];
  }

  void dispose() => ctl.dispose();
}

/// 계량기 하나의 수도·전기 칸. 서버는 둘을 한 번에 저장하므로, 한쪽만 읽었으면 다른 쪽은 저장된 값을 함께 보낸다.
class DraftMeter {
  final Room room;
  final DraftValue? water;
  final DraftValue? electricity;
  final String? waterPhoto;
  final String? electricityPhoto;
  const DraftMeter(this.room, this.water, this.electricity, this.waterPhoto, this.electricityPhoto);
}

/// 사진에서 읽어 아직 저장하지 않은 값 묶음. 여러 번 나눠 올렸으면 합치고, 같은 칸은 나중 사진이 이긴다.
class ReadDraft {
  final List<ReadRequest> requests;
  final Map<String, DraftValue> invoices; // 입력 키(E_COST …) → 칸
  final List<DraftMeter> meters;

  /// 칸에 붙일 수 없는 말(고지서 합계가 안 맞음, 넣을 곳을 찾지 못한 값).
  final List<String> notes;
  final String? waterPhoto;
  final List<String> electricityPhotos;

  /// 처음부터 봐 달라고 할 칸 — 고치는 동안 자리가 바뀌지 않게 한 번만 고른다.
  late final List<DraftValue> toCheck = [for (final v in values) if (v.remarks.isNotEmpty) v];
  late final List<DraftValue> rest = [for (final v in values) if (!toCheck.contains(v)) v];

  ReadDraft._(this.requests, this.invoices, this.meters, this.notes, this.waterPhoto, this.electricityPhotos);

  factory ReadDraft.from({
    required List<ReadRequest> requests, // 옛것부터
    required List<RequiredInput> required,
    required Map<String, double> savedInputs,
    required List<Room> rooms,
    required List<BillInfo> bills,
    required List<BillInfo> lastBills,
  }) {
    final used = <String>{}; // 칸에 붙인 서버 말
    List<String> notesFor(ReadRequest r, String prefix) {
      final own = [for (final m in [...r.problems, ...r.warnings]) if (m.startsWith('$prefix: ')) m];
      used.addAll(own);
      return [for (final m in own) m.substring(prefix.length + 2)];
    }

    // 고지서 — 읽은 고지서마다 요금표가 받는 칸만. 수도 사용량은 계산엔 안 쓰여도 검산에 쓴다.
    final invoices = <String, DraftValue>{};
    String? waterPhoto;
    var electricityPhotos = <String>[];
    for (final (kind, prefix) in const [('electricity', 'E_'), ('water', 'W_')]) {
      final reads = [for (final r in requests) if (r.invoices[kind] != null) (r, r.invoices[kind]!)];
      if (reads.isEmpty) continue;
      final keys = {for (final i in required) if (i.key.startsWith(prefix)) i.key};
      if (kind == 'water' && keys.isNotEmpty) keys.add('W_USAGE');
      for (final key in keys) {
        num? read;
        for (final (_, inv) in reads) {
          read = inv.values[key] ?? read;
        }
        final std = inputLabels[key];
        final input = required.where((i) => i.key == key).firstOrNull;
        final saved = savedInputs[key] ?? 0;
        invoices[key] = DraftValue(label: std?.$1 ?? input?.label ?? key, unit: std?.$2 ?? input?.unit ?? '', read: read?.toDouble(), saved: saved > 0 ? saved : null);
      }
      for (final (r, inv) in reads) {
        final urls = [for (final n in inv.photos) if (r.photoUrl(n) != null) r.photoUrl(n)!];
        if (urls.isEmpty) continue;
        kind == 'water' ? waterPhoto = urls.first : electricityPhotos = urls;
      }
    }

    final billOf = {for (final b in bills) b.roomId: b};
    final lastOf = {for (final b in lastBills) b.roomId: b};
    final meters = <DraftMeter>[];
    for (final room in rooms) {
      (ReadRequest, MeterRead)? find(String type) {
        for (final r in requests.reversed) {
          for (final m in r.readings) {
            if (m.meterId == room.roomId && m.type == type) return (r, m);
          }
        }
        return null;
      }

      final water = find('water'), electricity = find('electricity');
      if (water == null && electricity == null) continue;
      final bill = billOf[room.roomId], last = lastOf[room.roomId];
      DraftValue? value((ReadRequest, MeterRead)? hit, String type, double? saved, double? before) {
        final s = (saved ?? 0) > 0 ? saved : null;
        // 계량기가 없는 쪽(지난달 값도 저장된 값도 없음)은 칸을 만들지 않는다
        if (hit == null && s == null && (before ?? 0) <= 0) return null;
        final label = '${meterName(room)} ${type == 'water' ? '수도' : '전기'}';
        return DraftValue(
          label: label,
          unit: type == 'water' ? 'm³' : 'kWh',
          read: hit?.$2.value,
          saved: s,
          last: before,
          notes: hit == null ? const [] : notesFor(hit.$1, label),
          photoUrl: hit?.$1.photoUrl(hit.$2.photo),
        );
      }

      meters.add(DraftMeter(
        room,
        value(water, 'water', bill?.waterMeasure, last?.waterMeasure),
        value(electricity, 'electricity', bill?.electricityMeasure, last?.electricityMeasure),
        water?.$1.photoUrl(water.$2.photo) ?? bill?.waterMeterPhoto,
        electricity?.$1.photoUrl(electricity.$2.photo) ?? bill?.electricityMeterPhoto,
      ));
    }

    return ReadDraft._(
      requests,
      invoices,
      meters,
      {
        for (final r in requests) ...[
          for (final m in [...r.problems, ...r.warnings]) if (!used.contains(m)) m,
          for (final l in r.leftovers) '넣을 곳을 찾지 못한 값: $l',
        ],
      }.toList(),
      waterPhoto,
      electricityPhotos,
    );
  }

  /// 화면에 보일 칸 — 고지서, 전기 지침, 수도 지침 순. 사진에 없고 이미 저장된 칸은 뺀다.
  List<DraftValue> get values => [
        ...invoices.values,
        for (final m in meters) ?m.electricity,
        for (final m in meters) ?m.water,
      ].where((v) => v.read != null || v.saved == null).toList();

  /// 읽은 값이 모두 이미 저장돼 있다 — 다시 보여 줄 것이 없다.
  bool get alreadySaved => values.every((v) => v.read != null && v.read == v.saved);

  void dispose() {
    for (final v in [...invoices.values, for (final m in meters) ...[?m.electricity, ?m.water]]) {
      v.dispose();
    }
  }
}

/// 계량기 표시 이름 — 같은 호수에 계량기가 여럿이면 계량기 명칭(천리안안과-1)으로 구분한다. 서버 점검 말의 이름과 같다.
String meterName(Room r) => r.measureMachine.isNotEmpty ? r.measureMachine : r.roomName;
