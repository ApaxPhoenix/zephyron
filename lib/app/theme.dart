import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_left.dart';
import 'package:flutter_solar_icons/linear/close.dart';
import 'package:zephyron/widgets/frame/sign.dart';

class Palette {
  static const blue = Color(0xFF0052FF);
  static const sky = Color(0xFF578BFA);
  static const navy = Color(0xFF001D5C);
  static const ink = Color(0xFF0A0B0D);
  static const white = Color(0xFFFFFFFF);

  static const tide = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0041D9), blue, Color(0xFF2266FF)],
  );

  static const gap = 16.0;
  static const corner = 14.0;
  static const block = 20.0;
  static const row = EdgeInsets.symmetric(horizontal: gap, vertical: 4);
  static const tab = EdgeInsets.symmetric(horizontal: 4, vertical: 6);
  static const font = 'Geist';
  static const mono = 'GeistMono';

  static ThemeData compose(Brightness brightness) {
    final light = brightness == Brightness.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: light ? blue : sky,
      onPrimary: light ? white : ink,
      primaryContainer: light ? const Color(0xFFE6EEFF) : navy,
      onPrimaryContainer: light ? blue : sky,
      secondary: light ? blue : sky,
      onSecondary: light ? white : ink,
      tertiary: light ? blue : sky,
      onTertiary: light ? white : ink,
      tertiaryContainer: light ? const Color(0xFFE6EEFF) : navy,
      onTertiaryContainer: light ? blue : sky,
      error: light ? const Color(0xFFC42234) : const Color(0xFFFF7A7A),
      onError: light ? white : ink,
      surface: light ? white : ink,
      surfaceContainerLowest: light ? white : ink,
      surfaceContainerLow: light ? white : const Color(0xFF141519),
      surfaceContainer: light
          ? const Color(0xFFF2F4F7)
          : const Color(0xFF1C1E23),
      surfaceContainerHigh: light
          ? const Color(0xFFEDF1F4)
          : const Color(0xFF26292F),
      surfaceContainerHighest: light
          ? const Color(0xFFDDE2E8)
          : const Color(0xFF32353D),
      onSurface: light ? ink : white,
      onSurfaceVariant: light
          ? const Color(0xFF5B616E)
          : const Color(0xFF8F96A3),
      inverseSurface: light ? ink : white,
      onInverseSurface: light ? white : ink,
      inversePrimary: light ? sky : blue,
      outline: light ? const Color(0xFFC3CAD4) : const Color(0xFF464B55),
      outlineVariant: light ? const Color(0xFFE4E8ED) : const Color(0xFF26292F),
    );

    TextStyle type(double size, [FontWeight weight = FontWeight.w400]) =>
        TextStyle(
          fontFamily: font,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: size < 20 ? 0 : -0.3,
          color: scheme.onSurface,
        );

    final muted = scheme.onSurfaceVariant;
    final round = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(corner),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(corner),
      borderSide: BorderSide.none,
    );

    return ThemeData(
      colorScheme: scheme,
      fontFamily: font,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        displayMedium: type(45),
        headlineMedium: type(28, FontWeight.w500),
        headlineSmall: type(24, FontWeight.w500),
        titleLarge: type(22, FontWeight.w500),
        titleMedium: type(16, FontWeight.w500),
        titleSmall: type(14, FontWeight.w500),
        bodyLarge: type(16),
        bodyMedium: type(14),
        bodySmall: type(12).copyWith(color: muted),
        labelLarge: type(14, FontWeight.w500),
        labelMedium: type(12, FontWeight.w500),
        labelSmall: type(11, FontWeight.w500).copyWith(color: muted),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: type(17, FontWeight.w600),
        actionsPadding: const EdgeInsets.only(right: 12),
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) =>
            const Halo(AltArrowLeftLinearIcon(), size: 18),
        closeButtonIconBuilder: (_) => const Halo(CloseLinearIcon()),
      ),
      iconTheme: IconThemeData(color: scheme.onSurface),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(double.infinity, 50),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.surfaceContainerHigh,
          disabledForegroundColor: muted,
          shape: round,
          elevation: 0,
          textStyle: type(15, FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          disabledBackgroundColor: scheme.surfaceContainerHigh,
          disabledForegroundColor: muted,
          shape: round,
          textStyle: type(15, FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          disabledForegroundColor: muted.withValues(alpha: 0.6),
          shape: round,
          textStyle: type(15, FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          disabledForegroundColor: muted.withValues(alpha: 0.6),
          side: BorderSide.none,
          shape: round,
          textStyle: type(15, FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        prefixIconColor: muted,
        suffixIconColor: muted,
        hintStyle: type(15).copyWith(color: muted),
        labelStyle: type(14).copyWith(color: muted),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(white),
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              (states.contains(WidgetState.selected) ? blue : scheme.outline)
                  .withValues(
                    alpha: states.contains(WidgetState.disabled) ? 0.4 : 1,
                  ),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: scheme.outline, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.outline,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainer,
        selectedColor: scheme.primary,
        labelStyle: type(13, FontWeight.w500),
        secondaryLabelStyle: type(
          13,
          FontWeight.w500,
        ).copyWith(color: scheme.onPrimary),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.all(6),
        showCheckmark: false,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(block),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.outlineVariant,
        circularTrackColor: scheme.outlineVariant,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: gap),
        minVerticalPadding: 10,
        titleTextStyle: type(15.5, FontWeight.w500),
        subtitleTextStyle: type(13).copyWith(color: muted, height: 1.35),
        selectedTileColor: scheme.primaryContainer,
        iconColor: scheme.onSurface,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: light ? white : scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: light ? 0.3 : 0.8),
        elevation: 12,
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(block),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: round,
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: scheme.primary,
        textColor: scheme.onPrimary,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: muted,
        indicator: ShapeDecoration(
          color: scheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        splashBorderRadius: BorderRadius.circular(99),
        labelStyle: type(14, FontWeight.w600),
        unselectedLabelStyle: type(14, FontWeight.w500),
      ),
    );
  }

  static ButtonStyle solid(ColorScheme scheme) => IconButton.styleFrom(
    backgroundColor: scheme.primary,
    foregroundColor: scheme.onPrimary,
    disabledBackgroundColor: scheme.surfaceContainerHigh,
    disabledForegroundColor: scheme.onSurfaceVariant,
    minimumSize: const Size.square(44.0),
    padding: EdgeInsets.zero,
    iconSize: 22,
  );

  static ButtonStyle round(ColorScheme scheme, {double size = 40.0}) =>
      IconButton.styleFrom(
        backgroundColor: scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
        disabledBackgroundColor: scheme.surfaceContainer,
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        iconSize: 21,
      );

  static InputDecoration field(
    BuildContext context,
    String hint, {
    Widget? prefix,
    Widget? suffix,
  }) {
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(22.0),
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      hintText: hint,
      isDense: true,
      counterText: '',
      prefixIcon: prefix == null
          ? null
          : Center(widthFactor: 1, heightFactor: 1, child: prefix),
      prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      border: shape,
      enabledBorder: shape,
      focusedBorder: shape,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16.0,
        vertical: 12.0,
      ),
    );
  }
}
