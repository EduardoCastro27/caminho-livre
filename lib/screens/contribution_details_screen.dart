import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../models/indicator.dart';
import '../services/account_service.dart';
import '../services/feedback_service.dart';
import '../services/geo.dart';
import '../services/geohash.dart';
import '../services/outbox.dart';
import '../services/route_service.dart';
import '../services/voice_input_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/contribution.dart';
import '../widgets/map_layers.dart';

/// Detalhamento feito depois da gravação (trecho) ou da marcação (ponto):
/// condições, nível, foto e descrição. Envia direto para o mapa colaborativo.
class ContributionDetailsScreen extends StatefulWidget {
  const ContributionDetailsScreen({super.key, this.line, this.point})
    : assert((line == null) != (point == null));

  /// Trecho gravado caminhando.
  final List<LatLng>? line;

  /// Ponto único (obstáculo isolado).
  final LatLng? point;

  @override
  State<ContributionDetailsScreen> createState() =>
      _ContributionDetailsScreenState();
}

class _ContributionDetailsScreenState extends State<ContributionDetailsScreen> {
  /// Limite seguro para a foto, guardada num documento à parte.
  static const _maxPhotoBytes = 700 * 1024;

  final _description = TextEditingController();
  final _address = TextEditingController();
  final _picker = ImagePicker();

  final Set<ProblemType> _conditions = {};
  IndicatorLevel _level = IndicatorLevel.caution;
  bool _levelChosen = false;
  Uint8List? _photo;
  bool _sending = false;
  bool _dictating = false;
  bool _voiceAvailable = false;

  AppState get _state => AppState.instance;
  bool get _isLine => widget.line != null;
  LatLng get _anchor => widget.point ?? widget.line!.first;
  double get _length =>
      _isLine ? (Geo.cumulative(widget.line!).lastOrNull ?? 0) : 0;

  @override
  void initState() {
    super.initState();
    RouteService().reverse(_anchor).then((address) {
      if (mounted && address != null && _address.text.isEmpty) {
        setState(() => _address.text = address);
      }
    });
    VoiceInput.instance.init().then((ok) {
      if (mounted) setState(() => _voiceAvailable = ok);
    });
  }

  @override
  void dispose() {
    _description.dispose();
    _address.dispose();
    VoiceInput.instance.stop();
    super.dispose();
  }

  void _toggleCondition(String name) {
    final type = ProblemType.byName(name);
    setState(() {
      if (!_conditions.remove(type)) _conditions.add(type);
      // Até a pessoa escolher o nível, sugerimos o mais grave das condições.
      if (!_levelChosen && _conditions.isNotEmpty) {
        _level = ProblemType.suggestedLevel(_conditions);
      }
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 60,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxPhotoBytes) {
        _state.announce(
          'A foto ficou grande demais. Tente outra, mais de perto.',
          tone: AlertTone.warning,
        );
        return;
      }
      if (!mounted) return;
      setState(() => _photo = bytes);
      _state.announce('Foto anexada.', speakIt: false);
    } catch (_) {
      _state.announce('Não foi possível abrir a câmera ou a galeria.');
    }
  }

  Future<void> _dictate() async {
    setState(() => _dictating = true);
    final before = _description.text.trim();
    final text = await VoiceInput.instance.listenOnce(
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 4),
      onPartial: (t) {
        if (!mounted) return;
        _description.text = [before, t].where((s) => s.isNotEmpty).join(' ');
      },
    );
    if (!mounted) return;
    setState(() => _dictating = false);
    if (text == null || text.trim().isEmpty) {
      _description.text = before;
      _state.announce('Não consegui ouvir. Tente de novo.');
    } else {
      _state.announce('Descrição registrada.', speakIt: false);
    }
  }

  /// Ponto do meio do trecho (pela distância), usado no índice de região.
  static LatLng _middle(List<LatLng> line) {
    final cum = Geo.cumulative(line);
    return Geo.pointAt(line, cum, cum.last / 2);
  }

  List<LatLng> _sampled(List<LatLng> points) {
    // O Firestore aceita até 500 pontos por trecho.
    if (points.length <= 500) return points;
    final step = (points.length / 499).ceil();
    return [
      for (var i = 0; i < points.length; i += step) points[i],
      if ((points.length - 1) % step != 0) points.last,
    ];
  }

  Future<void> _send() async {
    if (!_state.isRegistered) {
      _state.announce('Entre na sua conta para enviar o registro.');
      return;
    }
    if (_conditions.isEmpty) {
      _state.announce(
        'Escolha pelo menos uma condição do local.',
        tone: AlertTone.warning,
      );
      return;
    }
    if (Outbox.instance.isFull) {
      _state.announce(
        'Há muitos registros esperando conexão. Conecte-se para enviá-los '
        'antes de registrar outro.',
        tone: AlertTone.warning,
      );
      return;
    }
    setState(() => _sending = true);
    final address = _address.text.trim();
    final conditions = [for (final c in _conditions) c.name];
    final common = <String, dynamic>{
      'address': address.isEmpty ? 'Localização registrada' : address,
      'conditions': conditions,
      'severity': _level.storageValue,
      'description': _description.text.trim(),
      'reporterId': _state.user!.uid,
      'status': 'publicada',
      'hasPhoto': _photo != null,
    };
    final collection = _isLine ? 'segments' : 'occurrences';
    final record = PendingRecord(
      // Id criado no aparelho (funciona sem conexão).
      id: FirebaseFirestore.instance.collection(collection).doc().id,
      collection: collection,
      savedAt: DateTime.now(),
      photo: _photo == null ? null : base64Encode(_photo!),
      data: _isLine
          ? {
              ...common,
              'points': [
                for (final p in _sampled(widget.line!))
                  [p.latitude, p.longitude],
              ],
              'lengthMeters': _length.round(),
              'geohash': Geohash.encode(_middle(widget.line!)),
            }
          : {
              ...common,
              'category': conditions.first,
              'latitude': widget.point!.latitude,
              'longitude': widget.point!.longitude,
              'geohash': Geohash.encode(widget.point!),
            },
    );
    try {
      final result = await Outbox.instance.add(record);
      if (!mounted) return;
      final what = _isLine ? 'Trecho' : 'Ponto';
      switch (result) {
        case SendResult.sent:
          _state.announce(
            '$what enviado! Ele já aparece no mapa em '
            '${_level.colorName.toLowerCase()}. Obrigado!',
            tone: AlertTone.success,
          );
        case SendResult.offline:
          _state.announce(
            '$what guardado no aparelho. Será enviado sozinho quando a '
            'conexão voltar.',
            tone: AlertTone.success,
          );
        case SendResult.quotaFull:
          _state.announce(
            'Você chegou ao limite de ${RecordQuota.perWindow} registros em '
            '24 horas. Este fica guardado e será enviado depois. Obrigado!',
            tone: AlertTone.warning,
          );
        case SendResult.rejected:
          _state.announce(
            'O registro foi recusado pelo servidor. Confira os dados e tente '
            'de novo.',
            tone: AlertTone.warning,
          );
          return;
      }
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isLine ? 'Detalhes do trecho' : 'Detalhes do ponto'),
      ),
      body: PageBody(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          Text(
            'Agora, com calma: como é este ${_isLine ? 'trecho' : 'local'}?',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 190,
              child: Semantics(
                label: _isLine
                    ? 'Mapa do trecho gravado, '
                          '${Geo.spokenDistance(_length)}'
                    : 'Mapa do ponto marcado',
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: _anchor,
                    initialZoom: 17,
                    initialCameraFit: _isLine
                        ? CameraFit.bounds(
                            bounds: boundsOf(widget.line!)!,
                            padding: const EdgeInsets.all(28),
                          )
                        : null,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.none,
                    ),
                  ),
                  children: [
                    osmTiles(),
                    if (_isLine)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: widget.line!,
                            color: scheme.surface,
                            strokeWidth: 11,
                          ),
                          Polyline(
                            points: widget.line!,
                            color: _level.color(context),
                            strokeWidth: 7,
                            pattern: patternFor(_level),
                          ),
                        ],
                      )
                    else
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: widget.point!,
                            width: 44,
                            height: 44,
                            child: LevelPin(level: _level),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_isLine) ...[
            const SizedBox(height: 6),
            Text(
              'Trecho de ${Geo.formatDistance(_length)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 20),
          const SectionTitle(
            '1. O que você encontrou?',
            subtitle: 'Toque em uma ou mais opções.',
          ),
          ChoiceWrap(
            options: [for (final t in ProblemType.all) t.name],
            icons: {for (final t in ProblemType.all) t.name: t.icon},
            isSelected: (name) =>
                _conditions.contains(ProblemType.byName(name)),
            onTap: _toggleCondition,
          ),
          const SizedBox(height: 24),
          SectionTitle(
            '2. Nível de acessibilidade',
            subtitle: _levelChosen || _conditions.isEmpty
                ? null
                : 'Sugerimos pelo que você marcou. Você pode trocar.',
          ),
          LevelPicker(
            value: _level,
            onChanged: (level) => setState(() {
              _level = level;
              _levelChosen = true;
            }),
          ),
          const SizedBox(height: 24),
          const SectionTitle('3. Foto (opcional)'),
          if (_photo != null) ...[
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Semantics(
                    image: true,
                    label: 'Foto anexada',
                    child: Image.memory(
                      _photo!,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: IconButton.filled(
                    tooltip: 'Remover foto',
                    onPressed: () => setState(() => _photo = null),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Câmera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galeria'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Evite fotografar rostos e placas de veículos.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          const SectionTitle('4. Descrição (opcional)'),
          TextField(
            controller: _description,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Conte o que dificulta a passagem',
              hintText: 'Ex.: degrau alto na frente da padaria',
            ),
          ),
          if (_voiceAvailable)
            OutlinedButton.icon(
              onPressed: _dictating ? VoiceInput.instance.stop : _dictate,
              icon: Icon(
                _dictating ? Icons.stop_circle_outlined : Icons.mic_rounded,
              ),
              label: Text(
                _dictating
                    ? 'Ouvindo... toque para parar'
                    : 'Falar a descrição',
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _address,
            maxLength: 180,
            decoration: const InputDecoration(
              labelText: 'Referência do local',
              hintText: 'Ex.: Tv. Humaitá, em frente ao nº 410',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
            ),
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : const Icon(Icons.cloud_upload_rounded, size: 28),
            label: Text(_sending ? 'Enviando...' : 'Enviar para o mapa'),
          ),
          const SizedBox(height: 8),
          Text(
            'O registro aparece no mapa na hora, com a cor escolhida. Outras '
            'pessoas podem confirmar ou contestar depois.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
