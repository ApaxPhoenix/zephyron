import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:zephyron/app/theme.dart';
import 'package:zephyron/app/tree.dart';
import 'package:zephyron/services/security/shield.dart';
import 'package:zephyron/services/transport/courier.dart';
import 'package:zephyron/services/transport/launch.dart';

class Zephyron extends StatefulWidget {
  const Zephyron({super.key});

  @override
  State<Zephyron> createState() => _Zephyron();
}

class _Zephyron extends State<Zephyron> with WidgetsBindingObserver {
  static final GlobalKey<NavigatorState> navigator = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      const actions = QuickActions();
      actions.initialize((type) {
        if (type == 'panic') {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => navigator.currentState?.pushNamed('/auth/panic'),
          );
        } else {
          Launch.wanted.value = type;
        }
      });
      actions.setShortcutItems(const [
        ShortcutItem(type: 'trustee', localizedTitle: 'Add a trustee'),
        ShortcutItem(type: 'code', localizedTitle: 'Show my code'),
        ShortcutItem(type: 'lock', localizedTitle: 'Lock now'),
        ShortcutItem(type: 'panic', localizedTitle: 'Panic wipe'),
      ]);
    } catch (error) {
      developer.log(
        'Failed to register the launcher shortcuts',
        name: '_Zephyron.shortcuts',
        level: 900,
        error: error,
      );
    }
  }

  @override
  void dispose() {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (error) {
      developer.log(
        'Failed to cleanly unbind lifecycle observer during _Zephyron disposal',
        name: '_Zephyron.dispose',
        level: 800,
        error: error,
        stackTrace: StackTrace.current,
      );
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Courier.instance.verified = null;
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.immersiveSticky,
        overlays: [],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: Courier.instance.theme,
      builder: (context, mode, _) {
        return MaterialApp(
          navigatorKey: navigator,
          title: 'Zephyron',
          debugShowMaterialGrid: false,
          debugShowCheckedModeBanner: false,
          showSemanticsDebugger: false,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          theme: Palette.compose(Brightness.light),
          darkTheme: Palette.compose(Brightness.dark),
          themeMode: mode,
          builder: (context, child) => Curtain(
            enabled: Courier.instance.shielded,
            child: child ?? const SizedBox.shrink(),
          ),
          onGenerateRoute: Tree.compose,
          onGenerateInitialRoutes: (_) => [
            Tree.compose(const RouteSettings(name: '/'))!,
          ],
        );
      },
    );
  }
}
