import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:billy_frontend/widgets/photo_crop.dart';

void main() {
  test('적힌 자리를 화면 모양대로 넉넉히 자르고 사진 밖으로 나가지 않는다', () {
    const image = Size(1000, 2000), view = Size(400, 100);
    final mid = PhotoCrop.source(image, const Rect.fromLTWH(0.4, 0.5, 0.2, 0.02), view);
    expect(mid.width / mid.height, closeTo(4, 0.001));
    expect(mid.contains(const Offset(400, 1000)) && mid.contains(const Offset(600, 1040)), true);
    final corner = PhotoCrop.source(image, const Rect.fromLTWH(0.9, 0.98, 0.1, 0.02), view);
    expect(corner.right <= 1000.001 && corner.bottom <= 2000.001, true);
    final whole = PhotoCrop.source(image, const Rect.fromLTWH(0, 0, 1, 1), view);
    expect(whole.width, 1000);
  });
}
