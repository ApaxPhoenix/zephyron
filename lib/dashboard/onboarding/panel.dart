import 'package:flutter/material.dart';

/// The layout every onboarding page shares: a title and a line of text in
/// the middle, set like the unlock screen's, and the buttons at the very
/// bottom, 16 from every edge.
class Panel extends StatelessWidget {
  final String title;
  final String text;

  /// The buttons along the bottom, the main one last.
  final List<Widget> actions;

  /// A quiet way out in the top corner, such as Skip.
  final Widget? corner;

  const Panel({
    super.key,
    required this.title,
    required this.text,
    required this.actions,
    this.corner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                text,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: actions,
                    ),
                  ),
                ],
              ),
              if (corner != null) Positioned(top: 0, right: 0, child: corner!),
            ],
          ),
        ),
      ),
    );
  }
}
