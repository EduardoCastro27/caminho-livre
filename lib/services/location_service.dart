import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Resultado de uma tentativa de obter a localização, com mensagem amigável.
class LocationResult {
  const LocationResult(this.position, [this.error]);

  final Position? position;
  final String? error;

  LatLng? get latLng =>
      position == null ? null : LatLng(position!.latitude, position!.longitude);
}

class LocationService {
  LocationService._();

  /// Centro padrão do mapa enquanto o GPS não responde (Belém, PA).
  static const fallbackCenter = LatLng(-1.4558, -48.4902);

  static Future<String?> ensurePermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'Ative o GPS do aparelho para usar sua localização.';
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return 'Permissão de localização não concedida.';
      }
      if (permission == LocationPermission.deniedForever) {
        return 'A localização está bloqueada. Libere nas configurações do aparelho.';
      }
      return null;
    } catch (_) {
      return 'Não foi possível acessar a localização.';
    }
  }

  static Future<LocationResult> current() async {
    final error = await ensurePermission();
    if (error != null) return LocationResult(null, error);
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LocationResult(position);
    } catch (_) {
      final last = await Geolocator.getLastKnownPosition().catchError(
        (_) => null,
      );
      if (last != null) return LocationResult(last);
      return const LocationResult(null, 'Não foi possível obter sua posição.');
    }
  }

  /// Acompanha a posição. Com [background] (gravação e navegação), no Android
  /// o GPS roda num serviço em primeiro plano com notificação fixa e continua
  /// funcionando com a tela apagada ou com outro app aberto.
  static Stream<Position> follow({
    int distanceFilter = 5,
    String? background,
  }) => Geolocator.getPositionStream(
    locationSettings: background != null && isAndroid
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: distanceFilter,
            intervalDuration: const Duration(seconds: 2),
            foregroundNotificationConfig: ForegroundNotificationConfig(
              notificationTitle: 'Caminho Livre',
              notificationText: background,
              notificationChannelName: 'Gravação e navegação',
              enableWakeLock: true,
              setOngoing: true,
              color: const Color(0xFF5B21B6),
            ),
          )
        : LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: distanceFilter,
          ),
  );

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
