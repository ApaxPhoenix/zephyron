import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:zephyron/dashboard/chats/compose.dart';
import 'package:zephyron/dashboard/chats/index.dart';
import 'package:zephyron/dashboard/communities/index.dart';
import 'package:zephyron/dashboard/relays/index.dart';
import 'package:zephyron/dashboard/vault/index.dart';
import 'package:zephyron/enums.dart';
import 'package:zephyron/models/message.dart';
import 'package:zephyron/services/alerts.dart';
import 'package:zephyron/services/courier.dart';
import 'package:zephyron/services/launch.dart';
import 'package:zephyron/services/stage.dart';
import 'package:zephyron/sql/session.dart';
import 'package:zephyron/widgets/avatar.dart';
import 'package:zephyron/widgets/discovery.dart';
import 'dart:developer' as developer;

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _Dashboard();
}

class _Dashboard extends State<Dashboard> {
  Menu screen = Menu.chats;
  StreamSubscription<void>? expiry;
  StreamSubscription<Message>? arrivals;

  /// The last call this screen rang for, so each rings once.
  String? rung;

  @override
  void initState() {
    super.initState();

    final identity = Session.user;
    if (identity == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // Locking keeps the address online, holding what arrives sealed.
        await Courier.instance.stop(keep: true);
        if (!mounted) return;
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/auth', (route) => false);
      });
      return;
    }

    try {
      Courier.instance.start(identity);
      Stage.instance.addListener(ring);
      expiry = Session.expired.stream.listen((_) async {
        // Locking keeps the address online, holding what arrives sealed.
        await Courier.instance.stop(keep: true);
        if (!mounted) return;
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/auth', (route) => false);
      });
      arrivals = Courier.instance.arrivals.stream.listen(announce);
      // Onboarding asks first on a new identity; this covers the rest.
      if (!Alerts.asked) unawaited(Alerts.permit());
      unawaited(Alerts.stand(true));
      Launch.wanted.addListener(follow);
      follow();
    } catch (error) {
      developer.log(
        'Failed to start the messaging courier for the unlocked identity',
        name: 'Dashboard.setup',
        level: 1000,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
  }

  /// Says a message arrived without saying what it says: a banner inside
  /// the app, or a system notification while the app is in the background.
  void announce(Message message) {
    final courier = Courier.instance;
    if (!mounted || !courier.preferences.banners) return;
    if (courier.me.availability == Availability.busy) return;
    final name = courier.roster[message.peer]?.label ?? 'Someone';
    final text = Alerts.count(max(1, courier.unread(message.peer)));
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      unawaited(Alerts.show(Alerts.slot(message.peer), name, text));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Row(
          children: [
            Portrait(address: message.peer, size: 32, presence: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () => Navigator.of(context).pushNamed(
            '/dashboard/chats/message',
            arguments: {'id': message.peer},
          ),
        ),
      ),
    );
  }

  /// Does what the app was opened for once an identity is unlocked: adds
  /// the trustee a zephyron:// link names, or follows an app icon shortcut.
  void follow() {
    final wanted = Launch.wanted.value;
    if (wanted == null) return;
    Launch.wanted.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final courier = Courier.instance;
      // The courier takes the unlocked identity up first, so the sheets
      // can show this identity's own address.
      for (var round = 0; courier.self == null && round < 50; round++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!mounted || courier.self == null) return;
      switch (wanted) {
        case 'code':
          await Discovery.show(
            context,
            address: courier.self!.address,
            name: courier.me.name,
            own: true,
          );
        case 'lock':
          await Session.dispose();
        default:
          final found = wanted == 'trustee' ? null : Courier.parse(wanted);
          if (wanted != 'trustee' && found == null) return;
          final added = await Compose.show(
            context,
            address: found?.address,
            name: found?.name,
          );
          if (added == null || !mounted) return;
          unawaited(
            Navigator.pushNamed(
              context,
              '/dashboard/chats/message',
              arguments: {'id': added.address},
            ),
          );
      }
    });
  }

  /// Shows a call that starts ringing, wherever the person is in the app.
  void ring() {
    final call = Stage.instance.ringing;
    if (call == null || call.id == rung || !mounted) return;
    rung = call.id;
    Navigator.of(context).pushNamed('/dashboard/chats/call');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const pages = [Chats(), Communities(), Relays(), Vault()];
    final calm = MediaQuery.disableAnimationsOf(context);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (Session.active) Session.touch();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        // Pages scroll underneath the frosted navigation bar.
        extendBody: true,
        body: Stack(
          children: [
            for (final item in Menu.values)
              AnimatedOpacity(
                opacity: item == screen ? 1.0 : 0.0,
                duration: Duration(milliseconds: calm ? 0 : 180),
                curve: Curves.easeOut,
                child: AnimatedSlide(
                  offset: item == screen
                      ? Offset.zero
                      : const Offset(0.0, 0.015),
                  duration: Duration(milliseconds: calm ? 0 : 220),
                  curve: Curves.easeOutCubic,
                  child: IgnorePointer(
                    ignoring: item != screen,
                    child: TickerMode(
                      enabled: item == screen,
                      child: pages[item.index],
                    ),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: Courier.instance,
          builder: (context, _) {
            final unread = Courier.instance.roster.values
                .where((item) => !item.archived && !item.blocked)
                .fold(
                  0,
                  (total, item) =>
                      total + Courier.instance.unread(item.address),
                );
            final requests = Courier.instance.roster.values
                .where((item) => item.stranger)
                .length;
            final waiting = unread + requests;
            return ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: NavigationBar(
                    backgroundColor: scheme.surface.withValues(alpha: 0.72),
                    selectedIndex: screen.index,
                    onDestinationSelected: (index) =>
                        setState(() => screen = Menu.values[index]),
                    destinations: [
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: waiting > 0,
                          label: Text(waiting > 99 ? '99+' : '$waiting'),
                          child: const Icon(Icons.chat_bubble_outline),
                        ),
                        selectedIcon: Badge(
                          isLabelVisible: waiting > 0,
                          label: Text(waiting > 99 ? '99+' : '$waiting'),
                          child: const Icon(Icons.chat_bubble),
                        ),
                        label: 'Chats',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.diversity_3_outlined),
                        selectedIcon: Icon(Icons.diversity_3),
                        label: 'Communities',
                      ),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: Courier.instance.live.isNotEmpty,
                          label: Text('${Courier.instance.live.length}'),
                          child: const Icon(Icons.hub_outlined),
                        ),
                        selectedIcon: const Icon(Icons.hub),
                        label: 'Network',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings),
                        label: 'Settings',
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    Stage.instance.removeListener(ring);
    Launch.wanted.removeListener(follow);
    expiry?.cancel();
    arrivals?.cancel();
    super.dispose();
  }
}
