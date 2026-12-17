import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// The app's paper, ink and teal: the shared kova design tokens v2
/// (docs/design/kova_design_tokens.json, the same bytes as kovaweb's;
/// kovalink_unified_ui_1217, janpoo 12/17 16:03 approved the unified settings
/// concept). App pages, sheets and dialogs take these. The driving HUD keeps
/// its own HudColors (drive_hud.dart); nothing here changes the road view's
/// drawing or what any control does.
abstract final class KovaTheme {
  static const paper = Color(0xFFF7F9FC);
  static const ink = Color(0xFF1B2839);
  static const muted = Color(0xFF657387);
  static const accent = Color(0xFF166B60);
  static const accentText = Color(0xFF166B60);
  static const accentTint = Color(0xFFE5F2EF);
  static const divider = Color(0xFFDFE5EC);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceLow = Color(0xFFEFF2F6);
  static const surfaceHigh = Color(0xFFE9EDF2);
  static const surfaceHighest = Color(0xFFDFE5EC);
  static const warning = Color(0xFF8A5800);
  static const danger = Color(0xFFA23F2D);
  static const dangerTint = Color(0xFFFFF1ED);
  static const onDangerTint = Color(0xFF934B3C);
  static const pending = Color(0xFF315EA8);
  static const success = Color(0xFF159453);

  /// Token radius.card / radius.button / radius.panel.
  static const cardRadius = 18.0;
  static const buttonRadius = 14.0;
  static const panelRadius = 12.0;

  static ThemeData light() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: Colors.white,
          primaryContainer: accentTint,
          onPrimaryContainer: ink,
          secondary: accent,
          onSecondary: Colors.white,
          secondaryContainer: accentTint,
          onSecondaryContainer: ink,
          surface: paper,
          onSurface: ink,
          onSurfaceVariant: muted,
          surfaceDim: const Color(0xFFE4E9ED),
          surfaceBright: surface,
          surfaceContainerLowest: surface,
          surfaceContainerLow: surfaceLow,
          surfaceContainer: paper,
          surfaceContainerHigh: surfaceHigh,
          surfaceContainerHighest: surfaceHighest,
          outline: muted,
          outlineVariant: divider,
          error: danger,
          onError: Colors.white,
          errorContainer: dangerTint,
          onErrorContainer: onDangerTint,
          surfaceTint: Colors.transparent,
        );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    // Token font sizes: small, body, bodyLarge, title, titleLarge, headline.
    final t = base.textTheme;
    final text = t
        .copyWith(
          bodySmall: t.bodySmall!.copyWith(fontSize: 13),
          bodyMedium: t.bodyMedium!.copyWith(fontSize: 15),
          bodyLarge: t.bodyLarge!.copyWith(fontSize: 16),
          titleMedium: t.titleMedium!.copyWith(fontSize: 18),
          titleLarge: t.titleLarge!.copyWith(fontSize: 24),
          headlineSmall: t.headlineSmall!.copyWith(fontSize: 30),
        )
        .apply(bodyColor: ink, displayColor: ink);
    return base.copyWith(
      scaffoldBackgroundColor: paper,
      canvasColor: paper,
      textTheme: text,
      iconTheme: const IconThemeData(color: ink),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
      ),
      // White cards on paper without an outline, as kovaweb's .kw-card.
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
      ),
      // Dialog titles stay at the former 24 now that the headline token is 30.
      dialogTheme: const DialogThemeData(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          height: 1.3,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: paper,
        modalBackgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: muted,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: accentTint,
        contentTextStyle: TextStyle(color: ink),
        actionTextColor: accentText,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: paper,
          border: Border.all(color: divider),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(color: ink, fontSize: 13),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: accentTint,
        height: 72,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        hintStyle: const TextStyle(color: muted),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: divider),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: divider,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: const ListTileThemeData(
        textColor: ink,
        iconColor: muted,
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        minVerticalPadding: 12,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accentText,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentText,
          minimumSize: const Size(48, 48),
        ),
      ),
    );
  }
}
