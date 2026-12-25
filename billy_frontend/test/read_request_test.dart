import 'package:flutter_test/flutter_test.dart';
import 'package:billy_frontend/models/read_request.dart';

void main() {
  test('읽는 중인 요청은 답이 없어도 읽힌다', () {
    final r = ReadRequest.fromJson({'requestId': 1, 'status': 'queued', 'photos': ['https://a/1.jpg'], 'answer': null, 'checks': null});
    expect(r.waiting, true);
    expect(r.readings, isEmpty);
    expect(r.invoices, isEmpty);
  });

  test('고지서·지침·남은 줄이 섞인 답', () {
    final r = ReadRequest.fromJson({
      'requestId': 2,
      'status': 'done',
      'photos': ['p1', 'p2'],
      'answer': {
        'invoices': {
          'water': {'values': {'W_TOTAL': 1033360, 'W_USAGE': null}, 'evidence': {}, 'photos': [2]},
          'electricity': null,
        },
        'readings': [
          {'meterId': 7, 'type': 'electricity', 'value': 7628.71, 'before': 7502.16, 'photo': 1, 'unsure': true, 'note': null},
        ],
        'leftovers': [
          {'label': '지하', 'value': 5014.57, 'note': '빌리에 없는 계량기'},
        ],
      },
      'checks': {'ok': false, 'problems': ['가'], 'skipped': ['수도 지침 차이'], 'warnings': ['나']},
    });
    expect(r.invoices.keys, ['water']);
    expect(r.invoices['water']!.values, {'W_TOTAL': 1033360}); // 못 읽은 칸은 채우지 않는다
    expect(r.photoUrl(r.invoices['water']!.photos.first), 'p2');
    expect(r.photoUrl(3), null);
    expect(r.readings.single.value, 7628.71);
    expect((r.leftovers.single.text, r.leftovers.single.foreign), ('지하 5,014.57', true));
    expect(r.problems, ['가']);
    expect(r.unchecked, ['수도 지침 차이']);
    expect(r.warnings, ['나']);
  });
}
