import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/guide_service.dart';
import '../services/moderation.dart';
import '../services/photo_tools.dart';
import '../services/profile_service.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'moderation_widgets.dart';

/// Iniciais de um nome, para quando não há foto.
String initialsOf(String name) => name
    .split(' ')
    .where((p) => p.isNotEmpty)
    .take(2)
    .map((p) => p[0].toUpperCase())
    .join();

/// Foto redonda; sem foto, as iniciais no degradê da marca.
class PhotoAvatar extends StatelessWidget {
  const PhotoAvatar({
    super.key,
    required this.name,
    required this.radius,
    this.bytes,
    this.label,
  });

  final String name;
  final double radius;
  final Uint8List? bytes;

  /// Descrição para o leitor de tela. Sem ela, o avatar é decorativo.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final image = bytes;
    final avatar = image == null
        ? GradientAvatar(
            radius: radius,
            child: Text(
              initialsOf(name),
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: radius * 0.62,
              ),
            ),
          )
        : ClipOval(
            child: Image.memory(
              image,
              width: radius * 2,
              height: radius * 2,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          );
    if (label == null) return ExcludeSemantics(child: avatar);
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(child: avatar),
    );
  }
}

/// A própria foto, lida da conta.
class MyPhotoAvatar extends StatelessWidget {
  const MyPhotoAvatar({super.key, required this.radius});

  final double radius;

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final uid = state.user?.uid;
    if (uid == null) {
      return PhotoAvatar(name: state.displayName, radius: radius);
    }
    return StreamBuilder<Uint8List?>(
      stream: ProfileService.photoOf(uid),
      builder: (context, snap) => PhotoAvatar(
        name: state.publicName,
        radius: radius,
        bytes: snap.data,
        label: snap.data == null
            ? 'Você ainda não tem foto de perfil'
            : 'Sua foto de perfil',
      ),
    );
  }
}

/// Foto da outra parte de um pedido. Aparece só com o pedido aceito ou em
/// andamento (as regras conferem). Tocar amplia a foto e permite denunciar.
class RequestPhoto extends StatelessWidget {
  const RequestPhoto({
    super.key,
    required this.request,
    required this.personId,
    required this.name,
    this.radius = 24,
  });

  final GuideRequest request;
  final String personId;
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!request.active) return PhotoAvatar(name: name, radius: radius);
    return StreamBuilder<Uint8List?>(
      stream: ProfileService.requestPhoto(request.id, personId),
      builder: (context, snap) {
        final bytes = snap.data;
        final avatar = PhotoAvatar(name: name, radius: radius, bytes: bytes);
        if (bytes == null) return avatar;
        return Semantics(
          button: true,
          label: 'Foto de $name. Toque para ampliar ou denunciar.',
          child: ExcludeSemantics(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _show(context, bytes),
              child: avatar,
            ),
          ),
        );
      },
    );
  }

  Future<void> _show(BuildContext context, Uint8List bytes) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(
              bytes,
              width: 280,
              height: 280,
              fit: BoxFit.cover,
              semanticLabel: 'Foto de perfil de $name',
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'A foto aparece só enquanto o acompanhamento está aceito ou em '
            'andamento.',
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Navigator.pop(dialog);
            showReportSheet(
              context,
              targetId: personId,
              targetName: name,
              where: 'pedido',
              requestId: request.id,
              initialReason: photoReportReason,
            );
          },
          icon: const Icon(Icons.flag_rounded),
          label: const Text('Denunciar foto'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
}

/// Enviar, trocar ou remover a foto de perfil.
class ProfilePhotoScreen extends StatefulWidget {
  const ProfilePhotoScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const ProfilePhotoScreen()));

  @override
  State<ProfilePhotoScreen> createState() => _ProfilePhotoScreenState();
}

class _ProfilePhotoScreenState extends State<ProfilePhotoScreen> {
  final _picker = ImagePicker();
  Uint8List? _draft;
  var _busy = false;

  String get _uid => AppState.instance.user!.uid;

  Future<void> _pick(ImageSource source) async {
    final state = AppState.instance;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        preferredCameraDevice: CameraDevice.front,
      );
      if (file == null) return;
      setState(() => _busy = true);
      final raw = await file.readAsBytes();
      final ready = kIsWeb
          ? prepareProfilePhoto(raw)
          : await compute(prepareProfilePhoto, raw);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _draft = ready;
      });
      if (ready == null) {
        state.announce(
          'Não foi possível usar essa imagem. Tente outra foto.',
          assistive: !state.isGuideMode,
        );
      } else {
        state.announce(
          'Foto recortada. Confira se seu rosto aparece com clareza.',
          speakIt: false,
          assistive: !state.isGuideMode,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      state.announce(
        'Não foi possível abrir a câmera ou a galeria.',
        assistive: !state.isGuideMode,
      );
    }
  }

  Future<void> _save() async {
    final bytes = _draft;
    if (bytes == null) return;
    final state = AppState.instance;
    setState(() => _busy = true);
    try {
      await ProfileService.savePhoto(
        _uid,
        bytes,
        share: state.profile.visibility.photo,
      );
      state.announce(
        'Foto de perfil salva.',
        speakIt: false,
        assistive: !state.isGuideMode,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      state.announce(
        'Não foi possível salvar a foto agora.',
        assistive: !state.isGuideMode,
      );
    }
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover a foto?'),
        content: const Text(
          'A foto sai da sua conta e dos acompanhamentos em aberto. Você pode '
          'pôr outra quando quiser.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final state = AppState.instance;
    setState(() => _busy = true);
    try {
      await ProfileService.removePhoto(_uid);
      state.announce(
        'Foto removida.',
        speakIt: false,
        assistive: !state.isGuideMode,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      state.announce(
        'Não foi possível remover agora.',
        assistive: !state.isGuideMode,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final big = FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));
    final bigOutline = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Foto de perfil')),
      body: StreamBuilder<Uint8List?>(
        stream: ProfileService.photoOf(_uid),
        builder: (context, snap) {
          final current = snap.data;
          final shown = _draft ?? current;
          return PageBody(
            children: [
              Center(
                child: PhotoAvatar(
                  name: state.publicName,
                  radius: 88,
                  bytes: shown,
                  label: _draft != null
                      ? 'Foto nova, ainda não salva'
                      : current != null
                      ? 'Sua foto de perfil atual'
                      : 'Sem foto de perfil',
                ),
              ),
              const SizedBox(height: 16),
              const SectionTitle('Como tirar uma boa foto'),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Tip(
                        Icons.face_rounded,
                        'Rosto de frente, inteiro e visível.',
                      ),
                      _Tip(
                        Icons.wb_sunny_rounded,
                        'Boa luz, sem sombra no rosto.',
                      ),
                      _Tip(
                        Icons.no_photography_rounded,
                        'Sem óculos escuros, boné ou filtro.',
                      ),
                      _Tip(Icons.person_rounded, 'Só você na foto.'),
                      _Tip(
                        Icons.crop_rounded,
                        'O app recorta e diminui a foto sozinho.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                state.isGuideMode || state.profile.usageMode.canGuide
                    ? 'A foto é opcional. Para guias, a equipe compara a foto '
                          'com a selfie da verificação; com as duas conferidas, '
                          'o perfil pode ganhar o selo de confiança.'
                    : 'A foto é opcional. Só quem tem um acompanhamento aceito '
                          'ou em andamento com você vê a foto.',
              ),
              const SizedBox(height: 16),
              if (_busy)
                const Center(child: CircularProgressIndicator())
              else if (_draft != null) ...[
                Text(
                  'Seu rosto aparece com clareza?',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: big,
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Usar esta foto'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: bigOutline,
                  onPressed: () => setState(() => _draft = null),
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('Escolher outra'),
                ),
              ] else ...[
                FilledButton.icon(
                  style: big,
                  onPressed: () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: Text(
                    current == null ? 'Tirar foto' : 'Tirar outra foto',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: bigOutline,
                  onPressed: () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_rounded),
                  label: const Text('Escolher da galeria'),
                ),
                if (current != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _remove,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Remover foto'),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        ExcludeSemantics(child: Icon(icon, size: 22)),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
