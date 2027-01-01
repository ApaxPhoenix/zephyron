import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/users_group_rounded.dart';
import 'package:zephyron/models/community/community.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/mesh.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/frame/section.dart';

class Huddle extends StatefulWidget {
  const Huddle({super.key});

  @override
  State<Huddle> createState() => _Huddle();
}

class _Huddle extends State<Huddle> {
  final TextEditingController name = TextEditingController();
  final TextEditingController search = TextEditingController();
  final Set<String> chosen = {};
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> create() async {
    if (name.text.trim().isEmpty || chosen.isEmpty) return;
    setState(() => busy = true);
    final navigator = Navigator.of(context);
    try {
      final group = await Mesh.instance.create(name: name.text, group: true);
      for (final peer in chosen) {
        await Mesh.instance.invite(group, peer);
      }
      navigator.pushReplacementNamed(
        '/dashboard/communities/community/channel',
        arguments: {'community': group.id, 'channel': group.general},
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final trustees =
        Courier.instance.roster.values
            .where((item) => item.trusted)
            .where(
              (item) =>
                  query.isEmpty || item.label.toLowerCase().contains(query),
            )
            .toList()
          ..sort((alpha, beta) => alpha.label.compareTo(beta.label));
    final ready = name.text.trim().isNotEmpty && chosen.isNotEmpty && !busy;

    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text('New Group'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              Crest(label: name.text.isEmpty ? '?' : name.text, size: 56),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: name,
                  autofocus: true,
                  maxLength: Community.names,
                  textCapitalization: TextCapitalization.words,
                  decoration: Palette.field(context, 'Group name'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'A private chat for the people you pick. It never shows up in discovery, and anyone in it can invite others or vote someone out.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Heading('Add Trustees', count: chosen.length),
          Seek(
            controller: search,
            hint: 'Search trustees…',
            changed: () => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (trustees.isEmpty)
            const Vacant(
              icon: UsersGroupRoundedBoldDuotoneIcon(),
              text: 'Add trustees first, then you can put them in a group.',
            )
          else
            Group(
              children: [
                for (final trustee in trustees)
                  CheckboxListTile(
                    value: chosen.contains(trustee.address),
                    onChanged: (on) => setState(() {
                      if (on == true) {
                        chosen.add(trustee.address);
                      } else {
                        chosen.remove(trustee.address);
                      }
                    }),
                    secondary: Portrait(address: trustee.address, size: 40),
                    title: Text(trustee.label),
                    checkboxShape: const CircleBorder(),
                    controlAffinity: ListTileControlAffinity.trailing,
                  ),
              ],
            ),
          const SizedBox(height: 28),
          ElevatedButton(
            onPressed: ready ? create : null,
            child: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    chosen.isEmpty
                        ? 'Create Group'
                        : 'Create Group with ${chosen.length}',
                  ),
          ),
          if (chosen.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Each person gets an end-to-end encrypted invitation in your chat with them.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
