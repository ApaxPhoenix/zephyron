import 'package:flutter/material.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/chat/bubble.dart';

class Invitation extends StatefulWidget {
  final Message message;
  final Color foreground;

  final bool mine;
  final BorderRadius radius;

  const Invitation({
    super.key,
    required this.message,
    required this.foreground,
    required this.mine,
    required this.radius,
  });

  @override
  State<Invitation> createState() => _Invitation();
}

class _Invitation extends State<Invitation> {
  bool busy = false;

  Future<void> join() async {
    setState(() => busy = true);
    final navigator = Navigator.of(context);
    try {
      final community = await Mesh.instance.join(widget.message.meta);
      if (community != null) {
        navigator.pushNamed(
          '/dashboard/communities/community',
          arguments: {'community': community.id},
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.message.meta;
    final name = meta['name'] as String? ?? 'Community';
    final about = meta['about'] as String? ?? '';
    final id = meta['community'] as String? ?? '';
    final faded = widget.foreground.withValues(alpha: 0.7);

    return ListenableBuilder(
      listenable: Mesh.instance,
      builder: (context, _) {
        final joined = Mesh.instance.communities.containsKey(id);
        return Wash(
          mine: widget.mine,
          radius: widget.radius,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: 236,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    meta['group'] == true
                        ? 'Group invitation'
                        : 'Community invitation',
                    style: TextStyle(color: faded, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Crest(label: name, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: widget.foreground,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (about.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      about,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: faded, height: 1.3),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (widget.message.mine)
                    Text(
                      'You invited them',
                      style: TextStyle(color: faded, fontSize: 13),
                    )
                  else
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          backgroundColor: joined
                              ? Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest
                              : null,
                          foregroundColor: joined
                              ? Theme.of(context).colorScheme.onSurface
                              : null,
                        ),
                        onPressed: busy
                            ? null
                            : joined
                            ? () => Navigator.pushNamed(
                                context,
                                '/dashboard/communities/community',
                                arguments: {'community': id},
                              )
                            : join,
                        child: Text(
                          busy
                              ? 'Proving you are a person…'
                              : joined
                              ? 'Open'
                              : 'Join',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
