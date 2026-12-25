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
  test('전기만 읽었는데 수도 계량기도 있으면, 수도 칸을 비운 채 묻는다(빈칸이 0 으로 저장되지 않게)', () {
    final d = draft([
      ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [read(1, 'electricity', 120)]),
    ], last: [bill(1, water: 50, electricity: 100)]);
    expect([for (final v in d.values) v.label], ['고려-1 전기', '고려-1 수도']);
    expect(d.toCheck.single.label, '고려-1 수도');
    expect(d.toCheck.single.missing, true);
  });

  test('수도가 이미 저장돼 있으면 묻지 않고 저장값과 사진을 함께 보낸다', () {
    final d = draft([
      ReadRequest(id: 1, status: 'done', photos: const ['p'], readings: [read(1, 'electricity', 120)]),
    ], bills: [bill(1, water: 55)], last: [bill(1, water: 50, electricity: 100)]);
    expect([for (final v in d.values) v.label], ['고려-1 전기']);
    expect(d.meters.single.water!.value, 55);
    expect(d.meters.single.waterPhoto, 'old-w1');
    expect(d.meters.single.electricityPhoto, 'p');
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
}
