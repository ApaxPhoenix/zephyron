import 'package:flutter/material.dart';

class Entry extends StatelessWidget {
  final String image;
  final String title;
  final String text;

  final VoidCallback? hold;

  final Widget child;

  const Entry({
    super.key,
    required this.image,
    required this.title,
    required this.text,
    required this.child,
    this.hold,
  });

  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.sizeOf(context).height - 480).clamp(104.0, 148.0);

    return Scaffold(
      appBar: Navigator.canPop(context) ? AppBar() : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/images/$image.png',
                    height: size,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onLongPress: hold,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 24),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
