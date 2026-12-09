import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Tamanho máximo da foto de perfil gravada (igual às regras).
const maxProfilePhotoBytes = 150000;

/// Lado da foto de perfil, em pixels.
const profilePhotoSize = 480;

/// Recorta a foto em um quadrado (um pouco acima do centro, onde costuma
/// estar o rosto em fotos em pé), reduz para [size] e comprime em JPEG até
/// caber em [maxBytes]. Devolve `null` se a imagem não abrir ou não couber.
Uint8List? prepareProfilePhoto(
  Uint8List input, {
  int size = profilePhotoSize,
  int maxBytes = maxProfilePhotoBytes,
}) {
  final decoded = img.decodeImage(input);
  if (decoded == null) return null;
  final image = img.bakeOrientation(decoded);
  final side = math.min(image.width, image.height);
  final x = (image.width - side) ~/ 2;
  // Em fotos em pé, o rosto fica no terço de cima.
  final y = ((image.height - side) * 0.3).round();
  final square = img.copyCrop(image, x: x, y: y, width: side, height: side);
  final resized = side > size
      ? img.copyResize(
          square,
          width: size,
          height: size,
          interpolation: img.Interpolation.average,
        )
      : square;
  for (final quality in const [85, 75, 65, 55, 45]) {
    final bytes = img.encodeJpg(resized, quality: quality);
    if (bytes.length <= maxBytes) return bytes;
  }
  return null;
}
