import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/profile_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/profile_photo.dart';

/// O que as outras pessoas veem: foto, resumo de acessibilidade e, para
/// guias, avaliações e região.
class PublicProfileScreen extends StatefulWidget {
  const PublicProfileScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PublicProfileScreen()));

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  var _busy = false;

  Future<void> _set(ProfileVisibility next) async {
    final state = AppState.instance;
    final before = state.profile.visibility;
    final uid = state.user!.uid;
    setState(() => _busy = true);
    state.updateProfile(state.profile.copyWith(visibility: next));
    try {
      if (next.photo != before.photo) {
        final bytes = await ProfileService.loadPhoto(uid);
        if (bytes != null) {
          await ProfileService.savePhoto(uid, bytes, share: next.photo);
        }
      }
      if (next.ratings != before.ratings || next.region != before.region) {
        final guide = FirebaseFirestore.instance.collection('guides').doc(uid);
        if ((await guide.get()).exists) {
          await guide.update({
            'hideRatings': !next.ratings,
            'hideRegion': !next.region,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }
    } catch (_) {
      state.announce(
        'Parte da mudança não foi salva. Tente de novo.',
        assistive: !state.isGuideMode,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final mode = state.profile.usageMode;
    return Scaffold(
      appBar: AppBar(title: const Text('O que os outros veem')),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final v = state.profile.visibility;
          return PageBody(
            children: [
              Card(
                child: ListTile(
                  minTileHeight: 80,
                  leading: const MyPhotoAvatar(radius: 28),
                  title: Text(
                    state.publicName,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    state.profile.nickname.trim().isEmpty
                        ? 'Seu nome completo aparece para os outros.'
                        : 'Os outros veem seu nome social. O nome completo '
                              'fica só para a equipe.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.account_circle_rounded),
                      title: const Text('Foto de perfil'),
                      subtitle: const Text(
                        'Só para quem tem um acompanhamento aceito ou em '
                        'andamento com você.',
                      ),
                      value: v.photo,
                      onChanged: _busy
                          ? null
                          : (x) => _set(v.copyWith(photo: x)),
                    ),
                    if (mode.canBeGuided) ...[
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.accessibility_new_rounded),
                        title: const Text(
                          'Resumo de acessibilidade nos pedidos',
                        ),
                        subtitle: const Text(
                          'Ajuda o guia a se preparar (ex.: cadeira de rodas, '
                          'baixa visão). Desligado, o pedido vai sem ele.',
                        ),
                        value: v.needs,
                        onChanged: _busy
                            ? null
                            : (x) => _set(v.copyWith(needs: x)),
                      ),
                    ],
                    if (mode.canGuide) ...[
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.star_rounded),
                        title: const Text('Avaliações no cartão de guia'),
                        subtitle: const Text(
                          'Escondidas, ainda contam para a ordem da busca e '
                          'para o selo de confiança.',
                        ),
                        value: v.ratings,
                        onChanged: _busy
                            ? null
                            : (x) => _set(v.copyWith(ratings: x)),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.place_rounded),
                        title: const Text('Região no cartão de guia'),
                        subtitle: const Text(
                          'A distância até você continua aparecendo na busca.',
                        ),
                        value: v.region,
                        onChanged: _busy
                            ? null
                            : (x) => _set(v.copyWith(region: x)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Por segurança, algumas coisas aparecem sempre: guias veem se '
                'o e-mail de quem pede ajuda foi confirmado e a nota que '
                'outros guias deram; quem pede ajuda vê se o guia foi '
                'verificado pela equipe. Telefone só depois do encontro '
                'confirmado pelo código. E-mail e endereço nunca aparecem.',
              ),
            ],
          );
        },
      ),
    );
  }
}
