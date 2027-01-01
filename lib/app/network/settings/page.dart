import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/bold_duotone/database.dart';
import 'package:flutter_solar_icons/bold_duotone/map.dart';
import 'package:flutter_solar_icons/bold_duotone/moon.dart';
import 'package:flutter_solar_icons/bold_duotone/smartphone.dart';
import 'package:flutter_solar_icons/bold_duotone/speedometer_middle.dart';
import 'package:flutter_solar_icons/bold_duotone/sun.dart';
import 'package:zephyron/models/place/enums.dart';
import 'package:zephyron/app/network/state.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Settings extends StatelessWidget {
  const Settings({super.key});

  static const List<(Appearance, String, Widget)> styles = [
    (Appearance.system, 'Same as phone', SmartphoneBoldDuotoneIcon()),
    (Appearance.light, 'Light', SunBoldDuotoneIcon()),
    (Appearance.dark, 'Dark', MoonBoldDuotoneIcon()),
  ];

  static const List<(int, String)> rates = [
    (120, 'Max performance'),
    (60, '60 FPS'),
    (30, '30 FPS (Power save)'),
  ];

  static Future<void> style(BuildContext context) async {
    final tone = Theme.of(context).colorScheme.onSurfaceVariant;
    final chosen = await Sheets.pick<Appearance>(
      context,
      title: 'Appearance mode',
      subtitle: 'Only the map changes, not the rest of Zephyron.',
      current: notifier.value.appearance,
      options: [
        for (final (look, label, icon) in styles)
          Choice(
            value: look,
            label: label,
            leading: Sign(icon, size: 22, color: tone),
          ),
      ],
    );
    if (chosen != null) {
      notifier.value = notifier.value.copyWith(appearance: chosen);
    }
  }

  static Future<void> pace(BuildContext context) async {
    final tone = Theme.of(context).colorScheme.onSurfaceVariant;
    final chosen = await Sheets.pick<int>(
      context,
      title: 'Rendering speed',
      subtitle: 'Slower is easier on the battery.',
      current: notifier.value.rate,
      options: [
        for (final (rate, label) in rates)
          Choice(
            value: rate,
            label: label,
            leading: SpeedometerMiddleBoldDuotoneIcon(size: 22, color: tone),
          ),
      ],
    );
    if (chosen != null) notifier.value = notifier.value.copyWith(rate: chosen);
  }

  @override
  Widget build(BuildContext context) {
    final faded = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text('Map settings'),
      ),
      body: ValueListenableBuilder(
        valueListenable: notifier,
        builder: (context, settings, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            const Heading('Map performance & quality'),
            Group(
              children: [
                ListTile(
                  leading: const MapBoldDuotoneIcon(),
                  title: const Text('Appearance mode'),
                  trailing: Text(
                    styles.firstWhere((e) => e.$1 == settings.appearance).$2,
                    style: faded,
                  ),
                  onTap: () => style(context),
                ),
                ListTile(
                  leading: const SpeedometerMiddleBoldDuotoneIcon(),
                  title: const Text('Rendering speed'),
                  trailing: Text(
                    rates
                        .firstWhere(
                          (e) => e.$1 == settings.rate,
                          orElse: () => (settings.rate, '${settings.rate} FPS'),
                        )
                        .$2,
                    style: faded,
                  ),
                  onTap: () => pace(context),
                ),
                ListTile(
                  leading: const DatabaseBoldDuotoneIcon(),
                  title: const Text('Cache size limit'),
                  trailing: Text('${settings.cache.toInt()} MB', style: faded),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: Slider(
                    value: settings.cache,
                    min: 100,
                    max: 2000,
                    divisions: 19,
                    onChanged: (value) =>
                        notifier.value = settings.copyWith(cache: value),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
