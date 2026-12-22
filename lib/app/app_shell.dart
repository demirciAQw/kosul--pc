import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/question_bank/question_bank_providers.dart';

/// Alt gezinme çubuğu: Bugün, Koç, Defter, Kitaplar, Deneme.
/// Araçlar (analiz, dışa aktarma, koçun değişiklikleri) Ayarlar'dan ve
/// Bugün ekranının üst köşesinden açılır.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(dueCountProvider).value ?? 0;

    Widget badge(IconData icon) =>
        Badge.count(count: due, isLabelVisible: due > 0, child: Icon(icon));

    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        // Aynı sekmeye yeniden basınca o sekmenin başına döner.
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today_rounded),
            label: 'Bugün',
          ),
          const NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: 'Koç',
          ),
          NavigationDestination(
            icon: badge(Icons.collections_bookmark_outlined),
            selectedIcon: badge(Icons.collections_bookmark_rounded),
            label: 'Defter',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded),
            label: 'Kitaplar',
          ),
          const NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Deneme',
          ),
        ],
      ),
    );
  }
}
