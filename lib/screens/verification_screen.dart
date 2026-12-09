import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/guide_service.dart';
import '../services/verification.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Situação da verificação na área do guia, com o caminho para enviar.
class VerificationCard extends StatelessWidget {
  const VerificationCard({super.key, required this.guide});

  final GuideInfo? guide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uid = AppState.instance.user!.uid;
    if (guide?.verified ?? false) {
      final photoOk = guide!.photoVerified;
      return Card(
        color: scheme.secondaryContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              minTileHeight: 64,
              leading: const Icon(Icons.verified_rounded),
              title: Text(
                photoOk
                    ? 'Identidade e foto verificadas pela equipe'
                    : 'Identidade verificada pela equipe',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                photoOk
                    ? 'Quem pede ajuda vê o selo no seu perfil.'
                    : 'Para o selo de confiança, a equipe também compara sua '
                          'foto de perfil com uma selfie.',
              ),
            ),
            if (!photoOk)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StreamBuilder<VerificationInfo>(
                    stream: Verification.of(uid),
                    builder: (context, snap) => snap.data?.sent == true
                        ? const Text('Selfie em análise.')
                        : OutlinedButton.icon(
                            onPressed: () =>
                                VerificationScreen.open(context, guide),
                            icon: const Icon(Icons.face_rounded),
                            label: const Text(
                              'Enviar selfie para conferir a foto',
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return StreamBuilder<VerificationInfo>(
      stream: Verification.of(uid),
      builder: (context, snap) {
        final info = snap.data ?? const VerificationInfo();
        final (title, text) = info.sent
            ? (
                'Documentos em análise',
                'A equipe confere em até alguns dias. Você pode preencher o '
                    'resto do perfil enquanto isso.',
              )
            : info.rejected
            ? (
                'Verificação recusada',
                info.note.isEmpty
                    ? 'Envie fotos mais nítidas do documento e do rosto.'
                    : 'Motivo: ${info.note}',
              )
            : info.approved
            ? (
                'Verifique de novo',
                'Seu nome mudou. Envie um documento com o nome novo e uma '
                    'selfie para voltar a ficar disponível.',
              )
            : (
                'Verifique sua identidade',
                'Para acompanhar pessoas, a equipe confere um documento com '
                    'foto e uma selfie. Só depois disso você pode ficar '
                    'disponível.',
              );
        return Card(
          color: info.sent
              ? scheme.surfaceContainerHighest
              : scheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      info.sent
                          ? Icons.hourglass_top_rounded
                          : Icons.badge_rounded,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(text),
                if (!info.sent) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () => VerificationScreen.open(context, guide),
                      icon: const Icon(Icons.upload_rounded),
                      label: Text(
                        info.rejected
                            ? 'Enviar de novo'
                            : 'Enviar documento e selfie',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// O guia fotografa um documento com foto e o próprio rosto.
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key, this.guide});

  final GuideInfo? guide;

  static Future<void> open(BuildContext context, GuideInfo? guide) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VerificationScreen(guide: guide),
        ),
      );

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  final _picker = ImagePicker();
  final _images = <String, Uint8List>{};
  var _sending = false;

  Future<void> _pick(String kind, ImageSource source) async {
    final state = AppState.instance;
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 60,
        maxWidth: 1280,
        maxHeight: 1280,
        preferredCameraDevice: kind == 'selfie'
            ? CameraDevice.front
            : CameraDevice.rear,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > Verification.maxImageBytes) {
        state.announce(
          'A foto ficou grande demais. Tente de novo, com boa luz.',
          assistive: false,
        );
        return;
      }
      if (mounted) setState(() => _images[kind] = bytes);
    } catch (_) {
      state.announce(
        'Não foi possível abrir a câmera ou a galeria.',
        assistive: false,
      );
    }
  }

  Future<void> _send() async {
    final doc = _images['documento'], selfie = _images['selfie'];
    if (doc == null || selfie == null) return;
    final state = AppState.instance;
    final uid = state.user!.uid;
    setState(() => _sending = true);
    try {
      // O selo vai no perfil de guia, que precisa existir (indisponível).
      if (widget.guide == null) {
        await FirebaseFirestore.instance.collection('guides').doc(uid).set({
          'name': state.publicName,
          'region': '',
          'availability': '',
          'notes': '',
          'skills': <String>[],
          'active': false,
          'serviceRadius': 1000,
          'since': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      await Verification.submit(
        uid: uid,
        name: state.displayName,
        document: doc,
        selfie: selfie,
      );
      state.announce(
        'Documentos enviados. A equipe vai conferir e avisar aqui.',
        assistive: false,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      state.announce(
        'Não foi possível enviar agora. Tente de novo.',
        assistive: false,
      );
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _slot(String kind, String title, String hint, IconData icon) {
    final bytes = _images[kind];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (bytes != null)
                  const Icon(Icons.check_circle_rounded, color: Colors.green),
              ],
            ),
            const SizedBox(height: 4),
            Text(hint),
            if (bytes != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  bytes,
                  height: 160,
                  fit: BoxFit.cover,
                  semanticLabel: title,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _pick(kind, ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: const Text('Tirar foto'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pick(kind, ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_rounded),
                  label: const Text('Escolher da galeria'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _images.length == 2;
    return Scaffold(
      appBar: AppBar(title: const Text('Verificar identidade')),
      body: PageBody(
        children: [
          const Text(
            'Para a segurança de quem é acompanhado, a equipe do Via Livre '
            'confere quem são os guias. Envie a foto de um documento oficial '
            'com foto (RG, CNH ou outro) e uma selfie.',
          ),
          const SizedBox(height: 8),
          const Text(
            'As fotos ficam visíveis só para a equipe e são apagadas assim que '
            'a verificação é aprovada ou recusada.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          _slot(
            'documento',
            'Documento com foto',
            'Frente do documento, inteiro e legível, sem reflexo.',
            Icons.badge_rounded,
          ),
          _slot(
            'selfie',
            'Selfie',
            'Seu rosto de frente, com boa luz, sem óculos escuros ou boné.',
            Icons.face_rounded,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: ready && !_sending ? _send : null,
            icon: const Icon(Icons.send_rounded),
            label: Text(_sending ? 'Enviando...' : 'Enviar para a equipe'),
          ),
        ],
      ),
    );
  }
}
