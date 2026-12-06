import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/guide_service.dart';

/// Guias cadastrados: a equipe confere cada perfil e dá o selo
/// "Verificado pela equipe", que aparece para quem pede ajuda.
class GuidesSection extends StatelessWidget {
  const GuidesSection({super.key});

  Future<void> _setVerified(
    BuildContext context,
    GuideInfo guide,
    bool verified,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FirebaseFirestore.instance
          .collection('guides')
          .doc(guide.id)
          .update({
            'verified': verified,
            'verifiedAt': verified
                ? FieldValue.serverTimestamp()
                : FieldValue.delete(),
          });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            verified
                ? '${guide.name} agora tem o selo de verificado.'
                : 'Selo retirado de ${guide.name}.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível salvar. Confira se as regras novas foram '
            'publicadas.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('guides')
              .limit(200)
              .snapshots(),
          builder: (context, snap) {
            final guides =
                [
                  for (final d in snap.data?.docs ?? const [])
                    GuideInfo.fromMap(d.id, d.data()),
                ]..sort((a, b) {
                  // Ativos e ainda não verificados primeiro.
                  int rank(GuideInfo g) =>
                      (g.active ? 0 : 2) + (g.verified ? 1 : 0);
                  return rank(a).compareTo(rank(b));
                });
            final waiting = guides.where((g) => g.active && !g.verified).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Guias voluntários',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  waiting == 0
                      ? 'Confira os dados de cada guia antes de dar o selo.'
                      : '$waiting ${waiting == 1 ? 'guia ativo aguarda' : 'guias ativos aguardam'} '
                            'conferência.',
                ),
                const SizedBox(height: 8),
                if (snap.hasError)
                  const Text('Não foi possível carregar os guias.')
                else if (!snap.hasData)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (guides.isEmpty)
                  const Text('Nenhum guia cadastrado ainda.')
                else
                  for (final g in guides) ...[
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${g.name}${g.active ? '' : ' (indisponível)'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (g.region.isNotEmpty) 'Região: ${g.region}',
                          g.ratingLabel,
                          if (g.notes.isNotEmpty) g.notes,
                        ].join('\n'),
                      ),
                      value: g.verified,
                      onChanged: (v) => _setVerified(context, g, v),
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}
