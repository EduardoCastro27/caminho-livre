import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/services_config.dart';
import '../services/location_service.dart';
import '../services/meeting_service.dart';
import '../widgets/map_layers.dart';

/// Página pública que os contatos de confiança abrem pelo link
/// (`?acompanhar=token`). Não pede login: mostra só nome, guia, destino e a
/// posição enquanto o acompanhamento está ativo.
class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.token});

  final String token;

  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  final _map = MapController();
  late final _doc = LiveShare.doc(widget.token).snapshots();
  LatLng? _centeredOn;

  String _age(DateTime? at) {
    if (at == null) return '';
    final s = DateTime.now().difference(at).inSeconds;
    if (s < 60) return 'há menos de 1 minuto';
    final m = s ~/ 60;
    if (m < 60) return 'há $m ${m == 1 ? 'minuto' : 'minutos'}';
    return 'às ${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Caminho Livre • Trajeto')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _doc,
        builder: (context, snap) {
          if (snap.hasError) {
            return const _Message(
              'Não foi possível abrir este link. Ele pode ter sido digitado '
              'errado.',
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snap.data!.data();
          if (data == null) {
            return const _Message('Link não encontrado ou já apagado.');
          }
          final owner = data['ownerName'] as String? ?? 'A pessoa';
          final guide = data['guideName'] as String? ?? 'o guia';
          final destination = data['destination'] as String? ?? '';
          final active = data['active'] as bool? ?? false;
          final alert = data['alert'] as bool? ?? false;
          final p = data['position'];
          final pos = p is GeoPoint ? LatLng(p.latitude, p.longitude) : null;
          final at = (data['at'] as Timestamp?)?.toDate();
          if (!active) {
            return _Message(
              'O acompanhamento de $owner terminou. A localização não é mais '
              'compartilhada.',
            );
          }
          if (pos != null && pos != _centeredOn) {
            _centeredOn = pos;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              try {
                _map.move(pos, 17);
              } catch (_) {}
            });
          }
          return Column(
            children: [
              if (alert)
                Semantics(
                  liveRegion: true,
                  child: Material(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '$owner pode precisar de ajuda: pediu socorro ou não '
                        'respondeu se estava tudo bem. Tente ligar para '
                        '$owner. Em emergência, ligue 190 ou 192.',
                        style: TextStyle(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Semantics(
                  label: pos == null
                      ? 'Mapa. A posição ainda não chegou.'
                      : 'Mapa com a posição de $owner.',
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: pos ?? LocationService.fallbackCenter,
                      initialZoom: 16,
                    ),
                    children: [
                      osmTiles(),
                      if (pos != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: pos,
                              width: 52,
                              height: 52,
                              alignment: Alignment.topCenter,
                              child: Icon(
                                Icons.person_pin_circle_rounded,
                                size: 52,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                      const RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution(ServicesConfig.tileAttribution),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '$owner está em um acompanhamento com $guide.',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (destination.isNotEmpty) Text('Destino: $destination'),
                      Text(
                        pos == null
                            ? 'Aguardando a primeira posição.'
                            : 'Posição atualizada ${_age(at)}.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
