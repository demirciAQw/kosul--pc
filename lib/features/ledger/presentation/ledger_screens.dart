import 'package:flutter/material.dart';

import 'ledger_views.dart';

/// Koçun değişiklikleri ve geri almada atlananlar (öğrencinin sonradan değiştirdiği satırlar).
class ClaudeChangesScreen extends StatelessWidget {
  const ClaudeChangesScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Koçun değişiklikleri'),
            bottom: const TabBar(tabs: [Tab(text: 'Değişiklikler'), Tab(text: 'Atlananlar')]),
          ),
          body: const TabBarView(children: [ClaudeChangesView(), ConflictsView()]),
        ),
      );
}

class ConflictsScreen extends StatelessWidget {
  const ConflictsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Çakışmalar')),
        body: const ConflictsView(),
      );
}
