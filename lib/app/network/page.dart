import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/bold_duotone/bookmark.dart';
import 'package:flutter_solar_icons/bold_duotone/compass.dart';
import 'package:flutter_solar_icons/bold_duotone/download_minimalistic.dart';
import 'package:flutter_solar_icons/bold_duotone/gps.dart';
import 'package:flutter_solar_icons/bold_duotone/layers.dart';
import 'package:flutter_solar_icons/bold_duotone/map.dart';
import 'package:flutter_solar_icons/bold_duotone/map_point.dart';
import 'package:flutter_solar_icons/bold_duotone/route.dart';
import 'package:flutter_solar_icons/bold_duotone/settings.dart';
import 'package:flutter_solar_icons/bold_duotone/share.dart';
import 'package:flutter_solar_icons/bold_duotone/station.dart';
import 'package:flutter_solar_icons/linear/add.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_left.dart';
import 'package:flutter_solar_icons/linear/bookmark.dart';
import 'package:flutter_solar_icons/linear/close.dart';
import 'package:flutter_solar_icons/linear/minus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:zephyron/models/place/enums.dart';
import 'package:zephyron/models/place/location.dart';
import 'package:zephyron/app/network/settings/page.dart';
import 'package:zephyron/services/media/share.dart';
import 'package:zephyron/app/network/state.dart';
import 'package:zephyron/services/transport/atlas.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/widgets/form/consent.dart';
import 'package:zephyron/widgets/form/dropdown.dart';
import 'package:zephyron/widgets/frame/section.dart';
import 'package:zephyron/widgets/frame/sheet.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Network extends StatefulWidget {
  const Network({super.key});

  @override
  State<Network> createState() => _Network();
}

class _Network extends State<Network> {
  static bool asked = false;

  static final List<Location> saved = [];

  final TextEditingController input = TextEditingController();
  final FocusNode focus = FocusNode();
  final DraggableScrollableController sheet = DraggableScrollableController();

  MapLibreMapController? map;
  Database? database;

  String? style;
  Appearance? look;

  int round = 0;

  double zoom = 14.0;
  final ValueNotifier<CameraPosition?> view = ValueNotifier(null);
  LatLng? telemetry;
  Location? chosen;

  bool guided = false;

  @override
  void initState() {
    super.initState();
    notifier.addListener(update);
    Atlas.instance.addListener(refresh);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(find(direct: false)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    update();
  }

  void refresh() {
    if (Atlas.instance.ready) unawaited(load());
    final trouble = Atlas.instance.trouble;
    if (trouble != null) warn(trouble);
  }

  void warn(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> steer(
    Future<Object?>? Function(MapLibreMapController) work,
  ) async {
    final visible = map;
    if (visible == null) return;
    try {
      await work(visible);
    } catch (error) {
      developer.log(
        'The map did not follow: $error',
        error: error,
        level: 1000,
        name: 'Network.steer',
      );
    }
  }

  void update() {
    final next = notifier.value.appearance != Appearance.system
        ? notifier.value.appearance
        : MediaQuery.platformBrightnessOf(context) == Brightness.dark
        ? Appearance.dark
        : Appearance.light;
    if (next != look) {
      look = next;
      unawaited(load());
    }
    unawaited(steer((map) => map.setMaximumFps(notifier.value.rate)));
  }

  Future<void> load() async {
    final wanted = look;
    String? match;
    try {
      final path = (await getApplicationDocumentsDirectory()).path;
      var mode = wanted!.name;
      var version = File('$path/styles/$mode.json');
      if (!await version.exists()) {
        mode = Appearance.light.name;
        version = File('$path/styles/$mode.json');
      }

      final tiles = File('$path/tiles/protomaps.pmtiles');
      if (await version.exists() && await tiles.exists()) {
        var chart = await version.readAsString();
        if (mode == Appearance.dark.name) {
          for (final (grey, color) in const [
            ('#34373d', '#0C2C66'),
            ('#31353f', '#0C2C66'),
            ('#1f1f1f', '#171A21'),
            ('#192a24', '#153D2D'),
            ('#202121', '#17352A'),
            ('#222323', '#1A3029'),
            ('rgba(30, 41, 31, 1)', '#1B3A2C'),
            ('rgba(38, 38, 36, 1)', '#302D26'),
            ('rgba(28, 28, 28, 1)', '#1C2029'),
            ('rgba(31, 36, 32, 1)', '#1B3329'),
            ('rgba(43, 43, 43, 1)', '#3A4356'),
            ('rgba(34, 36, 30, 1)', '#263326'),
            ('rgba(28, 41, 37, 1)', '#143B2F'),
            ('#111111', '#20242E'),
            ('#141414', '#12151B'),
            ('#292929', '#272D39'),
            ('#333333', '#2B313E'),
            ('#3d3d3d', '#3A4358'),
            ('#474747', '#3F5FA8'),
            ('#525252', '#8B93A3'),
            ('#5b6374', '#6F83AE'),
            ('#5c5c5c', '#A3ABBB'),
            ('#666666', '#A3ABBB'),
            ('#717784', '#86AAF7'),
            ('#7a7a7a', '#D3D8E2'),
          ]) {
            chart = chart.replaceAll(grey, color);
          }
        }
        final Map<String, dynamic> configuration = jsonDecode(chart);
        configuration['sprite'] = Uri.file('$path/sprites/v4/$mode').toString();
        configuration['glyphs'] =
            '${Uri.file('$path/fonts')}/{fontstack}/{range}.pbf';
        if (configuration['sources'] is Map) {
          for (final entry in (configuration['sources'] as Map).entries) {
            final key = entry.key.toString().toLowerCase();
            final source = entry.value;
            if (source is Map &&
                (source['type'] == 'vector' ||
                    key.contains('protomaps') ||
                    key.contains('vector'))) {
              source.remove('tiles');
              source.remove('url');
              source['url'] = 'pmtiles://${Uri.file(tiles.path)}';
            }
          }
        }
        match = jsonEncode(configuration);
      }
    } catch (error) {
      developer.log(
        'Failed to read the map on this phone: $error',
        error: error,
        stackTrace: StackTrace.current,
        level: 1000,
        name: 'Network.load',
      );
    }
    if (!mounted || wanted != look) return;
    setState(() {
      map = null;
      style = match;
      round++;
    });
  }

  Future<void> find({bool direct = true}) async {
    try {
      if (direct && telemetry != null) move(telemetry!);
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (direct) warn('Location is switched off on this phone.');
        return;
      }
      final status = await Geolocator.checkPermission();
      if (!Consent.granted(status)) {
        if (!direct && (asked || status == LocationPermission.deniedForever)) {
          return;
        }
        asked = true;
        if (!mounted || !await Consent.location.fetch(context)) return;
      }
      final place = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      final first = telemetry == null;
      setState(() => telemetry = LatLng(place.latitude, place.longitude));
      if (first && chosen == null) move(telemetry!);
    } catch (error) {
      developer.log(
        'Failed to find the location: $error',
        error: error,
        stackTrace: StackTrace.current,
        level: 1000,
        name: 'Network.locate',
      );
      if (direct) warn('Could not find where you are.');
    }
  }

  void move(LatLng target) => unawaited(
    steer((map) => map.animateCamera(CameraUpdate.newLatLngZoom(target, zoom))),
  );

  void scale(double step) {
    zoom = (zoom + step).clamp(0.0, 22.0);
    unawaited(steer((map) => map.animateCamera(CameraUpdate.zoomTo(zoom))));
  }

  Future<List<Location>> search(String query) async {
    final words = RegExp(
      r'[\p{L}\p{M}\p{N}]+',
      unicode: true,
    ).allMatches(query).map((word) => '"${word[0]}"*').join(' ');
    if (words.isEmpty) return [];
    try {
      if (database == null) {
        final path =
            '${(await getApplicationDocumentsDirectory()).path}/misc/locations.db';
        if (await File(path).exists()) database = sqlite3.open(path);
      }
      final places = database;
      if (places == null) return [];
      return places
          .select(
            'SELECT l.* FROM locations l JOIN search s ON l.id = s.rowid WHERE s.ascii MATCH ? ORDER BY s.rowid LIMIT 40;',
            [words],
          )
          .map((row) => Location.fromJson(row))
          .toList();
    } catch (error) {
      developer.log(
        'Search query execution failed: $error',
        error: error,
        stackTrace: StackTrace.current,
        level: 1000,
        name: 'Network.search',
      );
      return [];
    }
  }

  void pick(Location? place) {
    setState(() {
      chosen = place;
      guided = false;
    });
    if (place == null) {
      input.clear();
    } else {
      zoom = 14.0;
      move(LatLng(place.latitude, place.longitude));
    }
    unawaited(mark());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (sheet.isAttached) sheet.reset();
    });
  }

  Future<void> mark() => steer((map) async {
    await map.clearLines();
    await map.clearCircles();
    final place = chosen;
    final own = telemetry;
    if (place == null) return null;
    final target = LatLng(place.latitude, place.longitude);
    if (guided && own != null) {
      await map.addLine(
        LineOptions(
          geometry: [own, target],
          lineColor: '#305EE7',
          lineWidth: 5,
        ),
      );
    }
    return map.addCircle(
      CircleOptions(
        geometry: target,
        circleRadius: 9,
        circleColor: '#305EE7',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
  });

  Future<void> guide() async {
    final place = chosen;
    if (place == null) {
      focus.requestFocus();
      return;
    }
    if (telemetry == null) await find();
    final own = telemetry;
    if (own == null || !mounted) return;
    setState(() => guided = true);
    await mark();
    await steer(
      (map) => map.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(
              math.min(own.latitude, place.latitude),
              math.min(own.longitude, place.longitude),
            ),
            northeast: LatLng(
              math.max(own.latitude, place.latitude),
              math.max(own.longitude, place.longitude),
            ),
          ),
          left: 64,
          top: 200,
          right: 64,
          bottom: 320,
        ),
      ),
    );
  }

  String? distance(Location place) {
    final own = telemetry;
    if (own == null) return null;
    final total = Geolocator.distanceBetween(
      own.latitude,
      own.longitude,
      place.latitude,
      place.longitude,
    );
    final bearing = Geolocator.bearingBetween(
      own.latitude,
      own.longitude,
      place.latitude,
      place.longitude,
    );
    const turns = [
      'north',
      'north-east',
      'east',
      'south-east',
      'south',
      'south-west',
      'west',
      'north-west',
    ];
    final wind = turns[((bearing + 360) % 360 / 45).round() % 8];
    return '${total < 1000 ? '${total.round()} m' : '${(total / 1000).toStringAsFixed(total < 100000 ? 1 : 0)} km'} $wind of you';
  }

  static String coordinates(double latitude, double longitude) =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  void copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    warn('Coordinates copied');
  }

  Future<void> send(Location place) async {
    try {
      await Share.text(
        '${place.ascii.isEmpty ? 'This place' : place.ascii}: ${coordinates(place.latitude, place.longitude)}',
      );
    } catch (error) {
      developer.log(
        'Failed to share a place: $error',
        error: error,
        level: 1000,
        name: 'Network.send',
      );
      warn('Could not share this place.');
    }
  }

  Future<void> fetch() async {
    database?.close();
    database = null;
    await Navigator.pushNamed(context, '/network/middleware');
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final here = style != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (here
              ? look == Appearance.dark
              : Theme.of(context).brightness == Brightness.dark)
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, room) {
            final tall = math.max(room.maxHeight, 1.0);
            final text = MediaQuery.textScalerOf(context).scale(100) / 100;
            final above = MediaQuery.paddingOf(context).top;
            final preview =
                ((150 + 90 * text + MediaQuery.paddingOf(context).bottom) /
                        tall)
                    .clamp(0.2, 0.5);

            return Stack(
              children: [
                if (here)
                  Positioned.fill(
                    child: MapLibreMap(
                      key: ValueKey(round),
                      initialCameraPosition:
                          view.value ??
                          CameraPosition(
                            target: telemetry ?? const LatLng(20.0, 0.0),
                            zoom: telemetry == null ? 2.0 : zoom,
                          ),
                      styleString: style!,
                      myLocationEnabled: telemetry != null,
                      trackCameraPosition: true,
                      compassEnabled: false,
                      attributionButtonMargins: const math.Point(-1000, -1000),
                      logoViewMargins: const math.Point(-1000, -1000),
                      onMapCreated: (created) {
                        map = created;
                        update();
                      },
                      onStyleLoadedCallback: () => unawaited(mark()),
                      onCameraMove: (position) {
                        zoom = position.zoom;
                        view.value = position;
                      },
                    ),
                  )
                else if (telemetry != null)
                  Align(
                    alignment: const Alignment(0, -0.1),
                    child: Semantics(label: 'You are here', child: const Dot()),
                  ),
                AnimatedBuilder(
                  animation: sheet,
                  builder: (context, child) {
                    final height = sheet.isAttached
                        ? sheet.pixels
                        : preview * tall;
                    final free = tall - height - above - 68 - 74 * text;
                    return Positioned(
                      right: 16,
                      bottom: height + 16,
                      child: IgnorePointer(
                        ignoring: free < 80,
                        child: AnimatedOpacity(
                          opacity: free < 80 ? 0 : 1,
                          duration: const Duration(milliseconds: 150),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              ValueListenableBuilder(
                                valueListenable: view,
                                builder: (context, position, _) =>
                                    AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 150,
                                      ),
                                      child:
                                          here &&
                                              position != null &&
                                              (position.tilt > 1 ||
                                                  math.cos(
                                                        position.bearing *
                                                            math.pi /
                                                            180,
                                                      ) <
                                                      0.9998)
                                          ? Padding(
                                              padding: const EdgeInsets.only(
                                                right: 12,
                                                bottom: 4,
                                              ),
                                              child: CompassButton(
                                                bearing: position.bearing,
                                                press: () => steer(
                                                  (map) => map.animateCamera(
                                                    CameraUpdate.newCameraPosition(
                                                      CameraPosition(
                                                        target: position.target,
                                                        zoom: position.zoom,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (free > 290) ...[
                                    child!,
                                    const SizedBox(height: 12),
                                  ],
                                  if (free > 180) ...[
                                    Knob(
                                      icon: const LayersBoldDuotoneIcon(),
                                      label: 'Map look',
                                      press: () => Settings.style(context),
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  if (free > 120) ...[
                                    Knob(
                                      icon: const GpsBoldDuotoneIcon(),
                                      label: 'Where am I',
                                      press: find,
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  SizedBox.square(
                                    dimension: 56,
                                    child: FloatingActionButton(
                                      heroTag: null,
                                      tooltip: 'Directions',
                                      elevation: 2,
                                      backgroundColor: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      foregroundColor: Theme.of(
                                        context,
                                      ).colorScheme.onPrimary,
                                      onPressed: guide,
                                      child: const Sign(
                                        RouteBoldDuotoneIcon(),
                                        size: 26,
                                        color: Palette.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                  child: Raft(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Zoom in',
                          onPressed: here ? () => scale(1) : null,
                          icon: const AddLinearIcon(size: 22),
                        ),
                        IconButton(
                          tooltip: 'Zoom out',
                          onPressed: here ? () => scale(-1) : null,
                          icon: const MinusLinearIcon(size: 22),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: above + 12,
                  left: 0,
                  right: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Raft(
                          radius: 28,
                          child: Dropdown(
                            controller: input,
                            focus: focus,
                            search: search,
                            select: pick,
                            selected: chosen,
                            empty: here
                                ? 'No place by that name'
                                : 'Download the map to search its places',
                            decoration: InputDecoration(
                              hintText: 'Search here',
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 17,
                              ),
                              prefixIcon: IconButton(
                                tooltip: 'Back',
                                onPressed: () {
                                  final navigator = Navigator.of(this.context);
                                  navigator.canPop()
                                      ? navigator.pop()
                                      : navigator.pushReplacementNamed('/');
                                },
                                icon: AltArrowLeftLinearIcon(
                                  size: 22,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                              ),
                              suffixIcon: IconButton(
                                tooltip: 'Map settings',
                                onPressed: () => Navigator.pushNamed(
                                  context,
                                  '/network/settings',
                                ),
                                icon: SettingsBoldDuotoneIcon(
                                  size: 24,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.secondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          spacing: 8,
                          children: [
                            Pill(
                              icon: const GpsBoldDuotoneIcon(),
                              label: 'Your location',
                              press: find,
                            ),
                            Pill(
                              icon: const BookmarkBoldDuotoneIcon(),
                              label: 'Saved',
                              press: () {
                                if (chosen != null) pick(null);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (!sheet.isAttached) return;
                                  unawaited(
                                    sheet.animateTo(
                                      0.85,
                                      duration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      curve: Curves.easeOutCubic,
                                    ),
                                  );
                                });
                              },
                            ),
                            Pill(
                              icon: const DownloadMinimalisticBoldDuotoneIcon(),
                              label: here ? 'Update map' : 'Download map',
                              press: fetch,
                            ),
                            Pill(
                              icon: const StationBoldDuotoneIcon(),
                              label: 'LoRa Grid',
                              press: () => Navigator.pushNamed(
                                context,
                                '/dashboard/relays/grid',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                DraggableScrollableSheet(
                  controller: sheet,
                  initialChildSize: preview,
                  minChildSize: preview * 0.6,
                  maxChildSize: 0.85,
                  snap: true,
                  snapSizes: [preview],
                  builder: (context, scroll) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).bottomSheetTheme.backgroundColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                      boxShadow: Raft.shade,
                    ),
                    child: ListView(
                      controller: scroll,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        10,
                        16,
                        16 + MediaQuery.paddingOf(context).bottom,
                      ),
                      children: [
                        Center(child: Sheets.handle(context)),
                        if (chosen case final place?) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        place.ascii.isEmpty
                                            ? 'Selected Location'
                                            : place.ascii,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        distance(place) ??
                                            coordinates(
                                              place.latitude,
                                              place.longitude,
                                            ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Close',
                                style: Palette.round(
                                  Theme.of(context).colorScheme,
                                ),
                                onPressed: () => pick(null),
                                icon: const CloseLinearIcon(size: 20),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              spacing: 8,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                  ),
                                  onPressed: guide,
                                  icon: const RouteBoldDuotoneIcon(size: 20),
                                  label: const Text('Directions'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                  ),
                                  onPressed: () => setState(() {
                                    saved.any((other) => other.id == place.id)
                                        ? saved.removeWhere(
                                            (other) => other.id == place.id,
                                          )
                                        : saved.add(place);
                                  }),
                                  icon:
                                      saved.any((other) => other.id == place.id)
                                      ? const BookmarkBoldDuotoneIcon(size: 20)
                                      : const BookmarkLinearIcon(size: 20),
                                  label: Text(
                                    saved.any((other) => other.id == place.id)
                                        ? 'Saved'
                                        : 'Save',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                  ),
                                  onPressed: () => send(place),
                                  icon: const ShareBoldDuotoneIcon(size: 20),
                                  label: const Text('Share'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Group(
                            children: [
                              if (distance(place) case final away?)
                                ListTile(
                                  leading: const CompassBoldDuotoneIcon(),
                                  title: Text(away),
                                  subtitle: const Text('In a straight line'),
                                ),
                              ListTile(
                                leading: const MapPointBoldDuotoneIcon(),
                                title: Text(
                                  coordinates(place.latitude, place.longitude),
                                ),
                                subtitle: const Text(
                                  'Tap to copy the coordinates',
                                ),
                                onTap: () => copy(
                                  coordinates(place.latitude, place.longitude),
                                ),
                              ),
                              if (place.iso.isNotEmpty)
                                ListTile(
                                  leading: const MapBoldDuotoneIcon(),
                                  title: Text(place.iso),
                                  subtitle: const Text('Country'),
                                ),
                            ],
                          ),
                        ] else if (telemetry case final own) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              'Offline Chat',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              here
                                  ? 'This map works without internet.'
                                  : 'There is no map on this phone yet. Download it once and it '
                                        'works without internet.',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                    height: 1.35,
                                  ),
                            ),
                          ),
                          if (!here) ...[
                            const SizedBox(height: 14),
                            ElevatedButton(
                              onPressed: fetch,
                              child: const Text('Download map'),
                            ),
                          ],
                          const Heading('Your location'),
                          Group(
                            children: [
                              ListTile(
                                leading: const GpsBoldDuotoneIcon(),
                                title: Text(
                                  own == null
                                      ? 'Find where you are'
                                      : coordinates(
                                          own.latitude,
                                          own.longitude,
                                        ),
                                ),
                                subtitle: Text(
                                  own == null
                                      ? 'It stays on this phone'
                                      : 'Tap to copy',
                                ),
                                onTap: own == null
                                    ? find
                                    : () => copy(
                                        coordinates(
                                          own.latitude,
                                          own.longitude,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                          Heading(
                            'Saved places',
                            count: saved.isEmpty ? null : saved.length,
                            description: saved.isEmpty
                                ? null
                                : 'Kept until Zephyron closes, and never written to this phone.',
                          ),
                          if (saved.isEmpty)
                            const Vacant(
                              icon: BookmarkBoldDuotoneIcon(),
                              text:
                                  'Search for a place and save it to find it here again.',
                            )
                          else
                            Group(
                              children: [
                                for (final place in saved)
                                  ListTile(
                                    leading: const MapPointBoldDuotoneIcon(),
                                    title: Text(
                                      place.ascii.isEmpty
                                          ? 'A place'
                                          : place.ascii,
                                    ),
                                    subtitle: Text(
                                      distance(place) ??
                                          coordinates(
                                            place.latitude,
                                            place.longitude,
                                          ),
                                    ),
                                    onTap: () => pick(place),
                                  ),
                              ],
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    notifier.removeListener(update);
    Atlas.instance.removeListener(refresh);
    input.dispose();
    focus.dispose();
    sheet.dispose();
    view.dispose();
    database?.close();
    super.dispose();
  }
}

class Raft extends StatelessWidget {
  static const List<BoxShadow> shade = [
    BoxShadow(
      color: Color.fromRGBO(15, 28, 74, 0.14),
      blurRadius: 14,
      offset: Offset(0, 3),
    ),
  ];

  final double radius;
  final Widget child;

  const Raft({super.key, this.radius = 24, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: shade,
    ),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class Knob extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback press;

  const Knob({
    super.key,
    required this.icon,
    required this.label,
    required this.press,
  });

  @override
  Widget build(BuildContext context) => Raft(
    child: IconButton(
      tooltip: label,
      onPressed: press,
      icon: Sign(
        icon,
        size: 24,
        color: Theme.of(context).colorScheme.secondary,
      ),
    ),
  );
}

class CompassButton extends StatelessWidget {
  final double bearing;
  final VoidCallback press;

  const CompassButton({super.key, required this.bearing, required this.press});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Face north',
      child: Raft(
        radius: 28,
        child: IconButton(
          constraints: const BoxConstraints.tightFor(width: 56, height: 56),
          onPressed: press,
          icon: AnimatedRotation(
            turns: -bearing / 360,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: CustomPaint(
              size: const Size.square(32),
              painter: CompassRose(
                north: scheme.primary,
                south: scheme.onSurfaceVariant,
                line: scheme.outline,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CompassRose extends CustomPainter {
  final Color north;
  final Color south;
  final Color line;

  const CompassRose({
    required this.north,
    required this.south,
    required this.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 1;
    final outline = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, radius, outline);

    final tick = Paint()
      ..color = line
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var side = 0; side < 4; side++) {
      final angle = side * math.pi / 2;
      final outer = Offset(
        center.dx + math.cos(angle) * (radius - 2),
        center.dy + math.sin(angle) * (radius - 2),
      );
      final inner = Offset(
        center.dx + math.cos(angle) * (radius - 5),
        center.dy + math.sin(angle) * (radius - 5),
      );
      canvas.drawLine(outer, inner, tick);
    }

    final northNeedle = Path()
      ..moveTo(center.dx, center.dy - 9)
      ..lineTo(center.dx - 4.5, center.dy + 1)
      ..lineTo(center.dx + 4.5, center.dy + 1)
      ..close();
    final southNeedle = Path()
      ..moveTo(center.dx, center.dy + 9)
      ..lineTo(center.dx - 4.5, center.dy - 1)
      ..lineTo(center.dx + 4.5, center.dy - 1)
      ..close();
    canvas.drawPath(northNeedle, Paint()..color = north);
    canvas.drawPath(southNeedle, Paint()..color = south);
    canvas.drawCircle(center, 1.5, Paint()..color = Palette.white);
  }

  @override
  bool shouldRepaint(CompassRose oldDelegate) =>
      north != oldDelegate.north ||
      south != oldDelegate.south ||
      line != oldDelegate.line;
}

class Pill extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback press;

  const Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.press,
  });

  @override
  Widget build(BuildContext context) {
    return Raft(
      radius: 20,
      child: InkWell(
        onTap: press,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
          child: Row(
            children: [
              Sign(
                icon,
                size: 18,
                color: Theme.of(context).colorScheme.secondary,
              ),
              const SizedBox(width: 7),
              Text(label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class Dot extends StatelessWidget {
  const Dot({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 72,
    height: 72,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Palette.blue.withValues(alpha: 0.16),
      shape: BoxShape.circle,
    ),
    child: Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: Palette.blue,
        shape: BoxShape.circle,
        border: Border.all(color: Palette.white, width: 3),
        boxShadow: Raft.shade,
      ),
    ),
  );
}
