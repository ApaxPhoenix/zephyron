import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/chat_round_dots.dart';
import 'package:flutter_solar_icons/bold_duotone/global.dart';
import 'package:flutter_solar_icons/bold_duotone/settings.dart';
import 'package:flutter_solar_icons/bold_duotone/users_group_two_rounded.dart';
import 'package:flutter_solar_icons/linear/chat_round_dots.dart';
import 'package:flutter_solar_icons/linear/global.dart';
import 'package:flutter_solar_icons/linear/settings.dart';
import 'package:flutter_solar_icons/linear/users_group_two_rounded.dart';
import 'package:zephyron/app/dashboard/chats/compose.dart';
import 'package:zephyron/app/dashboard/enums.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/alerts.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/launch.dart';
import 'package:zephyron/services/transport/lora.dart';
import 'package:zephyron/services/media/stage.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/app/tree.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/discovery.dart';
import 'package:zephyron/widgets/frame/sign.dart';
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

  String? rung;

  @override
  void initState() {
    super.initState();

    final identity = Session.user;
    if (identity == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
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
        await Lora.instance.stop();
        await Courier.instance.stop(keep: true);
        if (!mounted) return;
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/auth', (route) => false);
      });
      arrivals = Courier.instance.arrivals.stream.listen((Message message) {
        if (!mounted || !Courier.instance.preferences.banners) return;
        if (Courier.instance.me.availability == Availability.busy) return;
        final name = Courier.instance.roster[message.peer]?.label ?? 'Someone';
        final text = Alerts.count(
          max(1, Courier.instance.unread(message.peer)),
        );
        if (WidgetsBinding.instance.lifecycleState !=
            AppLifecycleState.resumed) {
          unawaited(Alerts.show(Alerts.slot(message.peer), name, text));
          return;
        }
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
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
                '/dashboard/chats/peer',
                arguments: {'peer': message.peer},
              ),
            ),
          ),
        );
      });
      if (!Alerts.asked) unawaited(Alerts.grant());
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

  void follow() {
    final wanted = Launch.wanted.value;
    if (wanted == null) return;
    Launch.wanted.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (
        var round = 0;
        Courier.instance.self == null && round < 50;
        round++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!mounted || Courier.instance.self == null) return;
      switch (wanted) {
        case 'code':
          await Discovery.show(
            context,
            address: Courier.instance.self!.address,
            name: Courier.instance.me.name,
            own: true,
          );
        case 'lock':
          await Session.dispose();
        default:
          final match = wanted == 'trustee' ? null : Courier.parse(wanted);
          if (wanted != 'trustee' && match == null) return;
          final added = await Compose.show(
            context,
            address: match?.address,
            name: match?.name,
          );
          if (added == null || !mounted) return;
          unawaited(
            Navigator.pushNamed(
              context,
              '/dashboard/chats/peer',
              arguments: {'peer': added.address},
            ),
          );
      }
    });
  }

  void ring() {
    final call = Stage.instance.ringing;
    if (call == null || call.id == rung || !mounted) return;
    rung = call.id;
    Navigator.of(context).pushNamed('/dashboard/chats/peer/call');
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.disableAnimationsOf(context);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (Session.active) Session.update();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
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
                      child: Tree.pages['/dashboard/${item.name}']!(const {}),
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
            final pending =
                unread +
                Courier.instance.roster.values
                    .where((item) => item.stranger)
                    .length;
            return Material(
              color: Theme.of(context).colorScheme.surface,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 8),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: SizedBox(
                    height: 60,
                    child: Row(
                      children: [
                        for (final (place, (label, icon, open, count)) in [
                          (
                            'Chats',
                            const ChatRoundDotsLinearIcon(),
                            const ChatRoundDotsBoldDuotoneIcon(),
                            pending,
                          ),
                          const (
                            'Communities',
                            UsersGroupTwoRoundedLinearIcon(),
                            UsersGroupTwoRoundedBoldDuotoneIcon(),
                            0,
                          ),
                          (
                            'Network',
                            const GlobalLinearIcon(),
                            const GlobalBoldDuotoneIcon(),
                            Courier.instance.live.length,
                          ),
                          const (
                            'Settings',
                            SettingsLinearIcon(),
                            SettingsBoldDuotoneIcon(),
                            0,
                          ),
                        ].indexed)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: place == screen.index,
                              child: InkResponse(
                                radius: 40,
                                highlightColor: Colors.transparent,
                                splashColor: Theme.of(
                                  context,
                                ).colorScheme.primary.withValues(alpha: 0.08),
                                onTap: () =>
                                    setState(() => screen = Menu.values[place]),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Badge(
                                      isLabelVisible: count > 0,
                                      backgroundColor: Theme.of(
                                        context,
                                      ).colorScheme.surface,
                                      largeSize: 20,
                                      padding: const EdgeInsets.all(2),
                                      label: Container(
                                        constraints: const BoxConstraints(
                                          minWidth: 16,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          count > 99 ? '99+' : '$count',
                                        ),
                                      ),
                                      child: AnimatedSwitcher(
                                        duration: Duration(
                                          milliseconds:
                                              MediaQuery.disableAnimationsOf(
                                                context,
                                              )
                                              ? 0
                                              : 160,
                                        ),
                                        child: Sign(
                                          place == screen.index ? open : icon,
                                          key: ValueKey(place == screen.index),
                                          size: 26,
                                          color: place == screen.index
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primary
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: place == screen.index
                                                  ? Theme.of(
                                                      context,
                                                    ).colorScheme.primary
                                                  : Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                              fontWeight: place == screen.index
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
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
