import 'package:flutter/material.dart';

import '../widgets/common.dart';
import '../widgets/sos.dart';
import 'guides_screen.dart';
import 'map_home_screen.dart';
import 'profile_screen.dart';
import 'report_screen.dart';

/// Aba ativa do app principal; outras telas podem trocar de aba por aqui.
final homeTab = ValueNotifier<int>(0);

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _tabs = <Widget>[
    MapHomeScreen(),
    GuidesScreen(),
    ReportScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: homeTab,
      builder: (context, index, _) {
        return Scaffold(
          body: Stack(
            children: [
              IndexedStack(index: index, children: _tabs),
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
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.map_outlined),
                    selectedIcon: Icon(Icons.map_rounded),
                    label: 'Início',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.diversity_3_outlined),
                    selectedIcon: Icon(Icons.diversity_3_rounded),
                    label: 'Guias',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.add_location_alt_outlined),
                    selectedIcon: Icon(Icons.add_location_alt_rounded),
                    label: 'Registrar',
                  ),
                  NavigationDestination(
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
