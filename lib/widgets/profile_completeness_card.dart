import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/profile_completeness.dart';
import '../screens/account_details_screen.dart';
import '../screens/emergency_contacts_screen.dart';
import '../services/profile_service.dart';
import '../state/app_state.dart';
import 'profile_photo.dart';

/// Quanto o perfil está preenchido e um atalho para cada item que falta.
class ProfileCompletenessCard extends StatelessWidget {
  const ProfileCompletenessCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final uid = state.user!.uid;
    final isGuide = state.profile.usageMode.canGuide;
    return StreamBuilder(
      stream: ProfileService.photoOf(uid),
      builder: (context, photo) =>
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: isGuide
                ? FirebaseFirestore.instance
                      .collection('guides')
                      .doc(uid)
                      .snapshots()
                : const Stream.empty(),
            builder: (context, guide) {
              final c = ProfileCompleteness.of(
                hasPhoto: photo.data != null,
                hasPhone: state.profile.phone.trim().isNotEmpty,
                emailVerified: state.user?.emailVerified ?? false,
                contacts: state.contacts.length,
                contactsTested: state.contacts.any((x) => x.testedAt != null),
                isGuide: isGuide,
                verified: guide.data?.data()?['verified'] == true,
              );
              return _CompletenessView(completeness: c);
            },
          ),
    );
  }
}

class _CompletenessView extends StatelessWidget {
  const _CompletenessView({required this.completeness});

  final ProfileCompleteness completeness;

  void _go(BuildContext context, String id) {
    final route = switch (id) {
      'foto' => () => ProfilePhotoScreen.open(context),
      'telefone' => () => AccountDetailsScreen.open(context),
      'contatos' || 'teste' => () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const EmergencyContactsScreen(),
        ),
      ),
      _ => null,
    };
    route?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = completeness;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              c.complete ? 'Perfil completo' : 'Perfil ${c.percent}% completo',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              label: 'Perfil ${c.percent} por cento completo',
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: c.percent / 100,
                    minHeight: 10,
                  ),
                ),
              ),
            ),
            if (!c.complete) ...[
              const SizedBox(height: 8),
              const Text('Para ganhar mais confiança, falta:'),
              for (final item in c.missing)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 56,
                  leading: const Icon(Icons.radio_button_unchecked_rounded),
                  title: Text(
                    item.label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(item.hint),
                  trailing: switch (item.id) {
                    'email' || 'verificacao' => null,
                    _ => const Icon(Icons.chevron_right_rounded),
                  },
                  onTap: switch (item.id) {
                    'email' || 'verificacao' => null,
                    _ => () => _go(context, item.id),
                  },
                ),
              if (c.missing.any((i) => i.id == 'email'))
                const Text(
                  'Confirme o e-mail em Segurança e conta, mais abaixo.',
                ),
              if (c.missing.any((i) => i.id == 'verificacao'))
                const Text(
                  'A verificação fica em Atendimentos > Disponibilidade.',
                ),
            ],
          ],
        ),
      ),
    );
  }
}
