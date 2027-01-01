import 'dart:async';
import 'package:flutter/material.dart';
import 'package:zephyron/services/store/session.dart';

class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _Splash();
}

class _Splash extends State<Splash> {
  static const beliefs = [
    (
      image: 'freedom',
      title: 'Talk freely',
      text:
          'Messages go straight from your phone to theirs, wrapped in layers '
          'by Tor.',
    ),
    (
      image: 'key',
      title: 'You are the key',
      text: 'No email, no phone number, no account. Just a key only you hold.',
    ),
    (
      image: 'direct',
      title: 'Nobody in the middle',
      text: 'There is no central server to shut down, block or subpoena.',
    ),
    (
      image: 'people',
      title: 'For the people',
      text:
          'Whoever you are and wherever you are, you deserve the right to '
          'privacy.',
    ),
    (
      image: 'trail',
      title: 'Go off the grid',
      text: 'Download the map once and find your way without a connection.',
    ),
  ];

  final PageController controller = PageController();
  int index = 0;
  bool known = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      Session.list().then((roster) {
        if (mounted) setState(() => known = roster.isNotEmpty);
      }, onError: (_) {}),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      minimum: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Text(
            'Zephyron',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: PageView(
              controller: controller,
              onPageChanged: (page) => setState(() => index = page),
              children: [
                for (final page in beliefs)
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        children: [
                          Image.asset(
                            'assets/images/${page.image}.png',
                            height: MediaQuery.sizeOf(context).height * 0.3,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(height: 24),
                          Text(
                            page.title,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 10),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Text(
                              page.text,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    height: 1.4,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Semantics(
            label: 'Page ${index + 1} of ${beliefs.length}',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var dot = 0; dot < beliefs.length; dot++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: dot == index ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dot == index
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outline,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Container(
            constraints: const BoxConstraints(maxWidth: 480),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                ElevatedButton(
                  onPressed: () => Navigator.pushNamed(context, '/auth'),
                  child: Text(known ? 'Unlock' : 'Get started'),
                ),
                const SizedBox(height: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.pushNamed(context, '/network'),
                  child: const Text('Offline Chat'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
