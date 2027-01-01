import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/bold_duotone/branching_paths_up.dart';
import 'package:flutter_solar_icons/bold_duotone/people_nearby.dart';
import 'package:flutter_solar_icons/bold_duotone/routing_2.dart';
import 'package:flutter_solar_icons/bold_duotone/user_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/wi_fi_router_minimalistic.dart';
import 'package:flutter_solar_icons/linear/refresh.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/chat/message.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/beacon.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/widgets/chat/stamp.dart';
import 'package:zephyron/services/native/tor.dart';

class Relays extends StatefulWidget {
  const Relays({super.key});

  @override
  State<Relays> createState() => _Relays();
}

class _Relays extends State<Relays> {
  final TextEditingController lines = TextEditingController();
  List<Circuit> circuits = [];
  ({String version, int read, int written})? vitals;
  Timer? poll;
  bool bridging = false;
  bool busy = false;
  bool renewing = false;
  String? error;
  int crowd = 0;
  int route = 0;

  static const int peers = 6;

  static const int routes = 2;

  @override
  void initState() {
    super.initState();
    Sentinel.summon().bridges().then((saved) {
      if (!mounted) return;
      setState(() {
        bridging = saved.enabled;
        lines.text = saved.lines.join('\n');
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => update());
    poll = Timer.periodic(const Duration(seconds: 6), (_) => update());
  }

  @override
  void dispose() {
    poll?.cancel();
    lines.dispose();
    super.dispose();
  }

  Future<void> update() async {
    if (Sentinel.summon().progress.value != 100) return;
    try {
      final status = await Sentinel.summon().vitals();
      final built = await Sentinel.summon().circuits();
      if (!mounted) return;
      setState(() {
        vitals = status;
        circuits = built;
      });
    } catch (_) {}
  }

  Widget page(
    BuildContext context,
    List<Widget> children, {
    Widget? footer,
    Object? slot,
  }) {
    final inset = MediaQuery.paddingOf(context).bottom;
    final list = RefreshIndicator(
      color: Theme.of(context).colorScheme.onSurface,
      onRefresh: update,
      child: ListView(
        key: slot == null ? null : ValueKey(slot),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          footer == null ? 32 + inset : 20,
        ),
        children: children,
      ),
    );
    if (footer == null) return list;
    return Column(
      children: [
        Expanded(child: list),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + inset),
          child: footer,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final figures = const [FontFeature.tabularFigures()];
    final calm = MediaQuery.disableAnimationsOf(context);
    const top = EdgeInsets.fromLTRB(4, 4, 4, 12);

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: Masthead(
          'Network',
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            padding: EdgeInsets.symmetric(horizontal: 12),
            indicatorPadding: Palette.tab,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Node'),
              Tab(text: 'Circuits'),
              Tab(text: 'Bridges'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: Listenable.merge([
            Courier.instance,
            Courier.instance.reach,
            Sentinel.summon().progress,
          ]),
          builder: (context, _) {
            final progress = Sentinel.summon().progress.value;
            final reach = Courier.instance.reach.value;
            final connections = Courier.instance.live.toList()
              ..sort((alpha, beta) => beta.opened.compareTo(alpha.opened));
            final groups = Pager.count(connections.length, peers);
            final crowding = crowd.clamp(0, groups - 1);
            final paths = Pager.count(circuits.length, routes);
            final routing = route.clamp(0, paths - 1);
            final tabs = DefaultTabController.of(context);

            Widget move(
              Widget icon,
              String title,
              String subtitle,
              int index, {
              int? count,
            }) {
              return ListTile(
                onTap: () => tabs.animateTo(index),
                leading: Sign(icon),
                title: Text(title),
                subtitle: Text(subtitle),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (count != null) Tally(count: count),
                    const SizedBox(width: 4),
                    const Onward(),
                  ],
                ),
              );
            }

            return TabBarView(
              children: [
                page(context, [
                  Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Row(
                            children: [
                              Text(
                                'Tor',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const Spacer(),
                              AnimatedSwitcher(
                                duration: Duration(
                                  milliseconds: calm ? 0 : 200,
                                ),
                                child: Text(
                                  switch (reach) {
                                    Reach.online => 'Bootstrapped',
                                    Reach.connecting =>
                                      progress > 0
                                          ? 'Bootstrapping $progress%'
                                          : 'Starting…',
                                    Reach.offline => 'Unavailable',
                                  },
                                  key: ValueKey('$reach$progress'),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(fontFeatures: figures),
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedSize(
                          duration: Duration(milliseconds: calm ? 0 : 220),
                          child: reach == Reach.connecting
                              ? LinearProgressIndicator(
                                  minHeight: 2,
                                  value: progress > 0 ? progress / 100 : null,
                                )
                              : const SizedBox.shrink(),
                        ),
                        IntrinsicHeight(
                          child: Row(
                            children: [
                              for (final (label, value) in [
                                (
                                  'Received',
                                  vitals == null ? '—' : measure(vitals!.read),
                                ),
                                (
                                  'Sent',
                                  vitals == null
                                      ? '—'
                                      : measure(vitals!.written),
                                ),
                                ('Circuits', '${circuits.length}'),
                              ]) ...[
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      8,
                                      8,
                                      8,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          label,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                        const SizedBox(height: 6),
                                        AnimatedSwitcher(
                                          duration: Duration(
                                            milliseconds: calm ? 0 : 200,
                                          ),
                                          layoutBuilder: (current, previous) =>
                                              Stack(
                                                alignment: Alignment.centerLeft,
                                                children: [
                                                  ...previous,
                                                  ?current,
                                                ],
                                              ),
                                          child: Text(
                                            value,
                                            key: ValueKey(value),
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontFeatures: figures,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  vitals == null
                                      ? 'Version unknown'
                                      : 'Tor ${vitals!.version}',
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(fontFamily: Palette.mono),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: renewing || progress != 100
                                    ? null
                                    : () async {
                                        setState(() => renewing = true);
                                        try {
                                          await Sentinel.summon().sort(
                                            'SIGNAL NEWNYM',
                                          );
                                          await Future<void>.delayed(
                                            const Duration(seconds: 2),
                                          );
                                          await update();
                                        } catch (_) {
                                        } finally {
                                          if (mounted) {
                                            setState(() => renewing = false);
                                          }
                                        }
                                      },
                                icon: AnimatedRotation(
                                  turns: renewing ? 1 : 0,
                                  duration: Duration(
                                    milliseconds: calm ? 0 : 900,
                                  ),
                                  child: const RefreshLinearIcon(size: 18),
                                ),
                                label: const Text('New Circuits'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Heading('At a Glance'),
                  Group(
                    children: [
                      move(
                        const PeopleNearbyBoldDuotoneIcon(),
                        'On Your Node',
                        'Everyone connected to you right now',
                        1,
                        count: connections.length,
                      ),
                      move(
                        const Routing2BoldDuotoneIcon(),
                        'Circuits',
                        progress == 100
                            ? 'Relays your traffic travels through'
                            : 'Waiting for Tor to bootstrap',
                        2,
                        count: progress == 100 ? circuits.length : null,
                      ),
                      move(
                        const BranchingPathsUpBoldDuotoneIcon(),
                        'Bridges',
                        bridging
                            ? 'On, first hop goes through unlisted relays'
                            : 'Off, connecting to Tor directly',
                        3,
                      ),
                    ],
                  ),
                ]),
                page(
                  context,
                  [
                    Heading(
                      'On Your Node',
                      count: connections.length,
                      padding: top,
                      description:
                          'Everyone connected to your onion service right now. Tor hides their IP addresses, so trustees are recognised by their signed discovery key.',
                    ),
                    if (connections.isEmpty)
                      const Vacant(
                        icon: WiFiRouterMinimalisticBoldDuotoneIcon(),
                        image: 'relays',
                        text: 'Nobody is connected right now.',
                      )
                    else
                      Group(
                        children: [
                          for (final channel in Pager.slice(
                            connections,
                            crowding,
                            peers,
                          ))
                            Builder(
                              builder: (context) {
                                final peer = channel.peer;
                                final known = peer == null
                                    ? null
                                    : Courier.instance.roster[peer];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 4,
                                  ),
                                  onTap: peer == null
                                      ? null
                                      : () => Navigator.pushNamed(
                                          context,
                                          '/dashboard/chats/peer/node',
                                          arguments: {'peer': peer},
                                        ),
                                  leading: peer == null
                                      ? Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                          ),
                                          child: Center(
                                            child: UserRoundedBoldDuotoneIcon(
                                              size: 20,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        )
                                      : Portrait(address: peer, size: 40),
                                  title: Text(
                                    known?.label ??
                                        (peer == null
                                            ? 'Anonymous'
                                            : peer.substring(0, 10)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${channel.incoming ? 'Joined your node' : 'You connected'} ${ago(channel.opened)}',
                                  ),
                                  trailing: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      for (final line in [
                                        '↓ ${measure(channel.received)}',
                                        '↑ ${measure(channel.sent)}',
                                      ])
                                        Text(
                                          line,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontFamily: Palette.mono,
                                                fontFeatures: figures,
                                              ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                  ],
                  slot: 'node:$crowding',
                  footer: groups > 1
                      ? Pager(
                          page: crowding,
                          pages: groups,
                          turn: (next) => setState(() => crowd = next),
                        )
                      : null,
                ),
                page(
                  context,
                  [
                    Heading(
                      'Circuits',
                      count: progress == 100 ? circuits.length : null,
                      padding: top,
                      description:
                          'The relays your traffic travels through. No single relay sees both where it comes from and where it goes.',
                    ),
                    if (circuits.isEmpty)
                      Vacant(
                        icon: const Routing2BoldDuotoneIcon(),
                        text: progress == 100
                            ? 'Tor has not built any circuits yet.'
                            : 'Circuits appear once Tor has bootstrapped.',
                      ),
                    for (final circuit in Pager.slice(
                      circuits,
                      routing,
                      routes,
                    )) ...[
                      Card(
                        key: ValueKey('circuit:${circuit.id}'),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      () {
                                        final peer = Courier
                                            .instance
                                            .roster['${circuit.target}.onion'];
                                        final purpose = switch (circuit
                                            .purpose) {
                                          'GENERAL' => 'General',
                                          'HS_CLIENT_HSDIR' ||
                                          'HS_CLIENT_INTRO' =>
                                            'Looking Up a Peer',
                                          'HS_CLIENT_REND' =>
                                            'Talking to a Peer',
                                          'HS_SERVICE_HSDIR' =>
                                            'Publishing Your Node',
                                          'HS_SERVICE_INTRO' =>
                                            'Introduction Point for Your Node',
                                          'HS_SERVICE_REND' =>
                                            'A Peer Talking to You',
                                          'HS_VANGUARDS' => 'Vanguards',
                                          'CONFLUX_LINKED' ||
                                          'CONFLUX_UNLINKED' => 'Conflux',
                                          'MEASURE_TIMEOUT' =>
                                            'Measuring Speed',
                                          _ => 'Circuit ${circuit.id}',
                                        };
                                        return peer == null
                                            ? purpose
                                            : '$purpose: ${peer.label}';
                                      }(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                  ),
                                  if (circuit.created != null)
                                    Text(
                                      ago(circuit.created!.toLocal()),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(fontFeatures: figures),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              for (
                                var index = 0;
                                index < circuit.path.length;
                                index++
                              )
                                Builder(
                                  builder: (context) {
                                    final relay = circuit.path[index];
                                    final last =
                                        index == circuit.path.length - 1;
                                    final marks = relay.flags
                                        .where(
                                          (item) => const {
                                            'Guard',
                                            'Exit',
                                            'Fast',
                                            'Stable',
                                            'HSDir',
                                          }.contains(item),
                                        )
                                        .toList();
                                    final kind = index == 0
                                        ? 'Guard'
                                        : !last
                                        ? 'Middle'
                                        : circuit.purpose == 'GENERAL'
                                        ? 'Exit'
                                        : circuit.purpose.endsWith('INTRO')
                                        ? 'Introduction'
                                        : circuit.purpose.endsWith('REND')
                                        ? 'Rendezvous'
                                        : 'Last Hop';
                                    final mask = relay.country.length == 2
                                        ? String.fromCharCodes(
                                            relay.country
                                                .toUpperCase()
                                                .codeUnits
                                                .map(
                                                  (unit) => 0x1F1E6 + unit - 65,
                                                ),
                                          )
                                        : '';
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () {
                                        Clipboard.setData(
                                          ClipboardData(
                                            text: relay.fingerprint,
                                          ),
                                        );
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Copied fingerprint of ${relay.nickname.isEmpty ? 'relay' : relay.nickname}',
                                            ),
                                          ),
                                        );
                                      },
                                      child: IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            SizedBox(
                                              width: 16,
                                              child: Column(
                                                children: [
                                                  Container(
                                                    width: 1,
                                                    height: 12,
                                                    color: index == 0
                                                        ? Colors.transparent
                                                        : Theme.of(
                                                            context,
                                                          ).colorScheme.outline,
                                                  ),
                                                  Container(
                                                    width: 9,
                                                    height: 9,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: last
                                                          ? Theme.of(context)
                                                                .colorScheme
                                                                .onSurface
                                                          : Theme.of(context)
                                                                .colorScheme
                                                                .surface,
                                                      border: Border.all(
                                                        color: Theme.of(
                                                          context,
                                                        ).colorScheme.onSurface,
                                                        width: 1.5,
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Container(
                                                      width: 1,
                                                      color: last
                                                          ? Colors.transparent
                                                          : Theme.of(context)
                                                                .colorScheme
                                                                .outline,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 6,
                                                  bottom: 10,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Expanded(
                                                          child: Row(
                                                            children: [
                                                              Flexible(
                                                                child: Text(
                                                                  relay
                                                                          .nickname
                                                                          .isEmpty
                                                                      ? 'Unnamed relay'
                                                                      : relay
                                                                            .nickname,
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: Theme.of(
                                                                    context,
                                                                  ).textTheme.labelLarge,
                                                                ),
                                                              ),
                                                              if (mask
                                                                  .isNotEmpty) ...[
                                                                const SizedBox(
                                                                  width: 6,
                                                                ),
                                                                Text(mask),
                                                              ],
                                                            ],
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 12,
                                                        ),
                                                        Text(
                                                          kind,
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .labelSmall,
                                                        ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text.rich(
                                                      TextSpan(
                                                        children: [
                                                          TextSpan(
                                                            text:
                                                                relay
                                                                    .address
                                                                    .isEmpty
                                                                ? '${relay.fingerprint.substring(0, 16)}…'
                                                                : relay.address,
                                                            style:
                                                                const TextStyle(
                                                                  fontFamily:
                                                                      Palette
                                                                          .mono,
                                                                  fontSize: 12,
                                                                ),
                                                          ),
                                                          if (marks.isNotEmpty)
                                                            TextSpan(
                                                              text:
                                                                  '  ·  ${marks.join(' · ')}',
                                                            ),
                                                        ],
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: Theme.of(
                                                        context,
                                                      ).textTheme.bodySmall,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  slot: 'circuits:$routing',
                  footer: paths > 1
                      ? Pager(
                          page: routing,
                          pages: paths,
                          turn: (next) => setState(() => route = next),
                        )
                      : null,
                ),
                page(context, [
                  const Heading(
                    'Bridges',
                    padding: top,
                    description:
                        'Use bridges if Tor is blocked where you are. Get obfs4 bridge lines from bridges.torproject.org and paste one per line.',
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Use Bridges'),
                            subtitle: const Text(
                              'Route your first hop through unlisted relays',
                            ),
                            value: bridging,
                            onChanged: (value) =>
                                setState(() => bridging = value),
                          ),
                          AnimatedSize(
                            duration: Duration(milliseconds: calm ? 0 : 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: bridging
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: TextField(
                                      controller: lines,
                                      minLines: 3,
                                      maxLines: 8,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      style: const TextStyle(
                                        fontFamily: Palette.mono,
                                        fontSize: 12,
                                      ),
                                      decoration: InputDecoration(
                                        fillColor: Theme.of(
                                          context,
                                        ).colorScheme.surfaceContainerHighest,
                                        hintText:
                                            'obfs4 192.0.2.10:443 FINGERPRINT cert=… iat-mode=0',
                                        errorText: error,
                                        errorMaxLines: 4,
                                      ),
                                      onChanged: (_) {
                                        if (error != null) {
                                          setState(() => error = null);
                                        }
                                      },
                                    ),
                                  )
                                : const SizedBox(width: double.infinity),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    final raw = lines.text
                                        .split('\n')
                                        .map((line) => line.trim())
                                        .where((line) => line.isNotEmpty)
                                        .toList();
                                    final clean = raw
                                        .map(Sentinel.clean)
                                        .whereType<String>()
                                        .toList();
                                    if (bridging &&
                                        clean.length != raw.length) {
                                      setState(
                                        () => error =
                                            'Line ${raw.indexWhere((line) => Sentinel.clean(line) == null) + 1} is not a valid bridge. Use the format shown, one bridge per line.',
                                      );
                                      return;
                                    }
                                    if (bridging && clean.isEmpty) {
                                      setState(
                                        () => error =
                                            'Paste at least one bridge line.',
                                      );
                                      return;
                                    }
                                    setState(() => busy = true);
                                    final messenger = ScaffoldMessenger.of(
                                      context,
                                    );
                                    try {
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            (await Sentinel.summon().bridge(
                                                  bridging,
                                                  clean,
                                                ))
                                                ? 'Bridges applied. Tor is reconnecting.'
                                                : 'Bridges saved. They apply the next time Tor starts.',
                                          ),
                                        ),
                                      );
                                    } catch (_) {
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Tor rejected these bridges. Check each line and try again.',
                                          ),
                                        ),
                                      );
                                    } finally {
                                      if (mounted) {
                                        setState(() => busy = false);
                                      }
                                    }
                                  },
                            child: AnimatedSwitcher(
                              duration: Duration(milliseconds: calm ? 0 : 200),
                              child: busy
                                  ? const SizedBox(
                                      key: ValueKey('busy'),
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Save Bridges',
                                      key: ValueKey('idle'),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]),
              ],
            );
          },
        ),
      ),
    );
  }
}
