import 'dart:ui' show Rect;
import '../utils/format.dart';

/// 사진 읽기 요청 하나. 어떤 사진을 올려도 답은 같은 모양이다(서버 read-answer.ts 의 ReadAnswer).
class ReadRequest {
  final int id;
  final String status; // queued | reading | done | failed
  final List<String> photos;
  final Map<String, InvoiceRead> invoices; // 'water' | 'electricity' — 읽은 것만
  final List<MeterRead> readings;
  final List<Leftover> leftovers;
  final List<String> problems;
  final List<String> warnings;
  final List<String> unchecked; // 사진에 근거가 안 보여 검산하지 못한 것(틀렸다는 뜻은 아니다)
  final String? error;
  final DateTime? createdAt;

  const ReadRequest({
    required this.id,
    required this.status,
    this.photos = const [],
    this.invoices = const {},
    this.readings = const [],
    this.leftovers = const [],
    this.problems = const [],
    this.warnings = const [],
    this.unchecked = const [],
    this.error,
    this.createdAt,
  });

  bool get waiting => status == 'queued' || status == 'reading';
  bool get done => status == 'done';

  /// 사진 번호(1부터) → 주소.
  String? photoUrl(int? no) => no != null && no >= 1 && no <= photos.length ? photos[no - 1] : null;

  factory ReadRequest.fromJson(Map<String, dynamic> j) {
    final answer = _map(j['answer']);
    final checks = _map(j['checks']);
    final inv = _map(answer['invoices']);
    return ReadRequest(
      id: (j['requestId'] as num).toInt(),
      status: (j['status'] ?? '').toString(),
      photos: _strings(j['photos']),
      invoices: {
        for (final k in const ['water', 'electricity'])
          if (inv[k] is Map) k: InvoiceRead.fromJson(_map(inv[k])),
      },
      readings: [for (final r in _list(answer['readings'])) MeterRead.fromJson(_map(r))],
      leftovers: [
        for (final l in _list(answer['leftovers']).map(_map))
          Leftover([l['label'], if (l['value'] is num) num2((l['value'] as num).toDouble())].where((v) => v != null && '$v'.isNotEmpty).join(' '), l['note']?.toString()),
      ],
      problems: _strings(checks['problems']),
      unchecked: _strings(checks['skipped']),
      warnings: _strings(checks['warnings']),
      error: j['error']?.toString(),
      createdAt: DateTime.tryParse('${j['createdAt']}')?.toLocal(),
    );
  }
}

/// 넣을 칸을 찾지 못한 줄.
class Leftover {
  final String text;
  final String? note;
  const Leftover(this.text, this.note);

  /// 관리비를 따로 매기지 않는 계량기(지하 공용 등) — 읽는 쪽이 이렇게 적는다. 확인할 일이 아니다.
  bool get foreign => note?.startsWith('빌리에 없는') ?? false;
}

class InvoiceRead {
  final Map<String, num> values;
  final List<int> photos;
  final Map<String, (int, Rect)> areas; // 칸 키 → 사진 번호와 적힌 자리
  const InvoiceRead(this.values, this.photos, [this.areas = const {}]);

  factory InvoiceRead.fromJson(Map<String, dynamic> j) => InvoiceRead(
        {
          for (final e in _map(j['values']).entries)
            if (e.value is num) e.key: e.value as num,
        },
        [for (final n in _list(j['photos'])) (n as num).toInt()],
        {
          for (final e in _map(j['areas']).entries)
            if (_box(_map(e.value)['box']) case final box?) e.key: ((_map(e.value)['photo'] as num).toInt(), box),
        },
      );
}

class MeterRead {
  final int meterId;
  final String type; // water | electricity
  final double value;
  final bool unsure;
  final int? photo;
  final Rect? box; // 사진에서 적힌 자리(0~1 비율)
  const MeterRead({required this.meterId, required this.type, required this.value, this.unsure = false, this.photo, this.box});

  factory MeterRead.fromJson(Map<String, dynamic> j) => MeterRead(
        meterId: (j['meterId'] as num).toInt(),
        type: j['type'].toString(),
        value: (j['value'] as num).toDouble(),
        unsure: j['unsure'] == true,
        photo: (j['photo'] as num?)?.toInt(),
        box: _box(j['box']),
      );
}

Rect? _box(Object? v) {
  final n = [for (final x in _list(v)) if (x is num) x.toDouble()];
  return n.length == 4 ? Rect.fromLTWH(n[0], n[1], n[2], n[3]) : null;
}

Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<dynamic> _list(Object? v) => v is List ? v : const [];
List<String> _strings(Object? v) => [for (final s in _list(v)) s.toString()];
