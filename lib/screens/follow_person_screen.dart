import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config/services_config.dart';
import '../services/geo.dart';
import '../services/guide_service.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guide_widgets.dart';
import '../widgets/map_layers.dart';

/// O guia acompanha no mapa a posição que a pessoa atendida compartilha.
class FollowPersonScreen extends StatefulWidget {
  const FollowPersonScreen({super.key, required this.request});

  final GuideRequest request;

  static Future<void> open(BuildContext context, GuideRequest request) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FollowPersonScreen(request: request),
        ),
      );

  @override
  State<FollowPersonScreen> createState() => _FollowPersonScreenState();
}

class _FollowPersonScreenState extends State<FollowPersonScreen> {
  final _map = MapController();
  StreamSubscription<Position>? _mine;
  LatLng? _me;
  var _centered = false;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _doc = widget
      .request
      .reference!
      .snapshots();

  @override
  void initState() {
    super.initState();
    _startMine();
  }

  Future<void> _startMine() async {
    final first = await LocationService.current();
    if (!mounted) return;
    if (first.latLng != null) setState(() => _me = first.latLng);
    _mine = LocationService.follow(distanceFilter: 10).listen((p) {
      if (mounted) setState(() => _me = LatLng(p.latitude, p.longitude));
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _mine?.cancel();
    super.dispose();
  }

  String _age(DateTime? at) {
    if (at == null) return 'agora';
    final s = DateTime.now().difference(at).inSeconds;
    if (s < 60) return 'há menos de 1 minuto';
    final m = s ~/ 60;
    return 'há $m ${m == 1 ? 'minuto' : 'minutos'}';
  }

  Future<void> _conclude(GuideRequest r) async {
    final state = AppState.instance;
    try {
      await GuideService.respond(r, 'concluido');
      state.announce(
        'Acompanhamento concluído. Obrigado por ajudar!',
        assistive: false,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      state.announce('Não foi possível concluir agora.', assistive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Acompanhando ${widget.request.requesterName}'),
        actions: const [ContrastButton()],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _doc,
        builder: (context, snap) {
          final r = snap.hasData
              ? GuideRequest.fromDoc(snap.data!)
              : widget.request;
          final person = r.active ? r.requesterLocation : null;
          if (person != null && !_centered) {
            _centered = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              try {
                _map.move(person, 17);
              } catch (_) {}
            });
          }
          final distance = person != null && _me != null
              ? Geo.meters(person, _me!)
              : null;
          return Column(
            children: [
              Expanded(
                child: Semantics(
                  label: person == null
                      ? 'Mapa. A posição da pessoa ainda não está disponível.'
                      : 'Mapa com a posição de ${r.requesterName}'
                            '${distance == null ? '' : ', a ${Geo.spokenDistance(distance)} de você'}.',
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter:
                          person ?? _me ?? LocationService.fallbackCenter,
                      initialZoom: 16,
                    ),
                    children: [
                      osmTiles(),
                      MarkerLayer(
                        markers: [
                          if (_me != null)
                            Marker(
                              point: _me!,
                              width: 30,
                              height: 30,
                              child: const UserLocationMarker(),
                            ),
                          if (person != null)
                            Marker(
                              point: person,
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
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          !r.active
                              ? 'Este acompanhamento foi ${r.statusLabel.toLowerCase()}.'
                              : person == null
                              ? '${r.requesterName} ainda não compartilhou a '
                                    'localização. Combine pelo chat.'
                              : 'Posição atualizada ${_age(r.locationAt)}'
                                    '${distance == null ? '.' : ' • a ${Geo.formatDistance(distance)} de você.'}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        RequestRoute(r),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (person != null)
                              FilledButton.icon(
                                onPressed: () => _map.move(person, 17),
                                icon: const Icon(Icons.center_focus_strong),
                                label: const Text('Centralizar na pessoa'),
                              ),
                            if (r.inProgress && r.requesterPhone.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => callPhone(r.requesterPhone),
                                icon: const Icon(Icons.call_rounded),
                                label: const Text('Ligar'),
                              ),
                            if (r.inProgress)
                              OutlinedButton(
                                onPressed: () => _conclude(r),
                                child: const Text('Concluir'),
                              ),
                          ],
                        ),
                      ],
                    ),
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
