import 'dart:convert';
import 'package:image_picker/image_picker.dart';

/// 갤러리에서 여러 장을 한 번에 골라 base64 리스트로 반환(취소 시 빈 리스트).
Future<List<({String data, String media})>> pickImagesBase64({double maxWidth = 2400}) async {
  final files = await ImagePicker().pickMultiImage(imageQuality: 80, maxWidth: maxWidth);
  final out = <({String data, String media})>[];
  for (final f in files) {
    out.add(await _encode(f));
  }
  return out;
}

Future<({String data, String media})> _encode(XFile file) async {
  final bytes = await file.readAsBytes();
  final media = file.name.toLowerCase().endsWith('.png') ? 'image/png' : (file.mimeType ?? 'image/jpeg');
  return (data: base64Encode(bytes), media: media);
}
