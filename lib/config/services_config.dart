/// Endereços dos serviços de mapa, busca e rotas.
///
/// Os padrões são os servidores públicos do OpenStreetMap, bons para
/// desenvolvimento, mas que não aceitam uso de produção. Para publicar,
/// aponte para um provedor ou servidor próprio sem mudar o código:
///
/// ```
/// flutter build apk \
///   --dart-define=TILE_URL=https://api.maptiler.com/maps/streets-v2/{z}/{x}/{y}.png?key=SUA_CHAVE \
///   --dart-define=TILE_ATTRIBUTION="MapTiler © OpenStreetMap contributors" \
///   --dart-define=NOMINATIM_URL=https://seu-nominatim.exemplo.com \
///   --dart-define=OSRM_URL=https://seu-osrm.exemplo.com/route/v1/foot
/// ```
///
/// Também é possível juntar tudo num arquivo e usar
/// `--dart-define-from-file=servicos.json` (fora do Git, se tiver chaves).
class ServicesConfig {
  ServicesConfig._();

  static const tileUrl = String.fromEnvironment(
    'TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  static const tileAttribution = String.fromEnvironment(
    'TILE_ATTRIBUTION',
    defaultValue: 'OpenStreetMap contributors',
  );

  /// Nominatim (busca de endereços e endereço do ponto).
  static const nominatimUrl = String.fromEnvironment(
    'NOMINATIM_URL',
    defaultValue: 'https://nominatim.openstreetmap.org',
  );

  /// OSRM com perfil a pé, até o tipo de rota (sem as coordenadas).
  static const osrmUrl = String.fromEnvironment(
    'OSRM_URL',
    defaultValue:
        'https://routing.openstreetmap.de/routed-foot/route/v1/driving',
  );

  /// Overpass (ruas, calçadas e faixas de pedestres do OpenStreetMap), usado
  /// para desenhar os trechos na calçada.
  static const overpassUrl = String.fromEnvironment(
    'OVERPASS_URL',
    defaultValue: 'https://overpass-api.de/api/interpreter',
  );

  /// Servidores tentados em ordem. Com OVERPASS_URL definido, só ele.
  static List<String> get overpassUrls =>
      const bool.hasEnvironment('OVERPASS_URL')
      ? const [overpassUrl]
      : const [
          overpassUrl,
          'https://overpass.private.coffee/api/interpreter',
          'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
        ];

  /// Verdadeiro enquanto o app usa os servidores públicos de teste.
  static bool get usingPublicServers =>
      overpassUrl.contains('overpass-api.de') ||
      tileUrl.contains('tile.openstreetmap.org') ||
      nominatimUrl.contains('nominatim.openstreetmap.org') ||
      osrmUrl.contains('routing.openstreetmap.de');
}
