import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

Future<bool> saveBytes(String fileName, Uint8List bytes, String mime) async {
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: fileName, mimeType: mime)],
        fileNameOverrides: [fileName],
        subject: 'Meus dados do Via Livre',
      ),
    );
    return result.status != ShareResultStatus.unavailable;
  } catch (_) {
    return false;
  }
}
