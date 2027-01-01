import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/bell.dart';
import 'package:flutter_solar_icons/bold_duotone/box_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/check_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/clapperboard_play.dart';
import 'package:flutter_solar_icons/bold_duotone/compass.dart';
import 'package:flutter_solar_icons/bold_duotone/database.dart';
import 'package:flutter_solar_icons/bold_duotone/fingerprint.dart';
import 'package:flutter_solar_icons/bold_duotone/forbidden_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/inbox_in.dart';
import 'package:flutter_solar_icons/bold_duotone/info_circle.dart';
import 'package:flutter_solar_icons/bold_duotone/key_minimalistic_2.dart';
import 'package:flutter_solar_icons/bold_duotone/keyboard.dart';
import 'package:flutter_solar_icons/bold_duotone/letter_unread.dart';
import 'package:flutter_solar_icons/bold_duotone/mailbox.dart';
import 'package:flutter_solar_icons/bold_duotone/masks.dart';
import 'package:flutter_solar_icons/bold_duotone/monitor_smartphone.dart';
import 'package:flutter_solar_icons/bold_duotone/moon_stars.dart';
import 'package:flutter_solar_icons/bold_duotone/pen_2.dart';
import 'package:flutter_solar_icons/bold_duotone/planet_3.dart';
import 'package:flutter_solar_icons/bold_duotone/server.dart';
import 'package:flutter_solar_icons/bold_duotone/share.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_check.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_keyhole.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_minus.dart';
import 'package:flutter_solar_icons/bold_duotone/shield_warning.dart';
import 'package:flutter_solar_icons/bold_duotone/siren_rounded.dart';
import 'package:flutter_solar_icons/bold_duotone/smartphone_vibration.dart';
import 'package:flutter_solar_icons/bold_duotone/stopwatch.dart';
import 'package:flutter_solar_icons/bold_duotone/wi_fi_router.dart';
import 'package:flutter_solar_icons/linear/check_read.dart';
import 'package:zephyron/app/auth/panic/page.dart';
import 'package:zephyron/app/dashboard/chats/compose.dart';
import 'package:zephyron/models/person/enums.dart';
import 'package:zephyron/models/community/enums.dart';
import 'package:zephyron/services/security/enums.dart';
import 'package:zephyron/services/transport/enums.dart';
import 'package:zephyron/models/person/profile.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/security/duress.dart';
import 'package:zephyron/services/security/passkey.dart';
import 'package:zephyron/services/security/warden.dart';
import 'package:zephyron/services/transport/web.dart';
import 'package:zephyron/services/store/database.dart';
import 'package:zephyron/services/store/session.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/form/picker.dart';
import 'package:zephyron/widgets/person/avatar.dart';
import 'package:zephyron/widgets/person/beacon.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';
import 'package:zephyron/services/native/tor.dart';

class Vault extends StatefulWidget {
  const Vault({super.key});

  @override
  State<Vault> createState() => _Vault();
}

class _Vault extends State<Vault> with WidgetsBindingObserver {
  late final String version = Tor.version;
  String? decoy;

  bool sealed = false;
  Support? support;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    update();
    restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) restore();
  }

  Future<void> update() async {
    final armed = await Duress.decoy();
    if (mounted) setState(() => decoy = armed);
  }

  Future<void> restore() async {
    final name = Session.profile;
    final held = name != null && await Passkey.enrolled(name);
    final reply = await Passkey.support();
    if (mounted) {
      setState(() {
        sealed = held;
        support = reply;
      });
    }
  }

  Future<void> passkey(bool on) async {
    final name = Session.profile;
    if (name == null) return;
    final messenger = ScaffoldMessenger.of(context);
    void warn(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    if (!on) {
      await Passkey.erase(name);
      await restore();
      warn('Passkey removed. Unlock with your passphrase.');
      return;
    }

    final passphrase = await Sheets.passphrase(
      context,
      title: 'Set Up Passkey',
      message: decoy == name
          ? 'Enter this identity\'s passphrase once to seal it to this phone\'s secure hardware. A passkey opens this identity without the duress passphrase, so anyone who can make you use your fingerprint or face gets in.'
          : 'Enter this identity\'s passphrase once to seal it to this phone\'s secure hardware. Only your fingerprint, face or screen lock opens it again.',
      check: (input) => Database.verify(name, input),
    );
    if (passphrase == null) return;
    try {
      if (await Passkey.enroll(name, passphrase)) {
        warn('Your passkey is ready.');
      }
    } catch (error) {
      warn('Couldn\'t set up a passkey. You can keep using your passphrase.');
    }
    await restore();
  }

  void tune(void Function(Preferences preferences) change) {
    final next = Preferences.fromJson(Courier.instance.preferences.toJson());
    change(next);
    Courier.instance.configure(next);
  }

  Future<void> lock() async {
    final sure = await Sheets.confirm(
      context,
      title: 'Lock Vault?',
      message:
          'The encrypted store closes until you unlock it again. Your address stays online and keeps new messages sealed until then.',
      action: 'Lock',
    );
    if (sure) await Session.dispose();
  }

  Future<void> mailbox({required bool own}) async {
    final trustees =
        Courier.instance.roster.values.where((item) => item.trusted).toList()
          ..sort((alpha, beta) => alpha.label.compareTo(beta.label));
    final current = own
        ? Courier.instance.me.mailbox
        : Courier.instance.preferences.serve;
    final chosen = await Sheets.pick<String>(
      context,
      title: own ? 'Your Mailbox' : 'Be a Mailbox',
      subtitle: own
          ? 'Pick a trustee that is nearly always online, ideally another phone of yours. It holds sealed messages for you and cannot read them.'
          : 'This phone will hold sealed messages for the trustee you pick while they are offline, from anyone writing to them.',
      current: current,
      options: [
        Choice(
          value: '',
          label: 'None',
          leading: ForbiddenCircleBoldDuotoneIcon(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        for (final trustee in trustees)
          Choice(
            value: trustee.address,
            label: trustee.label,
            leading: Portrait(
              address: trustee.address,
              size: 28,
              presence: false,
            ),
          ),
      ],
    );
    if (chosen == null || chosen == current) return;
    if (own) {
      await Courier.instance.publish(
        Courier.instance.me.copy()..mailbox = chosen,
      );
    } else {
      tune((next) => next.serve = chosen);
    }
  }

  Future<void> status() async {
    final chosen = await Sheets.availability(
      context,
      current: Courier.instance.me.availability,
    );
    if (chosen == null || chosen == Courier.instance.me.availability) return;
    await Courier.instance.publish(
      Courier.instance.me.copy()..availability = chosen,
    );
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: const Masthead('Settings'),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          Courier.instance,
          Courier.instance.reach,
          Sentinel.summon().progress,
        ]),
        builder: (context, _) {
          final me = Courier.instance.me;
          final preferences = Courier.instance.preferences;
          final address = Courier.instance.self?.address ?? '';
          final reach = Courier.instance.reach.value;
          final progress = Sentinel.summon().progress.value;
          final trustees = Courier.instance.roster.values.where(
            (item) => item.trusted,
          );
          final online = trustees
              .where((item) => Courier.instance.online(item.address))
              .length;
          final blocked = Courier.instance.roster.values
              .where((item) => item.blocked)
              .length;

          return ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + inset),
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pushNamed(
                    context,
                    '/dashboard/settings/profile',
                  ),
                  child: Column(
                    children: [
                      if (me.banner != null)
                        Cover(banner: me.banner, height: 84),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
                        child: Row(
                          children: [
                            Avatar(
                              label: me.name.isEmpty ? '?' : me.name,
                              image: me.avatar,
                              size: 60,
                              online: reach == Reach.online,
                              availability: me.availability,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    me.name.isEmpty ? 'Set Your Name' : me.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    me.mood.isNotEmpty
                                        ? me.mood
                                        : me.biography.isNotEmpty
                                        ? me.biography
                                        : 'Add a status and bio',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${trustees.length} ${trustees.length == 1 ? 'Trustee' : 'Trustees'} · $online Online',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tooltip(
                              message: 'Edit Profile',
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  shape: BoxShape.circle,
                                ),
                                child: const Center(
                                  child: Pen2BoldDuotoneIcon(size: 18),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Group(
                children: [
                  ListTile(
                    onTap: status,
                    leading: SizedBox(
                      width: 24,
                      child: Center(
                        child: Glyph(availability: me.availability),
                      ),
                    ),
                    title: Text(me.availability.label),
                    subtitle: Text(me.availability.hint),
                    trailing: const Onward(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Identifier(address: address, name: me.name),
              ),
              const Heading('Privacy'),
              Group(
                children: [
                  SwitchListTile(
                    secondary: const CheckReadLinearIcon(),
                    title: const Text('Read Receipts'),
                    subtitle: const Text(
                      'Let trustees see when you have read their messages',
                    ),
                    value: preferences.receipts,
                    onChanged: (value) => tune((next) => next.receipts = value),
                  ),
                  SwitchListTile(
                    secondary: const KeyboardBoldDuotoneIcon(),
                    title: const Text('Typing Indicators'),
                    subtitle: const Text('Show trustees when you are typing'),
                    value: preferences.typing,
                    onChanged: (value) => tune((next) => next.typing = value),
                  ),
                  SwitchListTile(
                    secondary: const LetterUnreadBoldDuotoneIcon(),
                    title: const Text('Message Requests'),
                    subtitle: const Text(
                      'Allow people who are not trustees to message you',
                    ),
                    value: preferences.strangers,
                    onChanged: (value) =>
                        tune((next) => next.strangers = value),
                  ),
                  SwitchListTile(
                    secondary: const InboxInBoldDuotoneIcon(),
                    title: const Text('Carry Messages'),
                    subtitle: const Text(
                      'Hold sealed messages for trustees while the person they are for is offline. You cannot read them',
                    ),
                    value: preferences.carry,
                    onChanged: (value) => tune((next) => next.carry = value),
                  ),
                  SwitchListTile(
                    secondary: const MonitorSmartphoneBoldDuotoneIcon(),
                    title: const Text('Screen Security'),
                    subtitle: const Text(
                      'Block screenshots and screen recording, and hide chats in the app switcher',
                    ),
                    value: preferences.shield,
                    onChanged: (value) => tune((next) => next.shield = value),
                  ),
                  ListTile(
                    leading: const ForbiddenCircleBoldDuotoneIcon(),
                    title: const Text('Blocked'),
                    subtitle: const Text(
                      'Manage blocked keys under Blocked in Chats',
                    ),
                    trailing: Tally(count: blocked),
                  ),
                ],
              ),
              const Heading(
                'Delivery',
                description:
                    'Messages go straight to the other phone. When it is offline, trustees hold them sealed until it is back.',
              ),
              Group(
                children: [
                  ListTile(
                    leading: const MailboxBoldDuotoneIcon(),
                    title: const Text('Your Mailbox'),
                    subtitle: Text(
                      me.mailbox.isEmpty
                          ? 'None. A spare always-on phone of yours can hold messages for you'
                          : 'Trustees leave messages with ${Courier.instance.roster[me.mailbox]?.label ?? me.mailbox.substring(0, 10)} while you are offline',
                    ),
                    trailing: const Onward(),
                    onTap: () => mailbox(own: true),
                  ),
                  ListTile(
                    leading: const BoxMinimalisticBoldDuotoneIcon(),
                    title: const Text('Be a Mailbox'),
                    subtitle: Text(
                      preferences.serve.isEmpty
                          ? 'Off. Turn this phone into the mailbox of a trustee'
                          : 'Holding messages for ${Courier.instance.roster[preferences.serve]?.label ?? preferences.serve.substring(0, 10)}. Keep this phone unlocked and charging',
                    ),
                    trailing: const Onward(),
                    onTap: () => mailbox(own: false),
                  ),
                ],
              ),
              const Heading(
                'Discover',
                description:
                    'An opt-in directory that travels between trustees\' phones, so people can find each other without a server.',
              ),
              Group(
                children: [
                  SwitchListTile(
                    secondary: const Planet3BoldDuotoneIcon(),
                    title: const Text('List Me in Discover'),
                    subtitle: const Text(
                      'Anyone the listing reaches sees your name, bio, picture and discovery key, and can send you a request',
                    ),
                    value: preferences.listed,
                    onChanged: (value) => tune((next) => next.listed = value),
                  ),
                  SwitchListTile(
                    secondary: const ShareBoldDuotoneIcon(),
                    title: const Text('Pass Along Listings'),
                    subtitle: const Text(
                      'Share the listings this phone holds with your trustees, so discovery reaches further',
                    ),
                    value: preferences.spread,
                    onChanged: (value) => tune((next) => next.spread = value),
                  ),
                  ListTile(
                    leading: const CompassBoldDuotoneIcon(),
                    title: const Text('Browse Discover'),
                    trailing: const Onward(),
                    onTap: () => Navigator.pushNamed(
                      context,
                      '/dashboard/communities/discover',
                      arguments: {'shelf': Shelf.community},
                    ),
                  ),
                ],
              ),
              const Heading('Notifications'),
              Group(
                children: [
                  SwitchListTile(
                    secondary: const BellBoldDuotoneIcon(),
                    title: const Text('In-App Banners'),
                    subtitle: const Text(
                      'Muted automatically on Do not disturb',
                    ),
                    value: preferences.banners,
                    onChanged: (value) => tune((next) => next.banners = value),
                  ),
                  SwitchListTile(
                    secondary: const SmartphoneVibrationBoldDuotoneIcon(),
                    title: const Text('Haptics'),
                    subtitle: const Text('Vibrate on send and long press'),
                    value: preferences.haptics,
                    onChanged: (value) => tune((next) => next.haptics = value),
                  ),
                ],
              ),
              const Heading('Media'),
              Group(
                children: [
                  ListTile(
                    leading: const ClapperboardPlayBoldDuotoneIcon(),
                    title: const Text('GIPHY'),
                    subtitle: Text(
                      Giphy.ready
                          ? 'Search and previews load over Tor'
                          : 'Add GIPHY_API_KEY to .env to enable',
                    ),
                    trailing: Sign(
                      Giphy.ready
                          ? const CheckCircleBoldDuotoneIcon()
                          : const KeyMinimalistic2BoldDuotoneIcon(),
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  ListTile(
                    leading: const ShieldCheckBoldDuotoneIcon(),
                    title: const Text('GIF Content Rating'),
                    trailing: Picker<Rating>(
                      value: preferences.rating,
                      options: [
                        for (final rating in Rating.values)
                          (rating, rating.label),
                      ],
                      pick: (chosen) => tune((next) => next.rating = chosen),
                    ),
                  ),
                ],
              ),
              const Heading('Appearance'),
              Group(
                children: [
                  ListTile(
                    leading: const MoonStarsBoldDuotoneIcon(),
                    title: const Text('Theme'),
                    trailing: Picker<ThemeMode>(
                      value: preferences.theme,
                      options: const [
                        (ThemeMode.system, 'System'),
                        (ThemeMode.light, 'Light'),
                        (ThemeMode.dark, 'Dark'),
                      ],
                      pick: (chosen) => tune((next) => next.theme = chosen),
                    ),
                  ),
                ],
              ),
              const Heading('Network & Routing'),
              Group(
                children: [
                  ListTile(
                    leading: const WiFiRouterBoldDuotoneIcon(),
                    title: const Text('Tor Proxy Daemon'),
                    subtitle: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: reach == Reach.connecting
                          ? Padding(
                              key: const ValueKey('progress'),
                              padding: const EdgeInsets.only(top: 8),
                              child: LinearProgressIndicator(
                                value: progress > 0 ? progress / 100 : null,
                              ),
                            )
                          : Text(
                              reach == Reach.online
                                  ? 'Bootstrapped and routing all traffic'
                                  : 'Unavailable, retrying',
                              key: ValueKey(reach),
                            ),
                    ),
                  ),
                  ListTile(
                    leading: const ServerBoldDuotoneIcon(),
                    title: const Text('Onion Service'),
                    subtitle: Text(
                      Courier.instance.server != null
                          ? 'Port 80 → 127.0.0.1:${Courier.port}'
                          : 'Listener not bound',
                    ),
                  ),
                  ListTile(
                    leading: const InfoCircleBoldDuotoneIcon(),
                    title: const Text('Tor Version'),
                    trailing: Text(
                      version,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const Heading('Security'),
              Group(
                children: [
                  ListTile(
                    leading: const MasksBoldDuotoneIcon(),
                    title: const Text('Duress Passphrase'),
                    subtitle: Text(
                      decoy == null
                          ? 'Off. Set one that erases everything but this identity'
                          : decoy == Session.profile
                          ? 'On. Opens this identity and erases the rest'
                          : 'On, for another identity on this phone',
                    ),
                    trailing: const Onward(),
                    onTap: () async {
                      final navigator = Navigator.of(this.context);
                      if (decoy == Session.profile && decoy != null) {
                        await Sheets.actions(
                          this.context,
                          items: [
                            Command(
                              icon: const Pen2BoldDuotoneIcon(),
                              label: 'Change Duress Passphrase',
                              run: () async {
                                await navigator.pushNamed(
                                  '/dashboard/settings/duress',
                                );
                                await update();
                              },
                            ),
                            Command(
                              icon: const ShieldMinusBoldDuotoneIcon(),
                              label: 'Turn Off',
                              destructive: true,
                              run: () async {
                                await Duress.disarm();
                                await update();
                              },
                            ),
                          ],
                        );
                        return;
                      }
                      await navigator.pushNamed('/dashboard/settings/duress');
                      await update();
                    },
                  ),
                  if (support != null &&
                      (support != Support.unsupported || sealed))
                    SwitchListTile(
                      secondary: const FingerprintBoldDuotoneIcon(),
                      title: const Text('Unlock with Passkey'),
                      subtitle: Text(
                        sealed
                            ? 'On. Your fingerprint, face or screen lock unlocks this identity'
                            : support == Support.unset
                            ? 'Turn on a screen lock in your phone\'s settings first'
                            : 'Off. Use your fingerprint, face or screen lock instead of your passphrase',
                      ),
                      value: sealed,
                      onChanged: sealed || support == Support.ready
                          ? passkey
                          : null,
                    ),
                  ListTile(
                    leading: DatabaseBoldDuotoneIcon(),
                    title: Text('Local Storage'),
                    subtitle: Text(
                      "SQLCipher with an Argon2id key bound to this phone's secure hardware; attachments sealed with AES-256-GCM",
                    ),
                  ),
                  ListTile(
                    leading: KeyMinimalistic2BoldDuotoneIcon(),
                    title: Text('Message Signing'),
                    subtitle: Text('Ed25519, bound to your discovery key'),
                  ),
                  ListTile(
                    leading: ShieldKeyholeBoldDuotoneIcon(),
                    title: Text('End-to-End Encryption'),
                    subtitle: Text(
                      'ML-KEM-768 with X25519, then the Double Ratchet and AES-256-GCM, inside Tor. Every message and file has its own key',
                    ),
                  ),
                  ListTile(
                    leading: ShieldWarningBoldDuotoneIcon(),
                    title: Text('Unlock Protection'),
                    subtitle: Text(
                      '${Warden.lockout} wrong passphrases across identities lock them all. Attempts that look like an attack erase every identity on this phone.',
                    ),
                  ),
                  ListTile(
                    leading: SirenRoundedBoldDuotoneIcon(),
                    title: Text('Panic Wipe'),
                    subtitle: Text(
                      'Long-press the app icon or the unlock screen title to erase everything after a ${Panic.grace} second countdown',
                    ),
                  ),
                  ListTile(
                    leading: StopwatchBoldDuotoneIcon(),
                    title: Text('Inactivity Timeout'),
                    subtitle: Text('Auto-lock vault after 10 minutes of idle'),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              for (final (label, run, color) in [
                ('Lock Vault', lock, Theme.of(context).colorScheme.onSurface),
                (
                  'Erase Everything',
                  () => Navigator.pushNamed(context, '/auth/panic'),
                  Theme.of(context).colorScheme.error,
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: color,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Palette.block),
                      ),
                    ),
                    onPressed: run,
                    child: Text(label),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                'Zephyron · Tor $version',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          );
        },
      ),
    );
  }
}
