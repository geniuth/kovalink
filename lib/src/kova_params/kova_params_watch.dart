// kova_gwlight_1222 (janpoo 12/22 18:48 '게이트웨이는 최대한 가벼워야해',
// 19:06 '2. B'): the app reads the comma's settings only while a screen that
// shows them is open. Wrap such a screen's content in [KovaParamsWatch].
import 'package:flutter/widgets.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';

/// Keeps [controller] reading (see [KovaParamsController.watch]) while this
/// is in the tree; a null controller watches nothing.
class KovaParamsWatch extends StatefulWidget {
  const KovaParamsWatch({
    super.key,
    required this.controller,
    required this.child,
  });

  final KovaParamsController? controller;
  final Widget child;

  @override
  State<KovaParamsWatch> createState() => _KovaParamsWatchState();
}

class _KovaParamsWatchState extends State<KovaParamsWatch> {
  @override
  void initState() {
    super.initState();
    widget.controller?.watch();
  }

  @override
  void didUpdateWidget(KovaParamsWatch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?.unwatch();
      widget.controller?.watch();
    }
  }

  @override
  void dispose() {
    widget.controller?.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
