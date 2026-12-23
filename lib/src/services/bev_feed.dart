import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the native bird's-eye view reports, twice a second.
@immutable
class BevStatus {
  const BevStatus({
    this.live = false,
    this.parked = false,
    this.peer = '',
    this.vision = '',
    this.canSet,
  });

  factory BevStatus.fromMap(Map<Object?, Object?> map) => BevStatus(
    live: map['live'] == true,
    parked: map['park'] == true,
    peer: map['peer'] is String ? map['peer']! as String : '',
    vision: map['vision'] is String ? map['vision']! as String : '',
    canSet: map['canSet'] is bool ? map['canSet']! as bool : null,
  );

  /// A comma frame arrived in the last 1.5 s.
  final bool live;

  /// The car is in P.
  final bool parked;

  /// The comma's address, '' before the first frame.
  final String peer;

  /// Camera recognition on this phone, '' when it does not run.
  final String vision;

  /// The car's CAN signals were analysed once; null = this comma cannot say
  /// (older kovapilot).
  final bool? canSet;

  @override
  bool operator ==(Object other) =>
      other is BevStatus &&
      other.live == live &&
      other.parked == parked &&
      other.peer == peer &&
      other.vision == vision &&
      other.canSet == canSet;

  @override
  int get hashCode => Object.hash(live, parked, peer, vision, canSet);
}

/// The bird's-eye view of the ID.4 BEV app inside KovaLink. The renderer is
/// a separate native module that only some builds carry (see
/// android/app/build.gradle.kts, KOVA_BEV_MODULE); without it [available]
/// stays false and the app keeps its own road view.
///
/// It draws what the comma worked out (lanes, path, radar), the car's own CAN
/// signals and what this phone recognised in the comma's camera video.
/// Display only: nothing here is sent to the car.
class BevFeed extends ChangeNotifier {
  BevFeed({
    this._calls = const MethodChannel('kovalink/bev'),
    this._status = const EventChannel('kovalink/bev/status'),
  });

  final MethodChannel _calls;
  final EventChannel _status;

  /// Keeps the view through a short gap; it says itself that data stopped.
  static const hold = Duration(seconds: 5);

  bool _available = false;
  bool _enabled = false;
  bool _recognize = true;
  bool _showing = false;
  bool _disposed = false;
  BevStatus _value = const BevStatus();
  StreamSubscription<Object?>? _events;
  Timer? _gap;

  bool get available => _available;
  BevStatus get value => _value;

  /// The drive screen should draw the bird's-eye view.
  bool get showing => _showing;

  Future<void> load() async {
    try {
      _available = await _calls.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      _available = false;
    } on PlatformException {
      _available = false;
    }
    if (_disposed) return;
    _apply();
    if (_available) notifyListeners();
  }

  /// Follows the settings: [enabled] shows the view, [recognize] runs the
  /// camera recognition on this phone.
  void configure({required bool enabled, required bool recognize}) {
    if (_enabled == enabled && _recognize == recognize) return;
    _enabled = enabled;
    _recognize = recognize;
    _apply();
  }

  void _apply() {
    if (!_available) return;
    unawaited(
      _calls
          .invokeMethod<void>('setRecognize', _recognize)
          .catchError((Object _) {}),
    );
    if (_enabled) {
      _events ??= _status.receiveBroadcastStream().listen(
        (event) => _take(event is Map ? BevStatus.fromMap(event) : null),
        onError: (Object _) => _take(null),
      );
    } else if (_events case final events?) {
      _events = null;
      unawaited(events.cancel());
      _gap?.cancel();
      _gap = null;
      _set(const BevStatus(), false);
    }
  }

  void _take(BevStatus? next) {
    if (_disposed || !_enabled) return;
    final value = next ?? const BevStatus();
    if (value.live) {
      _gap?.cancel();
      _gap = null;
      _set(value, true);
      return;
    }
    if (_showing) {
      _gap ??= Timer(hold, () {
        _gap = null;
        _set(_value, false);
      });
    }
    _set(value, _showing);
  }

  void _set(BevStatus value, bool showing) {
    if (_disposed || (value == _value && showing == _showing)) return;
    _value = value;
    _showing = showing;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _gap?.cancel();
    unawaited(_events?.cancel() ?? Future<void>.value());
    super.dispose();
  }
}
