import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'photo_consent.dart';

/// 고지서·검침표 사진을 골라 base64 로 반환(취소 시 빈 리스트). 여러 장을 한 번에 고를 수 있다.
/// 사진은 외부 AI 가 읽으므로 처음 한 번 동의를 받는다. 앱에서는 바로 찍을지 고를지 묻는다(웹은 브라우저가 알아서 묻는다).
Future<List<({String data, String media})>> pickImagesBase64(BuildContext context, {double maxWidth = 2400}) async {
  if (!await ensurePhotoConsent(context) || !context.mounted) return const [];
  var camera = false;
  if (!kIsWeb) {
    final picked = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('지금 찍기'), onTap: () => Navigator.pop(sheet, true)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('찍어 둔 사진 고르기'), onTap: () => Navigator.pop(sheet, false)),
        ]),
      ),
    );
    if (picked == null) return const [];
    camera = picked;
  }
  final picker = ImagePicker();
  final files = camera
      ? [?await picker.pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: maxWidth)]
      : await picker.pickMultiImage(imageQuality: 80, maxWidth: maxWidth);
  return [for (final f in files) await _encode(f)];
}

Future<({String data, String media})> _encode(XFile file) async {
  final bytes = await file.readAsBytes();
  final media = file.name.toLowerCase().endsWith('.png') ? 'image/png' : (file.mimeType ?? 'image/jpeg');
  return (data: base64Encode(bytes), media: media);
}
