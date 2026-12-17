// kovalink_webtab_1217 (janpoo 12/17 10:03 글 1582926276996366438 '설정의
// kovapilot 탭을 누르면 그 아래는 현재 구성한 kovaweb 8085을 연결해서 보여주고
// 연결이 안되있다면 접속 시도 버튼을 보여주면 되겠어'): the settings >
// kovapilot tab is the comma's settings web (kovaweb) inside the app, or one
// line why not and '접속 시도'.
//
// The view goes to kovaweb's own origin only (https, the comma's private
// Wi-Fi IPv4, 8085 - [kovawebKeeps]); nothing goes to another app or the
// browser. JavaScript is on (kovaweb needs it) without any JavaScript
// channel; no app token, pin or other header goes to the page (kovaweb
// refuses an Authorization header anyway), no file is read. kovaweb's own
// login cookie stays in the web view, so a browser registered on kovaweb
// opens straight away the next time.
//
// TLS: [judgeKovawebTls] in the web view's TLS error callback only - the
// certificate of that very error must have the comma's pin, and the view and
// target that asked must still be the current ones (a late callback of an
// older view is cancelled and changes nothing on screen). Nothing is checked
// beforehand to answer later, and nothing is proceeded without that check.
// 한계 (숨기지 않음, '강제 핀' 아님): 플랫폼 기본 인증 검증 + 자체서명 오류 시 핀 비교,
// 모든 연결의 강제 핀 검증은 아님. 핀 비교는 플랫폼이 인증서 검증 오류를 낼 때만 돎.
// 플랫폼 검증을 통과하는 인증서(정상 PKI·사용자/기관 설치 CA)에는 비교가 안 돎 — 앱 API 의
// 엄격한 핀보다 약함. Android 는 오류 때만 불리고 승인이 캐시될 수 있음(지우는 공개 API 없음).
//
// Cookies: the web view's cookie store belongs to one comma (its pin, in the
// app settings; never trusted on its own on fresh start). Before another comma's kovaweb opens - another pin, even at
// the same IP - the store is cleared and nothing is requested until that has
// finished; when clearing fails nothing opens. Removing the registration of
// that comma clears it too ([KovawebCookieKeeper]).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// What the tab hands one web view: the rules, bound to that view's target
/// and generation. A view that is not current any more is told so by
/// [isCurrent]; everything it reports then is ignored.
abstract interface class KovawebSurfaceHost {
  KovawebTarget get target;

  /// False once this view was replaced or the tab went away.
  bool get isCurrent;

  /// Keep a navigation to [url] in the view (kovaweb's origin only).
  bool keeps(String url);

  /// The TLS error callback: true only when the error may be passed
  /// ([judgeKovawebTls]); anything else is to be cancelled.
  bool passTls({
    required String? scheme,
    required String? host,
    required int? port,
    required List<int>? certificateDer,
  });

  /// The main frame finished loading [url].
  void finished(String url);

  /// The main frame failed.
  void failed(KovawebProblem problem);

  /// A `window.confirm` of the page (kovaweb asks before a restart and the
  /// like); false when this view is not current.
  Future<bool> confirm(String message);
}

/// One web view for one target.
abstract class KovawebSurface {
  Widget build(BuildContext context);

  /// Installs all restrictions and callbacks before any network request.
  Future<void> initialize();
  Future<void> load();

  /// Completes only once this surface can no longer use the cookie store.
  Future<void> close();
}

typedef KovawebSurfaceFactory =
    KovawebSurface Function(KovawebSurfaceHost host);

/// The web views' cookie store.
abstract interface class KovawebCookies {
  /// Removes every cookie; throws when that fails.
  Future<void> clear();
}

/// The platform's web view (webview_flutter), or null where there is none
/// (e.g. under `flutter test`).
KovawebSurfaceFactory? defaultKovawebSurfaceFactory() =>
    kovawebFactoryFor(WebViewPlatform.instance);

@visibleForTesting
KovawebSurfaceFactory? kovawebFactoryFor(WebViewPlatform? platform) =>
    platform == null ? null : _noIsolatedSurface;

// The pinned public Android/WK controllers expose neither an acknowledged
// destroy/drain nor a per-view isolated cookie profile. Do not create even
// the first native surface: its old page could still issue requests on a
// reused IP after the user switches. Removing a widget is not a receipt.
KovawebSurface _noIsolatedSurface(KovawebSurfaceHost _) =>
    throw const _IsolationUnavailable();

class _IsolationUnavailable implements Exception {
  const _IsolationUnavailable();
}

KovawebCookies? defaultKovawebCookies() =>
    WebViewPlatform.instance == null ? null : WebViewKovawebCookies();

class WebViewKovawebCookies implements KovawebCookies {
  // Returns false when there were none; a failure throws.
  @override
  Future<void> clear() => WebViewCookieManager().clearCookies();
}

/// Whose kovaweb cookies the web views keep (see the file comment).
class KovawebCookieKeeper {
  KovawebCookieKeeper({
    this.settings,
    this.cookies,
    this.closeTimeout = const Duration(seconds: 5),
  });
  final Duration closeTimeout;

  /// Optional durable marker, never a source of authority after restart.
  final SettingsController? settings;

  /// Null: no web view here, nothing can be cleared (nothing opens).
  final KovawebCookies? cookies;

  GatewayPin? _owner;
  GatewayPin? _claiming;
  Future<void> _pending = Future.value();
  Set<String>? _registered;

  // Never trust a legacy/pre-crash disk marker by itself. Each fresh keeper
  // must clear once. Even an unrelated later settings write that flushes a
  // previously failed snapshot cannot authorize reuse on restart.
  GatewayPin? get owner => _owner;
  KovawebSurface? _active;
  bool _unsafe = false;
  bool _revoked = false;
  int _revision = 0;

  bool permits(GatewayPin pin) =>
      !_unsafe && !_revoked && (owner?.matches(pin) ?? false);

  bool attach(KovawebSurface surface, GatewayPin pin) {
    if (!permits(pin) || _active != null) return false;
    _active = surface;
    return true;
  }

  void retire(KovawebSurface surface) {
    unawaited(_serial(() => _close(surface)));
  }

  Future<bool> _close(KovawebSurface surface) async {
    if (!identical(_active, surface)) return !_unsafe;
    try {
      await surface.close().timeout(closeTimeout);
      _active = null;
      return true;
    } on Object {
      _unsafe = true;
      return false;
    }
  }

  bool get unsafe => _unsafe || _active != null;

  /// Makes the store [pin]'s: cleared first when it was another comma's or
  /// nobody's known. False when clearing failed - then open nothing.
  Future<bool> claim(GatewayPin pin) {
    final revision = _revision;
    return _serial(() async {
      if (unsafe || revision != _revision) return false;
      _claiming = pin;
      try {
        if (!_revoked && (owner?.matches(pin) ?? false)) return true;
        _owner = null;
        if (!await _setOwner(null) ||
            !await _clear() ||
            !await _setOwner(pin)) {
          return false;
        }
        if (revision != _revision) return false;
        _owner = pin;
        _revoked = false;
        return true;
      } finally {
        _claiming = null;
      }
    });
  }

  /// Clears the store (the owner's registration was removed).
  Future<bool> release() {
    _revision++;
    _revoked = true;
    _owner = null;
    return _serial(() async {
      final surface = _active;
      if (_unsafe || (surface != null && !await _close(surface))) return false;
      return await _setOwner(null) && await _clear();
    });
  }

  /// Watches the registrations: when the owner's is removed, [release].
  void watch() {
    final settings = this.settings;
    if (settings == null) return;
    _registered = _pins(settings.value);
    settings.addListener(_onSettings);
  }

  void dispose() => settings?.removeListener(_onSettings);

  void _onSettings() {
    final now = _pins(settings!.value);
    final before = _registered ?? now;
    _registered = now;
    final removed = before.difference(now);
    if (removed.contains(owner?.hex) ||
        removed.contains(_claiming?.hex) ||
        removed.contains(settings!.value.kovawebCookiePin)) {
      unawaited(release());
    }
  }

  static Set<String> _pins(AppSettings value) => {
    for (final comma in value.registeredCommas) comma.pin.hex,
  };

  Future<bool> _clear() async {
    final cookies = this.cookies;
    if (cookies == null) return false;
    try {
      await cookies.clear();
      return true;
    } on Object {
      return false;
    }
  }

  Future<bool> _setOwner(GatewayPin? pin) async =>
      await settings?.persistCookieOwner(pin?.hex) ?? true;

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// The picked comma's kovaweb target, kept up to date from the registered
/// comma and its session ([kovawebTargetFor]).
class KovawebTargetWatch extends ValueNotifier<KovawebTarget?> {
  KovawebTargetWatch({this.link, this.settings}) : super(null) {
    link?.addListener(_update);
    settings?.addListener(_update);
    _update();
  }

  final CommaLink? link;
  final SettingsController? settings;

  void _update() => value = kovawebTargetFor(
    session: link?.session,
    registered: settings?.value.registeredCommas ?? const [],
  );

  @override
  void dispose() {
    link?.removeListener(_update);
    settings?.removeListener(_update);
    super.dispose();
  }
}

/// The settings > kovapilot tab body.
class KovawebTab extends StatefulWidget {
  const KovawebTab({
    required this.target,
    required this.cookies,
    this.surfaceFactory,
    this.onConnectAttempt,
    this.autoConnectOff = false,
    this.onOpenConnect,
    this.onOpenInfo,
    this.loadTimeout = const Duration(seconds: 15),
    this.scrollController,
    this.scrollKey,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// The picked comma's kovaweb; null: '접속 시도'.
  final ValueListenable<KovawebTarget?> target;
  final KovawebCookieKeeper cookies;

  /// Null: no web view on this device.
  final KovawebSurfaceFactory? surfaceFactory;

  /// '접속 시도' without an address: the connection screen's own Wi-Fi
  /// search, once (자동 연결 '지금 찾기'). Null when there is none.
  final VoidCallback? onConnectAttempt;

  /// 자동 연결 is off (the line says so).
  final bool autoConnectOff;

  /// 장치 연결 and Git·차량 정보 (kept from the tab's old header).
  final VoidCallback? onOpenConnect;
  final VoidCallback? onOpenInfo;

  /// No page within this: '응답 없음'.
  final Duration loadTimeout;

  /// Without a web view on screen the tab is a list (the settings screen's
  /// scroll controller and key, so its tab strip and scroll memory work as
  /// on the other tabs); with one, the header and the view fill the tab.
  final ScrollController? scrollController;
  final Key? scrollKey;
  final EdgeInsets padding;

  @override
  State<KovawebTab> createState() => _KovawebTabState();
}

enum _Phase { idle, preparing, loading, shown, failed }

class _KovawebTabState extends State<KovawebTab> {
  KovawebTarget? _target;
  int _generation = 0;
  KovawebSurface? _surface;
  _Phase _phase = _Phase.idle;
  KovawebProblem? _problem;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    widget.target.addListener(_targetChanged);
    _target = widget.target.value;
    // no setState while the tab is first built
    if (_target case final target?) _continue(_begin(target), target);
  }

  @override
  void didUpdateWidget(covariant KovawebTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.target, widget.target)) {
      oldWidget.target.removeListener(_targetChanged);
      widget.target.addListener(_targetChanged);
      _targetChanged();
    }
  }

  @override
  void dispose() {
    widget.target.removeListener(_targetChanged);
    _invalidate();
    super.dispose();
  }

  /// A new address or pin: the old view goes first, then the new one opens.
  void _targetChanged() {
    final next = widget.target.value;
    if (next == _target) return;
    _target = next;
    if (next == null) {
      _invalidate();
      setState(() {
        _phase = _Phase.idle;
        _problem = null;
      });
    } else {
      _open(next);
    }
  }

  /// Every earlier view stops counting and goes away.
  void _invalidate() {
    _generation++;
    _timeout?.cancel();
    _timeout = null;
    final old = _surface;
    _surface = null;
    if (old != null) widget.cookies.retire(old);
  }

  void _open(KovawebTarget target) {
    late final int generation;
    setState(() => generation = _begin(target));
    _continue(generation, target);
  }

  /// The old view goes; the new one is being prepared (no setState).
  int _begin(KovawebTarget target) {
    _invalidate();
    if (widget.surfaceFactory == null) {
      _phase = _Phase.failed;
      _problem = KovawebProblem.unsupported;
    } else {
      _phase = _Phase.preparing;
      _problem = null;
    }
    return _generation;
  }

  Future<void> _continue(int generation, KovawebTarget target) async {
    final factory = widget.surfaceFactory;
    if (factory == null) return;
    if (factory == _noIsolatedSurface) {
      // Allow initState to finish before reporting this fail-closed result.
      await Future<void>.value();
      if (_current(generation)) {
        _fail(generation, KovawebProblem.isolationUnavailable);
      }
      return;
    }
    // Another comma's cookies go before the first request to this one.
    final cleared = await widget.cookies.claim(target.pin);
    if (!_current(generation)) return;
    if (!cleared) {
      _fail(
        generation,
        widget.cookies.unsafe
            ? KovawebProblem.isolationUnavailable
            : KovawebProblem.cookiesNotCleared,
      );
      return;
    }
    try {
      final surface = factory(_Host(this, generation, target));
      if (!widget.cookies.attach(surface, target.pin)) {
        throw const _IsolationUnavailable();
      }
      _surface = surface;
      _timeout = Timer(
        widget.loadTimeout,
        () => _fail(generation, KovawebProblem.timeout),
      );
      await surface.initialize();
      if (!_current(generation)) return;
      if (!widget.cookies.permits(target.pin)) {
        throw const _IsolationUnavailable();
      }
      _show(_Phase.loading, null);
      await surface.load();
    } on _IsolationUnavailable {
      _fail(generation, KovawebProblem.isolationUnavailable);
    } on Object {
      _fail(generation, KovawebProblem.unreachable);
    }
  }

  void _show(_Phase phase, KovawebProblem? problem) {
    if (!mounted) return;
    setState(() {
      _phase = phase;
      _problem = problem;
    });
  }

  bool _current(int generation) => mounted && generation == _generation;

  void _finished(int generation, String url) {
    final target = _target;
    if (!_current(generation) || target == null || !kovawebKeeps(target, url)) {
      return;
    }
    if (_phase != _Phase.loading) return;
    _timeout?.cancel();
    _timeout = null;
    _show(_Phase.shown, null);
  }

  void _fail(int generation, KovawebProblem problem) {
    if (!_current(generation) || _phase == _Phase.failed) return;
    _invalidate();
    _show(_Phase.failed, problem);
  }

  /// '접속 시도': kovaweb directly when there is an address (the road view
  /// connection is not waited for), else one connection attempt; the page
  /// opens when an address comes.
  void _tryAgain() {
    final target = _target;
    if (target != null) {
      _open(target);
      return;
    }
    widget.onConnectAttempt?.call();
    _show(_Phase.idle, null);
  }

  Future<bool> _confirm(int generation, String message) async {
    if (!_current(generation)) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            key: const ValueKey('kovaweb-confirm-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('kovaweb-confirm-ok'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    return ok == true && _current(generation);
  }

  KovawebProblem get _idleProblem => widget.autoConnectOff
      ? KovawebProblem.autoConnectOff
      : KovawebProblem.noComma;

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final surface = _surface;
    final busy = _phase == _Phase.preparing || _phase == _Phase.loading;
    final header = _Header(
      target: target,
      shown: _phase == _Phase.shown,
      onReload: busy ? null : _tryAgain,
      onOpenConnect: widget.onOpenConnect,
      onOpenInfo: widget.onOpenInfo,
    );
    if ((_phase == _Phase.loading || _phase == _Phase.shown) &&
        surface != null) {
      // the page fills the tab; the header never takes more than about half
      // of a short screen
      return Padding(
        padding: widget.padding.copyWith(
          bottom: MediaQuery.paddingOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * .45),
                child: SingleChildScrollView(child: header),
              ),
              Expanded(
                child: Stack(
                  key: const ValueKey('kovaweb-view'),
                  children: [
                    Positioned.fill(child: surface.build(context)),
                    if (_phase == _Phase.loading)
                      const Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: LinearProgressIndicator(
                          key: ValueKey('kovaweb-loading'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final scroll = widget.scrollController;
    final list = ListView(
      key: widget.scrollKey,
      controller: scroll,
      padding: widget.padding,
      children: [
        header,
        if (busy)
          const Padding(
            key: ValueKey('kovaweb-preparing'),
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          _Problem(problem: _problem ?? _idleProblem, onTry: _tryAgain),
      ],
    );
    return scroll == null
        ? list
        : Scrollbar(controller: scroll, thumbVisibility: true, child: list);
  }
}

class _Host implements KovawebSurfaceHost {
  _Host(this._state, this._generation, this.target);

  final _KovawebTabState _state;
  final int _generation;

  @override
  final KovawebTarget target;

  @override
  bool get isCurrent =>
      _state._current(_generation) && _state.widget.cookies.permits(target.pin);

  @override
  bool keeps(String url) => isCurrent && kovawebKeeps(target, url);

  @override
  bool passTls({
    required String? scheme,
    required String? host,
    required int? port,
    required List<int>? certificateDer,
  }) {
    // decided right here, with the generation checked now
    final verdict = judgeKovawebTls(
      target: target,
      current: isCurrent,
      scheme: scheme,
      host: host,
      port: port,
      certificateDer: certificateDer,
    );
    if (verdict == KovawebTlsVerdict.proceed) return true;
    if (verdict != KovawebTlsVerdict.stale) {
      _state._fail(_generation, kovawebProblemOf(verdict));
    }
    return false;
  }

  @override
  void finished(String url) => _state._finished(_generation, url);

  @override
  void failed(KovawebProblem problem) => _state._fail(_generation, problem);

  @override
  Future<bool> confirm(String message) => _state._confirm(_generation, message);
}

class _Header extends StatelessWidget {
  const _Header({
    required this.target,
    required this.shown,
    required this.onReload,
    required this.onOpenConnect,
    required this.onOpenInfo,
  });

  final KovawebTarget? target;
  final bool shown;
  final VoidCallback? onReload;
  final VoidCallback? onOpenConnect;
  final VoidCallback? onOpenInfo;

  @override
  Widget build(BuildContext context) {
    final target = this.target;
    const muted = Color(0xFF62717F);
    IconButton button(
      String key,
      String tip,
      IconData icon,
      VoidCallback? on,
    ) => IconButton(
      key: ValueKey(key),
      tooltip: tip,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      onPressed: on,
      icon: Icon(icon),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            key: const ValueKey('kova-settings-header'),
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                KovawebText.title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  button(
                    'kova-refresh',
                    'kovaweb 다시 열기',
                    Icons.refresh,
                    onReload,
                  ),
                  button(
                    'kova-open-connect',
                    '장치 연결',
                    Icons.link,
                    onOpenConnect,
                  ),
                  button(
                    'kova-open-info',
                    'Git·차량 정보',
                    Icons.info_outline,
                    onOpenInfo,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            target == null
                ? KovawebText.about
                : '${KovawebText.about} · ${target.host}:${target.origin.port}',
            key: const ValueKey('kovaweb-about'),
            style: const TextStyle(color: muted, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.problem, required this.onTry});

  final KovawebProblem problem;
  final VoidCallback onTry;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Card(
      key: const ValueKey('kovaweb-problem'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              KovawebText.problem(problem),
              key: ValueKey('kovaweb-problem-${problem.name}'),
              style: const TextStyle(height: 1.4),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('kovaweb-try'),
              onPressed: onTry,
              icon: const Icon(Icons.wifi_find),
              label: const Text(KovawebText.tryConnect),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The platform web view (webview_flutter 4.14: Android WebView, iOS
/// WKWebView) for one target.
// Kept for an adapter with an acknowledged isolation boundary; the default
// factory above will not instantiate it on either current native backend.
class WebViewKovawebSurface implements KovawebSurface {
  WebViewKovawebSurface(this._host);

  @override
  Future<void> initialize() async {
    final controller = _controller;
    // NavigationDelegate's convenience constructor does not wait for the
    // individual platform registrations (including Android's synchronous
    // navigation override flag). Await each platform operation explicitly.
    final delegate = NavigationDelegate();
    final policy = delegate.platform;
    await policy.setOnNavigationRequest(
      (request) => _host.keeps(request.url)
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
    );
    await policy.setOnSSlAuthError((error) {
      final pass = _tlsMatches(error, error.certificate?.data);
      unawaited(pass ? error.proceed() : error.cancel());
    });
    await policy.setOnPageFinished(_host.finished);
    await policy.setOnWebResourceError((error) {
      if (error.isForMainFrame != false) {
        _host.failed(KovawebProblem.unreachable);
      }
    });
    await policy.setOnHttpError((error) {
      final uri = error.request?.uri;
      if (uri != null &&
          kovawebKeeps(_host.target, uri.toString()) &&
          (uri.path.isEmpty || uri.path == '/')) {
        _host.failed(KovawebProblem.refused);
      }
    });
    await controller.setNavigationDelegate(delegate);
    await controller.setOnJavaScriptConfirmDialog(
      (request) => _host.confirm(request.message),
    );
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
      await platform.setGeolocationEnabled(false);
    }
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  }

  final KovawebSurfaceHost _host;
  late final WebViewController _controller = WebViewController();

  /// The TLS error of this very connection: its certificate and its
  /// address (Android: the URL; iOS: the protection space's host and port).
  bool _tlsMatches(Object platform, List<int>? certificateDer) {
    String? scheme;
    String? host;
    int? port;
    if (platform is AndroidSslAuthError) {
      final uri = Uri.tryParse(platform.url);
      scheme = uri?.scheme;
      host = uri?.host;
      port = uri == null || !uri.hasPort ? null : uri.port;
    } else if (platform is WebKitSslAuthError) {
      scheme = 'https';
      host = platform.host;
      port = platform.port;
    }
    return _host.passTls(
      scheme: scheme,
      host: host,
      port: port,
      certificateDer: certificateDer,
    );
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);

  @override
  Future<void> load() => _controller.loadRequest(_host.target.origin);

  @override
  Future<void> close() async => throw const _IsolationUnavailable();
}
