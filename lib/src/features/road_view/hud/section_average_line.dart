import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kovalink/src/features/road_view/hud/drive_hud.dart';
import 'package:kovalink/src/models/display_units.dart';
import 'package:kovalink/src/models/road_scene.dart';

/// Text of the section enforcement average (gateway `sectionAverage`):
/// `구간 평균 83 · 남은 3.0 km · 목표 97`. Unknown parts are left out;
/// `cannot_meet` puts `못 맞춤` in the target place, `start_unknown` drops the
/// target, `unknown` shows the limit only (`구간 80`). Display only.
class SectionAverageParts {
  const SectionAverageParts({
    required this.head,
    this.remaining,
    this.target,
    this.dimTarget = false,
  });

  /// `구간 평균 83`, or `구간 80` (limit) when the average is unknown.
  final String head;

  /// `남은 3.0 km`.
  final String? remaining;

  /// `목표 97` or `못 맞춤`.
  final String? target;

  /// The target is a number the car does not use (`applied` false): drawn
  /// faint, as a value shown only.
  final bool dimTarget;

  List<String> get parts => [head, ?remaining, ?target];
  String get text => parts.join(' · ');

  /// Null outside a section and while telemetry is not fresh.
  static SectionAverageParts? of(RoadScene scene, SpeedUnit unit) {
    final section = scene.sectionAverage;
    if (!scene.telemetryFresh || section == null) return null;
    int speed(double kph) => unit.fromKph(kph).round();
    final limit = '구간 ${speed(section.limitKph)}';
    if (section.state == SectionAverageState.unknown) {
      return SectionAverageParts(head: limit);
    }
    final average = section.averageKph;
    final remaining = section.remainingMeters;
    final target = switch (section.state) {
      SectionAverageState.ok when section.targetKph != null =>
        '목표 ${speed(section.targetKph!)}',
      SectionAverageState.cannotMeet => '못 맞춤',
      _ => null,
    };
    return SectionAverageParts(
      head: average == null ? limit : '구간 평균 ${speed(average)}',
      remaining: remaining == null ? null : '남은 ${formatDistance(remaining)}',
      target: target,
      dimTarget:
          section.state == SectionAverageState.ok &&
          target != null &&
          !section.applied,
    );
  }
}

/// Section average on the scene HUD, in the `LIMIT` text style of the
/// instrument bank. One line under SET / GEAR / LIMIT on wide screens;
/// [stacked] one part per line beside the speed on narrow ones.
class SectionAverageLine extends StatelessWidget {
  const SectionAverageLine({
    required this.parts,
    required this.ink,
    required this.muted,
    this.stacked = false,
    super.key,
  });

  final SectionAverageParts parts;
  final Color ink;
  final Color muted;
  final bool stacked;

  static const fontSize = 15.0;

  /// Narrow scene HUD: the room right of the speed number row, sized for
  /// any three-digit speed so nothing moves as the speed changes.
  static Rect besideSpeed(
    BuildContext context, {
    required double left,
    required double top,
    required double bankWidth,
    required SpeedUnit unit,
  }) {
    final scale = math.min(
      MediaQuery.textScalerOf(context).scale(14) / 14,
      1.35,
    );
    var base = DefaultTextStyle.of(context).style;
    if (MediaQuery.boldTextOf(context)) {
      base = base.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    double width(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(scale),
        maxLines: 1,
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    var digits = 0.0;
    for (var digit = 0; digit < 10; digit++) {
      digits = math.max(digits, width('$digit$digit$digit', speedStyle));
    }
    final row = digits + 10 + width(unit.label, const TextStyle(fontSize: 14));
    // The bank scales its whole number row down when it is wider. Text
    // layout may round the row height down, so keep 2 px clear of it.
    final fit = math.min(1.0, bankWidth / row);
    final x = left + row * fit + 12;
    return Rect.fromLTRB(
      x,
      top,
      math.max(x, left + bankWidth),
      top + math.max(0.0, (64 * scale * fit).floorToDouble() - 2),
    );
  }

  /// The scene HUD speed number (kept in step with `DriveHud`).
  static const speedStyle = TextStyle(
    fontSize: 64,
    height: 1,
    fontWeight: FontWeight.w500,
    letterSpacing: -3,
  );

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: fontSize, height: 1, color: ink);
    Widget part(String text, {bool target = false}) => Text(
      text,
      key: target ? const ValueKey('section-average-target') : null,
      maxLines: 1,
      softWrap: false,
      style: target && parts.dimTarget ? style.copyWith(color: muted) : style,
    );
    final children = [
      part(parts.head),
      if (parts.remaining != null) part(parts.remaining!),
      if (parts.target != null) part(parts.target!, target: true),
    ];
    return IgnorePointer(
      child: Semantics(
        label: parts.text,
        child: ExcludeSemantics(
          child: FittedBox(
            key: ValueKey(
              stacked ? 'section-average-stack' : 'section-average-line',
            ),
            fit: BoxFit.scaleDown,
            alignment: stacked ? Alignment.centerRight : Alignment.centerLeft,
            child: stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (index, child) in children.indexed) ...[
                        if (index > 0) const SizedBox(height: 4),
                        child,
                      ],
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, child) in children.indexed) ...[
                        if (index > 0) Text(' · ', style: style),
                        child,
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Section average on the camera HUD: one line on the light glass the speed
/// sign labels and support pill use, so it reads over video.
class SectionAverageRow extends StatelessWidget {
  const SectionAverageRow({
    required this.parts,
    this.alignment = Alignment.centerRight,
    super.key,
  });

  final SectionAverageParts parts;
  final AlignmentGeometry alignment;

  static const fontSize = 13.0;
  static const maxScale = 1.3;

  /// Height [HudLayout] reserves for the row at [textScale].
  static double heightFor(double textScale) =>
      (8 + fontSize * 1.2 * math.min(textScale, maxScale)).ceilToDouble();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: fontSize,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: HudColors.ink,
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return IgnorePointer(
      child: SizedBox(
        height: heightFor(scale),
        child: Align(
          alignment: alignment,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: maxScale),
            ),
            child: Semantics(
              label: parts.text,
              child: ExcludeSemantics(
                child: DecoratedBox(
                  key: const ValueKey('section-average-row'),
                  decoration: BoxDecoration(
                    color: HudColors.glass,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(parts.head, style: style),
                          if (parts.remaining != null) ...[
                            const Text(' · ', style: style),
                            Text(parts.remaining!, style: style),
                          ],
                          if (parts.target != null) ...[
                            const Text(' · ', style: style),
                            Text(
                              parts.target!,
                              key: const ValueKey('section-average-target'),
                              style: parts.dimTarget
                                  ? style.copyWith(color: HudColors.muted)
                                  : style,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
