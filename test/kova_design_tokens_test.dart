// kovaweb design tokens (kova_kovaweb_1216, janpoo 12/16 09:06 '디자인은 링크와
// 콤마 웹이 같은 톤앤매너로'). docs/design/kova_design_tokens.json is the one token
// file, the same bytes as kovapilot
// openpilot/kovapilot/gateway/kovaweb/static/kova_design_tokens.json (its test pins
// the same SHA-256 and checks kovaweb.css). Here: KovaTheme is those values, so
// the web page and KovaLink keep one tone.
// v2 (kovalink_unified_ui_1217, janpoo 12/17 16:03 approved the unified
// settings concept): new values from that concept; the driving HUD keeps its
// own HudColors (only success is still the HUD's signal green).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kova_theme.dart';
import 'package:kovalink/src/features/road_view/hud/drive_hud.dart';

// The same constant as kovapilot test_kovaweb_tokens_1216.py.
const tokensSha256 =
    '912b11ce93438ec83713778b6990ef6faf7367711e425405dca905d9c35531a9';

final _file = File('docs/design/kova_design_tokens.json');

Color _hex(String value) =>
    Color(int.parse('FF${value.substring(1)}', radix: 16));

Map<String, dynamic> _tokens() =>
    jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;

double _radius(ShapeBorder? shape) =>
    ((shape! as RoundedRectangleBorder).borderRadius as BorderRadius).topLeft.x;

void main() {
  test('the token file is the shared one', () {
    expect(sha256.convert(_file.readAsBytesSync()).toString(), tokensSha256);
  });

  test('KovaTheme colors are the light tokens', () {
    final light = (_tokens()['color'] as Map)['light'] as Map;
    final theme = KovaTheme.light();
    final expected = <String, Color>{
      'paper': KovaTheme.paper,
      'ink': KovaTheme.ink,
      'muted': KovaTheme.muted,
      'divider': KovaTheme.divider,
      'accent': KovaTheme.accent,
      'accentText': KovaTheme.accentText,
      'accentTint': KovaTheme.accentTint,
      'onAccent': theme.colorScheme.onPrimary,
      'surface': theme.colorScheme.surfaceContainerLowest,
      'surfaceLow': theme.colorScheme.surfaceContainerLow,
      'surfaceHigh': theme.colorScheme.surfaceContainerHigh,
      'surfaceHighest': theme.colorScheme.surfaceContainerHighest,
      'warning': KovaTheme.warning,
      'danger': KovaTheme.danger,
      'dangerTint': theme.colorScheme.errorContainer,
      'onDangerTint': theme.colorScheme.onErrorContainer,
      'pending': KovaTheme.pending,
      'success': KovaTheme.success,
    };
    expect(light.keys.toSet(), expected.keys.toSet());
    for (final entry in expected.entries) {
      expect(
        entry.value.toARGB32(),
        _hex(light[entry.key] as String).toARGB32(),
        reason: entry.key,
      );
    }
  });

  test('radius, sizes, spacing and text sizes are the tokens', () {
    final tokens = _tokens();
    final radius = tokens['radius'] as Map;
    final size = tokens['size'] as Map;
    final space = tokens['space'] as Map;
    final font = tokens['font'] as Map;
    final theme = KovaTheme.light();
    expect(_radius(theme.cardTheme.shape), radius['card']);
    expect(
      _radius(theme.filledButtonTheme.style!.shape!.resolve(<WidgetState>{})),
      radius['button'],
    );
    expect(
      _radius(theme.outlinedButtonTheme.style!.shape!.resolve(<WidgetState>{})),
      radius['button'],
    );
    expect(
      (theme.inputDecorationTheme.border! as OutlineInputBorder)
          .borderRadius
          .topLeft
          .x,
      radius['input'],
    );
    final tooltip = theme.tooltipTheme.decoration! as BoxDecoration;
    expect(
      (tooltip.borderRadius! as BorderRadius).topLeft.x,
      radius['tooltip'],
    );
    expect(
      theme.filledButtonTheme.style!.minimumSize!
          .resolve(<WidgetState>{})!
          .height,
      size['touchMin'],
    );
    expect(theme.navigationBarTheme.height, size['navBar']);
    final padding = theme.listTileTheme.contentPadding! as EdgeInsets;
    expect(padding.left, space['listHorizontal']);
    expect(padding.top, space['listVertical']);
    expect(theme.listTileTheme.minVerticalPadding, space['listMinVertical']);
    // sizes are the theme's typography geometry, as Theme.of localizes it
    final text = ThemeData.localize(
      theme,
      theme.typography.geometryThemeFor(ScriptCategory.englishLike),
    ).textTheme;
    expect(text.bodySmall!.fontSize, font['small']);
    expect(text.bodyMedium!.fontSize, font['body']);
    expect(text.bodyLarge!.fontSize, font['bodyLarge']);
    expect(text.titleMedium!.fontSize, font['title']);
    expect(text.titleLarge!.fontSize, font['titleLarge']);
    expect(text.headlineSmall!.fontSize, font['headline']);
  });

  test('states name existing colors and dark has every color', () {
    final tokens = _tokens();
    final colors = tokens['color'] as Map;
    final light = colors['light'] as Map;
    final dark = colors['dark'] as Map;
    expect(dark.keys.toSet(), light.keys.toSet());
    final state = tokens['state'] as Map;
    expect(state.keys.toSet(), {'waiting', 'error', 'success', 'warning'});
    for (final color in state.values) {
      expect(light.containsKey(color), isTrue, reason: '$color');
    }
  });

  test('success is still the HUD signal green', () {
    expect(KovaTheme.success.toARGB32(), HudColors.signalGreen.toARGB32());
  });
}
