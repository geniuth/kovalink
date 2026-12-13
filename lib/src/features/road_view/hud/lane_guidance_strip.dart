import 'package:flutter/material.dart';
import 'package:kovalink/src/features/road_view/hud/drive_hud.dart';
import 'package:kovalink/src/models/road_scene.dart';

/// Reported lanes, left to right. Blue means recommended, never current lane.
/// Stateless so an omitted/empty list removes every arrow on the next frame.
/// Compact navigation-only cells keep a short lane list from spanning the rail.
/// Every reported lane remains visible when the available width is constrained.
class LaneGuidanceStrip extends StatelessWidget {
  const LaneGuidanceStrip({
    required this.lanes,
    this.dense = false,
    this.prominent = false,
    super.key,
  });

  static const height = 24.0;
  static const cellWidth = 28.0;
  static const iconSize = 16.0;
  final List<LaneGuide> lanes;
  final bool dense;
  final bool prominent;
  // Retained for callers; neither screen size nor the legacy emphasis flags
  // enlarge navigation lanes above the compact size.
  static double heightFor(BuildContext context) => height;

  @override
  Widget build(BuildContext context) {
    if (lanes.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.center,
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox(
        key: const ValueKey('lane-guidance-strip'),
        width: lanes.length * cellWidth,
        height: height,
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (var index = 0; index < lanes.length; index++)
              Expanded(child: _lane(lanes[index], index)),
          ],
        ),
      ),
    );
  }

  Widget _lane(LaneGuide lane, int index) => Semantics(
    label:
        '왼쪽부터 ${index + 1}번째 차로, '
        '${lane.directions.isEmpty ? '방향 정보 없음' : lane.directions.map(_label).join(', ')}, '
        '${lane.recommended ? '권장 차로' : '일반 차로'}',
    excludeSemantics: true,
    child: Container(
      key: ValueKey('guidance-lane-$index'),
      margin: const EdgeInsets.symmetric(horizontal: 1),
      padding: const EdgeInsets.fromLTRB(1, 1, 1, 2),
      decoration: BoxDecoration(
        color: lane.recommended ? HudColors.blue : const Color(0x1F15191E),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                textDirection: TextDirection.ltr,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (lane.directions.isEmpty)
                    Icon(
                      Icons.remove_rounded,
                      size: iconSize,
                      color: lane.recommended ? Colors.white : HudColors.ink,
                    ),
                  if (lane.directions.length == 2 &&
                      lane.directions.contains(LaneDirection.straight) &&
                      (lane.directions.contains(LaneDirection.right) ||
                          lane.directions.contains(LaneDirection.left)))
                    CustomPaint(
                      key: ValueKey('lane-combined-arrow-$index'),
                      size: const Size(19.2, iconSize),
                      painter: _BranchArrow(
                        left: lane.directions.contains(LaneDirection.left),
                        color: lane.recommended ? Colors.white : HudColors.ink,
                      ),
                    )
                  else
                    for (final direction in lane.directions)
                      Icon(
                        switch (direction) {
                          LaneDirection.left => Icons.turn_left_rounded,
                          LaneDirection.right => Icons.turn_right_rounded,
                          LaneDirection.uTurn => Icons.u_turn_left_rounded,
                          LaneDirection.straight => Icons.arrow_upward_rounded,
                        },
                        size: iconSize,
                        color: lane.recommended ? Colors.white : HudColors.ink,
                      ),
                ],
              ),
            ),
          ),
          // An inset solid bar stays distinct from the blue cell boundary.
          // Divider's half-pixel stroke was faint at 1x on dense screens.
          const SizedBox(height: 1),
          SizedBox(
            height: 3,
            child: Center(
              child: lane.recommended
                  ? SizedBox(
                      key: ValueKey('lane-recommendation-$index'),
                      width: 16,
                      height: 3,
                      child: const ColoredBox(color: Colors.white),
                    )
                  : null,
            ),
          ),
        ],
      ),
    ),
  );

  static String _label(LaneDirection direction) => switch (direction) {
    LaneDirection.left => '좌회전',
    LaneDirection.right => '우회전',
    LaneDirection.straight => '직진',
    LaneDirection.uTurn => '유턴',
  };
}

/// A shared stem keeps both directions readable at 1x instead of shrinking
/// two complete icons side by side. Semantics remain the reported directions.
class _BranchArrow extends CustomPainter {
  const _BranchArrow({required this.left, required this.color});
  final bool left;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 20);
    if (left) {
      canvas.translate(24, 0);
      canvas.scale(-1, 1);
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8, 18)
        ..lineTo(8, 2)
        ..moveTo(3, 7)
        ..lineTo(8, 2)
        ..lineTo(13, 7)
        ..moveTo(8, 15)
        ..lineTo(8, 13)
        ..quadraticBezierTo(8, 10, 12, 10)
        ..lineTo(21, 10)
        ..moveTo(17, 6)
        ..lineTo(21, 10)
        ..lineTo(17, 14),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BranchArrow oldDelegate) =>
      oldDelegate.left != left || oldDelegate.color != color;
}
