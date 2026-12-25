import 'package:flutter_test/flutter_test.dart';
import 'package:billy_frontend/models/v2.dart';

UnitBill bill(String month, {double paid = 0}) => UnitBill(
    unitNumber: 101, name: 'KT', area: 0, usageElectricity: 0, usageWater: 0, lines: const [], groups: const [], total: 100, month: month, statementId: 1, paidAmount: paid);

void main() {
  test('받은 돈을 적기 시작한 달부터만 못 받은 돈으로 센다', () {
    expect(LedgerV2(statements: [bill('202611'), bill('202610')], usage: const []).owing, isEmpty);
    final l = LedgerV2(statements: [bill('202612'), bill('202611', paid: 100), bill('202611'), bill('202610')], usage: const []);
    expect(l.trackedFrom, '202611');
    expect([for (final s in l.owing) s.month], ['202612', '202611']);
  });
}
