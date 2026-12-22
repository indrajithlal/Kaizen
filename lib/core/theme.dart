import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class Nord {
  static const snow = Color(0xffeceff4);
  static const card = Color(0xffe5e9f0);
  static const border = Color(0xffd8dee9);
  static const ink = Color(0xff2e3440);
  static const slate = Color(0xff3b4252);
  static const muted = Color(0xff4c566a);
  static const blue = Color(0xff5e81ac);
  static const cyan = Color(0xff88c0d0);
  static const green = Color(0xffa3be8c);
  static const yellow = Color(0xffebcb8b);
  static const red = Color(0xffbf616a);
  static const purple = Color(0xffb48ead);

  static final bars = SystemUiOverlayStyle.dark.copyWith(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: snow,
    systemNavigationBarIconBrightness: Brightness.dark,
  );
}

final _chipLabelColor = WidgetStateColor.resolveWith(
  (states) => states.contains(WidgetState.selected) ? Nord.snow : Nord.ink,
);

final nordTheme = ThemeData(
  useMaterial3: true,
  fontFamily: 'Outfit',
  scaffoldBackgroundColor: Nord.snow,
  colorScheme: ColorScheme.fromSeed(seedColor: Nord.blue).copyWith(
    primary: Nord.slate,
    onPrimary: Nord.snow,
    surface: Nord.snow,
    onSurface: Nord.ink,
    onSurfaceVariant: Nord.muted,
    surfaceContainer: Nord.card,
    surfaceContainerHigh: Nord.card,
    outlineVariant: Nord.border,
    secondary: Nord.blue,
    error: Nord.red,
  ),
  textTheme: const TextTheme(
    headlineLarge: TextStyle(
      fontSize: 36,
      fontWeight: FontWeight.w800,
      height: 1.1,
      color: Nord.ink,
    ),
    titleLarge: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w700,
      color: Nord.ink,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: Nord.ink,
    ),
    bodyLarge: TextStyle(fontSize: 16, color: Nord.ink),
    bodySmall: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: Nord.muted,
    ),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Nord.snow,
    foregroundColor: Nord.ink,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleTextStyle: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: Nord.ink,
    ),
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: Nord.snow,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    titleTextStyle: const TextStyle(
      fontFamily: 'Outfit',
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: Nord.ink,
    ),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: Nord.snow,
    surfaceTintColor: Colors.transparent,
    showDragHandle: true,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
  ),
  popupMenuTheme: PopupMenuThemeData(
    color: Nord.snow,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ),
  snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Nord.slate,
    contentTextStyle: const TextStyle(
      fontFamily: 'Outfit',
      color: Nord.snow,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
    actionTextColor: Nord.cyan,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: Nord.card,
    selectedColor: Nord.slate,
    checkmarkColor: Nord.snow,
    side: BorderSide.none,
    shape: const StadiumBorder(),
    labelStyle: TextStyle(
      fontFamily: 'Outfit',
      fontWeight: FontWeight.w600,
      color: _chipLabelColor,
    ),
    secondaryLabelStyle: TextStyle(
      fontFamily: 'Outfit',
      fontWeight: FontWeight.w600,
      color: _chipLabelColor,
    ),
  ),
  dividerTheme: const DividerThemeData(color: Nord.border, thickness: 1),
  switchTheme: SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.selected) ? Nord.snow : Nord.muted,
    ),
    trackColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.selected) ? Nord.slate : Nord.border,
    ),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  ),
  tabBarTheme: const TabBarThemeData(
    labelColor: Nord.ink,
    unselectedLabelColor: Nord.muted,
    indicatorColor: Nord.slate,
    dividerColor: Nord.border,
    labelStyle: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700),
    unselectedLabelStyle: TextStyle(
      fontFamily: 'Outfit',
      fontWeight: FontWeight.w600,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Nord.card,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Nord.blue, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Nord.red, width: 1.5),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: Nord.red, width: 1.5),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: Nord.slate,
      foregroundColor: Nord.snow,
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: 'Outfit',
        fontWeight: FontWeight.w700,
      ),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: Nord.slate,
      textStyle: const TextStyle(
        fontFamily: 'Outfit',
        fontWeight: FontWeight.w600,
      ),
    ),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    elevation: 0,
    backgroundColor: Nord.snow,
    surfaceTintColor: Colors.transparent,
    indicatorColor: Nord.border,
    labelTextStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Outfit',
        color: Nord.slate,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  ),
  floatingActionButtonTheme: FloatingActionButtonThemeData(
    backgroundColor: Nord.border,
    foregroundColor: Nord.slate,
    elevation: 3,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
  ),
);
