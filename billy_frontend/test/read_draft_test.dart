import 'package:flutter_test/flutter_test.dart';
import 'package:billy_frontend/models/bill.dart';
import 'package:billy_frontend/models/read_draft.dart';
import 'package:billy_frontend/models/read_request.dart';
import 'package:billy_frontend/models/room.dart';
import 'package:billy_frontend/models/v2.dart';

final rooms = [
  Room.fromJson({'roomId': 1, 'measureMachine': '고려-1', 'roomName': '고려'}),
  Room.fromJson({'roomId': 2, 'measureMachine': '', 'roomName': '약국'}),
];
BillInfo bill(int room, {double water = 0, double electricity = 0}) =>
    BillInfo.fromJson({'roomId': room, 'waterMeasure': water, 'electricityMeasure': electricity, 'waterMeterPhoto': 'old-w$room'});
const required = [
  RequiredInput(key: 'E_COST', label: '전체 전기요금', unit: '원'),
  RequiredInput(key: 'W_TOTAL', label: '전체 수도요금', unit: '원'),
];
MeterRead read(int id, String type, double value) => MeterRead(meterId: id, type: type, value: value, photo: 1);

ReadDraft draft(List<ReadRequest> requests, {Map<String, double> inputs = const {}, List<BillInfo> bills = const [], List<BillInfo> last = const []}) =>
    ReadDraft.from(requests: requests, required: required, savedInputs: inputs, rooms: rooms, bills: bills, lastBills: last);

void main() {
  test('전기만 읽었으면 수도는 묻지도 보내지도 않는다(읽는 날이 다르다)', () {
    final d = draft([
      ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [read(1, 'electricity', 120)]),
    ], last: [bill(1, water: 50, electricity: 100)]);
    expect([for (final v in d.values) v.label], ['고려-1 전기']);
    expect(d.toCheck, isEmpty);
    expect(d.meters.single.water, null);
    expect(d.meters.single.electricityPhoto, 'p');
    expect(d.values.single.usage, 20);
  });

  test('검침표에서 빠진 계량기는 빈칸으로 묻는다. 저장돼 있거나 고정 사용량이면 묻지 않는다', () {
    final many = [
      for (var i = 1; i <= 6; i++) Room.fromJson({'roomId': i, 'measureMachine': '계량기$i', 'strictWater': i == 6 ? 4 : 0}),
    ];
    final d = ReadDraft.from(
      requests: [ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [for (var i = 1; i <= 3; i++) read(i, 'water', 60)])],
      required: required,
      savedInputs: const {},
      rooms: many,
      bills: [bill(5, water: 55)],
      lastBills: [for (var i = 1; i <= 6; i++) bill(i, water: 50, electricity: 100)],
    );
    expect([for (final v in d.toCheck) v.label], ['계량기4 수도']);
    expect(d.toCheck.single.blank, true);
  });

  test('나눠 올린 것은 합치고 같은 칸은 나중 사진이 이긴다', () {
    final d = draft([
      ReadRequest(id: 1, status: 'done', photos: const ['a'], readings: [read(2, 'electricity', 110)], invoices: const {'water': InvoiceRead({'W_TOTAL': 9}, [1])}),
      ReadRequest(id: 2, status: 'done', photos: const ['b'], readings: [read(2, 'electricity', 111)], invoices: const {'electricity': InvoiceRead({'E_COST': 7}, [1])}),
    ]);
    expect({for (final e in d.invoices.entries) e.key: e.value.read}, {'E_COST': 7, 'W_TOTAL': 9, 'W_USAGE': null});
    expect(d.meters.single.electricity!.value, 111);
    expect(d.waterPhoto, 'a');
    expect(d.electricityPhotos, ['b']);
  });

  test('서버 점검 말은 그 칸에 붙고, 값을 고치면 새 값으로 다시 본다', () {
    final d = draft([
      ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [read(2, 'electricity', 90)], problems: const ['약국 전기: 지침이 지난달보다 작습니다', '합계가 맞지 않습니다']),
    ], last: [bill(2, electricity: 100)]);
    final v = d.toCheck.single;
    expect(v.remarks, ['지침이 지난달보다 작습니다']);
    expect(v.doubtful, true);
    expect(d.notes, ['합계가 맞지 않습니다']);
    v.ctl.text = '1,010';
    expect(v.doubtful, true); // 소수점 빠짐
    v.ctl.text = '101';
    expect(v.remarks, isEmpty);
    v.ctl.text = '1o1';
    expect(v.missing, true);
  });

  test('저장된 값과 다르면 알리고, 모두 같으면 이미 저장된 것으로 본다', () {
    final request = ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [read(2, 'electricity', 110)]);
    expect(draft([request], bills: [bill(2, electricity: 110)]).alreadySaved, true);
    final d = draft([request], bills: [bill(2, electricity: 108)]);
    expect(d.alreadySaved, false);
    expect(d.toCheck.single.remarks, ['지금 저장된 값은 108입니다']);
  });

  test('같은 표를 두 번 올려도 확인할 곳은 한 번만, 빌리에 없는 계량기는 세지 않는다', () {
    ReadRequest sheet(int id, String why, String note) => ReadRequest(
          id: id,
          status: 'done',
          photos: const ['p'],
          readings: [read(2, 'electricity', 110)],
          warnings: ['약국 전기: $why'],
          leftovers: [Leftover('지하 5,080.19', note)],
        );
    final d = draft([sheet(1, '흐릿함', '빌리에 없는 계량기 (지난달 5014)'), sheet(2, '덧쓴 글씨', '빌리에 없는 계량기')], last: [bill(2, electricity: 100)]);
    expect(d.notes, isEmpty);
    expect(d.toCheck.single.remarks, ['덧쓴 글씨']);
    expect(d.ignored, ['지하 5,080.19']);
    expect(draft([ReadRequest(id: 1, status: 'done', readings: [read(2, 'electricity', 110)], leftovers: const [Leftover('2층 7', '약국일 수도 있음')])]).notes,
        ['넣을 곳을 찾지 못한 값: 2층 7 (약국일 수도 있음)']);
  });
}
