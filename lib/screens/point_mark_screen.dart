import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../data/queries.dart';
import '../services/duplicate_service.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import '../widgets/map_layers.dart';
import 'contribution_details_screen.dart';

/// Marca um obstáculo isolado (degrau, buraco, poste) em um único ponto.
/// O alfinete fica no centro do mapa; arrastar o mapa ajusta a posição.
class PointMarkScreen extends StatefulWidget {
  const PointMarkScreen({super.key});

  @override
  State<PointMarkScreen> createState() => _PointMarkScreenState();
}

class _PointMarkScreenState extends State<PointMarkScreen> {
  final _map = MapController();
  LatLng? _me;
  bool _locating = true;
  String? _note;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final result = await LocationService.current();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _me = result.latLng ?? _me;
      _note = result.latLng == null
          ? 'Sem GPS: arraste o mapa até o local do obstáculo.'
          : null;
    });
    if (result.latLng != null) {
      try {
        _map.move(result.latLng!, 19);
      } catch (_) {}
    }
  }

  Future<void> _confirm() async {
    LatLng point;
    try {
      point = _map.camera.center;
    } catch (_) {
      point = _me ?? LocationService.fallbackCenter;
    }
    final feed = RegionFeed.instance;
    final choice = await askAboutDuplicates(
      context,
      Duplicates.forPoint(point, feed.reports, feed.segments),
    );
    if (!mounted || choice == DuplicateChoice.cancel) return;
    if (choice == DuplicateChoice.confirmedExisting) {
      Navigator.of(context).pop();
      return;
    }
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ContributionDetailsScreen(point: point),
      ),
    );
    if (sent == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Marcar um ponto')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Semantics(
                    label:
                        'Mapa. O alfinete no centro marca o local do '
                        'obstáculo. Por padrão é a sua posição atual.',
                    child: FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: _me ?? LocationService.fallbackCenter,
                        initialZoom: 18,
                      ),
                      children: [
                        osmTiles(),
                        MarkerLayer(
                          markers: [
                            if (_me != null)
                              Marker(
                                point: _me!,
                                width: 24,
                                height: 24,
                                child: const UserLocationMarker(),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Alfinete fixo no centro: a ponta indica o local.
                  IgnorePointer(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 52),
                        child: Icon(
                          Icons.location_on_rounded,
                          size: 56,
                          color: scheme.primary,
                          shadows: const [
                            Shadow(color: Color(0x66000000), blurRadius: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_locating)
                    const Positioned(
                      top: 12,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Card(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Text('Obtendo sua posição...'),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Material(
              elevation: 8,
              color: scheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _note ??
                          'Fique ao lado do obstáculo. Se precisar, arraste '
                              'o mapa para ajustar o alfinete.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(64),
                        textStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onPressed: _locating ? null : _confirm,
                      icon: const Icon(
                        Icons.add_location_alt_rounded,
                        size: 28,
                      ),
                      label: const Text('Marcar este ponto'),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(kTouchTarget),
                      ),
                      onPressed: _locating
                          ? null
                          : () {
                              _locate();
                              AppState.instance.announce(
                                'Voltando para a sua posição.',
                                speakIt: false,
                              );
                            },
                      icon: const Icon(Icons.my_location_rounded),
                      label: const Text('Voltar para minha posição'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
