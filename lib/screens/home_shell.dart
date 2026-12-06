import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/queries.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/sos.dart';
import 'guide_hub_screen.dart';
import 'guides_screen.dart';
import 'map_home_screen.dart';
import 'profile_screen.dart';
import 'report_screen.dart';

/// Aba ativa do app principal; outras telas podem trocar de aba por aqui.
final homeTab = ValueNotifier<int>(0);

/// Menu inferior de cada perfil: quem é guiado pede ajuda em "Guias"; o guia
/// responde em "Atendimentos". As outras abas são as mesmas.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([state, homeTab]),
      builder: (context, _) {
        final guide = state.isGuideMode;
        final index = homeTab.value;
        return Scaffold(
          body: Stack(
            children: [
              IndexedStack(
                index: index,
                children: [
                  const MapHomeScreen(),
                  if (guide)
                    const GuideHubScreen(key: ValueKey('guide'))
                  else
                    const GuidesScreen(key: ValueKey('assisted')),
                  const ReportScreen(),
                  const ProfileScreen(),
                ],
              ),
              const SosBubble(verticalFraction: .5, startOnRight: false),
            ],
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GradientBar(height: 3),
              NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => homeTab.value = i,
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.map_outlined),
                    selectedIcon: Icon(Icons.map_rounded),
                    label: 'Início',
                  ),
                  if (guide)
                    const NavigationDestination(
                      icon: _PendingBadge(child: Icon(Icons.inbox_outlined)),
                      selectedIcon: _PendingBadge(
                        child: Icon(Icons.inbox_rounded),
                      ),
                      label: 'Atendimentos',
                    )
                  else
                    const NavigationDestination(
                      icon: Icon(Icons.diversity_3_outlined),
                      selectedIcon: Icon(Icons.diversity_3_rounded),
                      label: 'Guias',
                    ),
                  const NavigationDestination(
                    icon: Icon(Icons.add_location_alt_outlined),
                    selectedIcon: Icon(Icons.add_location_alt_rounded),
                    label: 'Registrar',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.person_outline_rounded),
                    selectedIcon: Icon(Icons.person_rounded),
                    label: 'Perfil',
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Número de pedidos aguardando resposta, sobre o ícone de Atendimentos.
class _PendingBadge extends StatefulWidget {
  const _PendingBadge({required this.child});

  final Widget child;

  @override
  State<_PendingBadge> createState() => _PendingBadgeState();
}

class _PendingBadgeState extends State<_PendingBadge> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  @override
  void initState() {
    super.initState();
    final state = AppState.instance;
    if (state.firebaseReady && state.isRegistered) {
      _stream = AppQueries.instance.requestsForMe(state.user!.uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stream = _stream;
    if (stream == null) return widget.child;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        final n = pendingForGuide(snap.data);
        return Badge.count(
          count: n,
          isLabelVisible: n > 0,
          child: Semantics(
            label: n > 0
                ? '$n ${n == 1 ? 'pedido novo' : 'pedidos novos'}'
                : null,
            child: widget.child,
          ),
        );
      },
    );
  }
}
