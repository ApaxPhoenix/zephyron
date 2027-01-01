import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:zephyron/app/auth/onboarding/page.dart';
import 'package:zephyron/app/auth/page.dart';
import 'package:zephyron/app/auth/panic/page.dart';
import 'package:zephyron/app/dashboard/chats/group/page.dart';
import 'package:zephyron/app/dashboard/chats/page.dart';
import 'package:zephyron/app/dashboard/chats/peer/call/page.dart';
import 'package:zephyron/app/dashboard/chats/peer/node/page.dart';
import 'package:zephyron/app/dashboard/chats/peer/page.dart';
import 'package:zephyron/app/dashboard/communities/community/channel/page.dart';
import 'package:zephyron/app/dashboard/communities/community/page.dart';
import 'package:zephyron/app/dashboard/communities/create/page.dart';
import 'package:zephyron/app/dashboard/communities/discover/page.dart';
import 'package:zephyron/app/dashboard/communities/page.dart';
import 'package:zephyron/app/dashboard/page.dart';
import 'package:zephyron/app/dashboard/relays/grid/node/page.dart';
import 'package:zephyron/app/dashboard/relays/grid/page.dart';
import 'package:zephyron/app/dashboard/relays/page.dart';
import 'package:zephyron/app/dashboard/settings/duress/page.dart';
import 'package:zephyron/app/dashboard/settings/page.dart';
import 'package:zephyron/app/dashboard/settings/profile/page.dart';
import 'package:zephyron/app/network/middleware/page.dart';
import 'package:zephyron/app/network/page.dart';
import 'package:zephyron/app/network/settings/page.dart';
import 'package:zephyron/app/page.dart';
import 'package:zephyron/models/community/enums.dart';

class Tree {
  static final Map<String, Widget Function(Map<String, dynamic>)> pages = {
    '/': (input) => const Splash(),
    '/auth': (input) => const Auth(),
    '/auth/onboarding': (input) => Onboarding(
      name: input['name'],
      passphrase: input['passphrase'],
      seed: input['seed'],
    ),
    '/auth/panic': (input) => const Panic(),
    '/dashboard': (input) => const Dashboard(),
    '/dashboard/chats': (input) => const Chats(),
    '/dashboard/chats/group': (input) => const Huddle(),
    '/dashboard/chats/peer': (input) =>
        Conversation(id: input['peer'], title: input['name']),
    '/dashboard/chats/peer/call': (input) => Call(peer: input['peer']),
    '/dashboard/chats/peer/node': (input) => Node(id: input['peer']),
    '/dashboard/communities': (input) => const Communities(),
    '/dashboard/communities/community': (input) => Hub(id: input['community']),
    '/dashboard/communities/community/channel': (input) =>
        Board(community: input['community'], channel: input['channel']),
    '/dashboard/communities/create': (input) =>
        Creation(id: input['community']),
    '/dashboard/communities/discover': (input) =>
        Discover(shelf: input['shelf'] ?? Shelf.community),
    '/dashboard/relays': (input) => const Relays(),
    '/dashboard/relays/grid': (input) => const Grid(),
    '/dashboard/relays/grid/node': (input) => Specs(station: input['station']),
    '/dashboard/settings': (input) => const Vault(),
    '/dashboard/settings/duress': (input) => const Decoy(),
    '/dashboard/settings/profile': (input) => const Persona(),
    '/network': (input) => const Network(),
    '/network/middleware': (input) => const Middleware(),
    '/network/settings': (input) => const Settings(),
  };

  static const sheets = {
    '/dashboard/chats/group',
    '/dashboard/communities/create',
    '/dashboard/settings/duress',
    '/network/settings',
  };

  static Route<void>? compose(RouteSettings settings) {
    final page = pages[settings.name];
    if (page == null) return null;
    final input = switch (settings.arguments) {
      final Map<String, dynamic> input => input,
      _ => const <String, dynamic>{},
    };
    return sheets.contains(settings.name)
        ? CupertinoSheetRoute(
            settings: settings,
            scrollableBuilder: (_, controller) => PrimaryScrollController(
              controller: controller,
              child: page(input),
            ),
          )
        : MaterialPageRoute(settings: settings, builder: (_) => page(input));
  }
}
