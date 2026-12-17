import "package:kovalink/src/features/settings/app_version_footer.dart";
import 'package:kovalink/src/models/vehicle_support_snapshot.dart';
import 'dart:io';
import 'package:kovalink/src/app/kova_theme.dart';
import 'dart:math' as math;
import 'package:kovalink/src/features/settings/install_guide_panel.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kovalink/src/app/kova_routes.dart';
import 'package:kovalink/src/features/settings/kova_info_screen.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/features/road_view/render_quality.dart';
import 'package:kovalink/src/features/road_view/scene3d/road_world_painter.dart';
import 'package:kovalink/src/features/road_view/scene3d/scene_camera.dart';
import 'package:kovalink/src/features/road_view/scene3d/scene_director.dart';
import 'package:kovalink/src/features/road_view/scene3d/scene_palette.dart';
import 'package:kovalink/src/features/settings/renderer_diagnostics_card.dart';
import 'package:kovalink/src/features/settings/vehicle_model_import.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';
import 'package:kovalink/src/models/display_units.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/network/gateway_session.dart';
import 'package:kovalink/src/models/ego_vehicle_profile.dart';
import 'package:kovalink/src/models/road_scene.dart';
import 'package:kovalink/src/services/auto_connect_controller.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/services/demo_drive_scenario.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/services/vehicle_model_repository.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'package:kovalink/src/vehicle_pack/vehicle_model_library.dart';
import 'package:kovalink/src/widgets/readable_width.dart';

// Preserve the existing import API while keeping persistence UI-independent.
export 'package:kovalink/src/settings/app_settings.dart' show SettingsTab;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.controller,
    this.vehicleModel,
    this.vehicleSupport,
    this.settings,
    this.library,
    this.modelPicker = pickModelFileWithSystemPicker,
    this.kovaParams,
    this.initialTab,
    this.onTabSelected,
    this.onOpenConnect,
    this.link,
    this.autoConnect,
    this.kovawebCookies,
    this.kovawebSurfaceFactory,
    this.now,
    super.key,
  });

  final GatewayController controller;
  final ValueListenable<VehicleSupportSnapshot?>? vehicleSupport;
  final ValueListenable<VehicleModelLoadResult>? vehicleModel;

  /// App settings. Null shows only the read-only vehicle sections (used by
  /// older callers and tests).
  final SettingsController? settings;
  final VehicleModelLibrary? library;
  final ModelFilePicker modelPicker;

  /// kovapilot settings connection. Null = the screen owns one (no network
  /// until the user taps 연결).
  final KovaParamsController? kovaParams;

  /// Explicit routes win; otherwise restore the last locally saved tab.
  final SettingsTab? initialTab;

  /// Another tab was picked. The app replaces this page with that tab's
  /// route, so back from any tab goes to the drive screen. Null switches
  /// the tab in place (the screen used on its own, e.g. in tests).
  final ValueChanged<SettingsTab>? onTabSelected;

  /// Opens 장치 연결 from the vehicle settings header.
  final VoidCallback? onOpenConnect;

  /// kovalink_webtab_1217: the kovapilot tab is the picked comma's kovaweb
  /// (registered comma and its session). Null: registrations only.
  final CommaLink? link;

  /// '접속 시도' without an address runs its search once (지금 찾기).
  final AutoConnectController? autoConnect;

  /// Whose kovaweb cookies the web view keeps; null = one of this screen's.
  final KovawebCookieKeeper? kovawebCookies;

  /// The web view (tests pass a fake); null = the platform's, if any.
  final KovawebSurfaceFactory? kovawebSurfaceFactory;

  /// Clock for "n초 전" labels (captures).
  final DateTime Function()? now;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

// Route replacement disposes the page. Retain presentation state only for
// this controller lifetime; no persistent settings or device state is stored.
class _SettingsViewMemory {
  final positions = <SettingsTab, double>{};
  final bucket = PageStorageBucket();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static final _memories = Expando<_SettingsViewMemory>();
  late final _memory = _memories[widget.controller] ??= _SettingsViewMemory();
  late SettingsTab _tab = visibleSettingsTab(
    widget.initialTab ??
        widget.settings?.value.lastSettingsTab ??
        SettingsTab.app,
  );
  final _tabAnchors = {
    for (final tab in [
      SettingsTab.app,
      SettingsTab.kovapilot,
      SettingsTab.install,
    ])
      tab: GlobalKey(),
  };
  (SettingsTab, double, double)? _tabLayout;
  KovaParamsController? _ownedKova;
  late ScrollController _scroll = _newScroll(_tab);
  Map<SettingsTab, double> get _positions => _memory.positions;
  PageStorageBucket get _pageStorage => _memory.bucket;

  ScrollController _newScroll(SettingsTab tab) {
    final result = ScrollController(initialScrollOffset: _positions[tab] ?? 0);
    result.addListener(() {
      if (result.hasClients) _positions[tab] = result.offset;
    });
    return result;
  }

  // kovalink_review_fixes (L1): a screen on its own reads only, like the app's.
  KovaParamsController get _kova =>
      widget.kovaParams ??
      (_ownedKova ??= KovaParamsController(readOnly: true));

  // kovalink_webtab_1217: the kovapilot tab's kovaweb.
  late final _kovawebTarget = KovawebTargetWatch(
    link: widget.link,
    settings: widget.settings,
  );
  KovawebCookieKeeper? _ownedCookies;
  KovawebCookieKeeper get _kovawebCookies =>
      widget.kovawebCookies ??
      (_ownedCookies ??= (KovawebCookieKeeper(
        settings: widget.settings,
        stores: defaultKovawebStores(),
      )..watch()));
  late final KovawebSurfaceFactory? _kovawebSurface =
      widget.kovawebSurfaceFactory ?? defaultKovawebSurfaceFactory();

  @override
  void initState() {
    super.initState();
    // Named routes also become the last tab. Defer notifications until the
    // route has mounted, rather than updating app listeners during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rememberTab(_tab);
    });
  }

  void _rememberTab(SettingsTab tab) {
    widget.settings?.update((s) => s.copyWith(lastSettingsTab: tab));
  }

  @override
  void dispose() {
    _scroll.dispose();
    _ownedKova?.dispose();
    _kovawebTarget.dispose();
    _ownedCookies?.dispose();
    super.dispose();
  }

  void _select(SettingsTab tab) {
    if (tab == _tab) return;
    _rememberTab(tab);
    final open = widget.onTabSelected;
    if (open != null) {
      open(tab);
    } else {
      _positions[_tab] = _scroll.hasClients ? _scroll.offset : 0;
      final previous = _scroll;
      setState(() {
        _tab = tab;
        _scroll = _newScroll(tab);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  /// The found comma's settings address; null before one is found.
  String? get _settingsAddress => widget.settings?.value.settingsEndpoint;

  void _openInfo(BuildContext context) => KovaRoutes.open(
    context,
    KovaInfoScreen.route(
      gateway: widget.controller,
      kova: _kova,
      address: _settingsAddress,
      vehicleSupport: widget.vehicleSupport,
    ),
  );

  /// kovalink_webtab_1217 (janpoo 12/17 10:03): the kovapilot tab is the
  /// comma's settings web (kovaweb) inside the app, or why not and '접속
  /// 시도'. The settings list that only looked changeable is gone from
  /// here; 장치 연결 and Git·차량 정보 stay in the small row above it.
  Widget _kovawebBody(BuildContext context, EdgeInsets padding) {
    final auto = widget.autoConnect;
    Widget tab(BuildContext context) => KovawebTab(
      target: _kovawebTarget,
      cookies: _kovawebCookies,
      surfaceFactory: _kovawebSurface,
      onConnectAttempt: auto?.retryNow,
      autoConnectOff: auto != null && !auto.enabled,
      onOpenConnect: widget.onOpenConnect,
      onOpenInfo: () => _openInfo(context),
      scrollController: _scroll,
      scrollKey: PageStorageKey(
        'settings-scroll-${SettingsTab.kovapilot.name}',
      ),
      padding: padding,
    );
    return auto == null
        ? tab(context)
        : AnimatedBuilder(
            animation: auto,
            builder: (context, _) => tab(context),
          );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final vehicleModel = widget.vehicleModel;
    final settings = widget.settings;
    final modelPicker = widget.modelPicker;
    return AnimatedBuilder(
      animation: Listenable.merge([
        controller.status,
        ?vehicleModel,
        ?settings,
        _kova,
      ]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) => PageStorage(
          bucket: _pageStorage,
          child: Column(
            children: [
              _buildTabs(context, constraints.maxWidth),
              if (_tab == SettingsTab.kovapilot)
                Expanded(
                  child: _kovawebBody(
                    context,
                    EdgeInsets.fromLTRB(
                      math.max(
                        16,
                        (constraints.maxWidth - readablePageWidth) / 2,
                      ),
                      8,
                      math.max(
                        16,
                        (constraints.maxWidth - readablePageWidth) / 2,
                      ),
                      32 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                )
              else
                Expanded(
                  child: Scrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    child: ListView(
                      key: PageStorageKey('settings-scroll-${_tab.name}'),
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        math.max(
                          16,
                          (constraints.maxWidth - readablePageWidth) / 2,
                        ),
                        8,
                        math.max(
                          16,
                          (constraints.maxWidth - readablePageWidth) / 2,
                        ),
                        32 + MediaQuery.paddingOf(context).bottom,
                      ),
                      children: [
                        if (_tab == SettingsTab.install)
                          const InstallGuidePanel()
                        else if (settings != null) ...[
                          // kovalink_unified_ui_1217 (janpoo 12/17 16:03):
                          // 연결 → 콤마 설정 웹 → 화면과 로드뷰 → 추가 설정.
                          // The same settings, keys and callbacks as before;
                          // only their order and look changed.
                          const _PageHeading(
                            title: '앱 설정',
                            subtitle:
                                '이 휴대폰의 화면과 연결을 관리해요. 차량 제어 설정은 바뀌지 않습니다.',
                          ),
                          _ConnectionCard(
                            controller: controller,
                            settings: settings,
                            link: widget.link,
                            onOpenConnect: widget.onOpenConnect,
                          ),
                          _OpenKovawebButton(
                            onPressed: () => _select(SettingsTab.kovapilot),
                          ),
                          _DisplaySection(settings: settings),
                          _LayerSection(settings: settings),
                          const _GroupHeading(
                            title: '추가 설정',
                            subtitle: '쇼룸 화질 · 데모 · 화면에 표시할 차량 · 진단',
                          ),
                          _ShowroomSection(settings: settings),
                          _DemoSection(
                            settings: settings,
                            controller: controller,
                          ),
                          if (widget.library != null)
                            _VehicleModelSection(
                              settings: settings,
                              library: widget.library!,
                              current:
                                  vehicleModel?.value ??
                                  VehicleModelLoadResult.bundledDefault,
                              picker: modelPicker,
                            ),
                          const DiagnosticsEntry(),
                          if (settings.storageError case final error?)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                error,
                                style: const TextStyle(
                                  color: KovaTheme.warning,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                        ] else
                          VehicleModelCard(
                            result:
                                vehicleModel?.value ??
                                VehicleModelLoadResult.bundledDefault,
                          ),
                        if (_tab == SettingsTab.app) const AppVersionFooter(),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context, double availableWidth) {
    final colors = Theme.of(context).colorScheme;
    final inset = math.max(12.0, (availableWidth - readablePageWidth) / 2);
    final width = math.max(0.0, availableWidth - inset * 2);
    final style = Theme.of(
      context,
    ).textTheme.labelLarge!.copyWith(fontSize: 14, fontWeight: FontWeight.w700);
    const items = [
      (SettingsTab.app, '앱'),
      (SettingsTab.kovapilot, 'kovapilot'),
      (SettingsTab.install, '설치 안내'),
    ];
    var minimumWidth = 88.0;
    for (final (_, label) in items) {
      final measure = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      minimumWidth = math.max(minimumWidth, measure.width + 16);
      measure.dispose();
    }
    final itemWidth = math.max(minimumWidth, (width - 8) / 3);
    final layout = (_tab, width, itemWidth);
    if (_tabLayout != layout) {
      _tabLayout = layout;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _tabLayout != layout) return;
        final anchor = _tabAnchors[layout.$1]?.currentContext;
        if (anchor != null) Scrollable.ensureVisible(anchor, alignment: .5);
      });
    }
    return Material(
      color: colors.surface,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset, vertical: 4),
        child: SingleChildScrollView(
          key: const ValueKey('settings-tabs'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (tab, label) in items) ...[
                if (tab != SettingsTab.app) const SizedBox(width: 4),
                SizedBox(
                  key: _tabAnchors[tab],
                  width: itemWidth,
                  // kovalink_unified_ui_1217 review: one node per tab, so a
                  // screen reader says the open tab is selected (the
                  // button's own node did not carry it before).
                  child: MergeSemantics(
                    child: Semantics(
                      selected: _tab == tab,
                      child: TextButton(
                        key: ValueKey('settings-tab-${tab.name}'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          backgroundColor: _tab == tab
                              ? KovaTheme.accentTint
                              : Colors.transparent,
                          foregroundColor: _tab == tab
                              ? KovaTheme.accentText
                              : colors.onSurfaceVariant,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              KovaTheme.panelRadius,
                            ),
                          ),
                          textStyle: style.copyWith(
                            fontWeight: _tab == tab
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        onPressed: () => _select(tab),
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// kovalink_unified_ui_1217: the page title and line under it, as kovaweb's
/// .kw-page-heading (token headline).
class _PageHeading extends StatelessWidget {
  const _PageHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              key: const ValueKey('settings-app-heading'),
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -.8,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: text.bodyMedium?.copyWith(
              color: KovaTheme.muted,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

/// A group of sections: 화면과 로드뷰, 추가 설정 (token title).
class _GroupHeading extends StatelessWidget {
  const _GroupHeading({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 30, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitle,
                style: text.bodySmall?.copyWith(
                  color: KovaTheme.muted,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8, top: 22),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: const TextStyle(
          color: KovaTheme.muted,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: .2,
        ),
      ),
    ),
  );
}

/// The sentence under a section title. [strong] keeps safety wording in ink.
class _SectionNote extends StatelessWidget {
  const _SectionNote(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text,
      style: TextStyle(
        color: strong ? KovaTheme.ink : KovaTheme.muted,
        fontSize: 13,
        height: 1.45,
      ),
    ),
  );
}

/// kovalink_unified_ui_1217 review (checker 17:13): the 내 콤마 card's line.
/// [saved] is what this phone stores, preferred first. CommaLink.registered
/// is null both with nothing saved and while a live session is with another
/// comma, so the card tells those apart from the saved list and the pin of
/// the comma live now ([live], [livePin]; see [liveSession]). Without a
/// CommaLink, or while nothing is live, the saved list alone is shown.
@visibleForTesting
String connectionCommaLine(
  List<RegisteredComma> saved, {
  bool live = false,
  GatewayPin? livePin,
}) {
  if (saved.isEmpty) {
    return live ? '등록한 콤마가 아직 없어요. 지금 연결은 등록 안 된 콤마예요.' : '등록한 콤마가 아직 없어요.';
  }
  final more = saved.length > 1 ? ' 외 ${saved.length - 1}대' : '';
  final head = '등록한 콤마 · ${saved.first.endpoints.displayName}$more';
  if (!live || saved.first.pin == livePin) return head;
  return saved.any((comma) => comma.pin == livePin)
      ? '$head · 지금 연결은 등록한 다른 콤마'
      : '$head · 지금 연결은 등록 안 된 콤마';
}

/// kovalink_unified_ui_1217 review 2 (checker 18:10): the session of the
/// comma the telemetry is live to now, else null. A CommaLink keeps its
/// session after the connection ends (GatewayController.disconnect and a
/// dropped socket change only the telemetry, a failed open keeps the last
/// one), so the session alone does not say what is connected: it counts
/// only while the badge reads 연결됨 and the live address is the session's
/// comma (GatewaySession.covers, the check the telemetry opens through).
@visibleForTesting
GatewaySession? liveSession(
  GatewayController controller,
  GatewaySession? session,
) {
  final endpoint = controller.connectedEndpoint;
  if (session == null ||
      session.isClosed ||
      controller.mode != GatewayMode.live ||
      endpoint == null) {
    return null;
  }
  final uri = Uri.tryParse(endpoint);
  return uri != null && session.covers(uri) ? session : null;
}

/// kovalink_unified_ui_1217: 연결 상태 first. It reads what the app
/// already holds (the telemetry connection and the registered comma) and
/// sends nothing. 장치 연결 관리 is the existing 장치 연결 page and
/// 콤마 자동으로 찾기 the same setting as before.
class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.controller,
    required this.settings,
    this.link,
    this.onOpenConnect,
  });

  final GatewayController controller;
  final SettingsController settings;
  final CommaLink? link;
  final VoidCallback? onOpenConnect;

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    return ListenableBuilder(
      listenable: Listenable.merge([controller.status, settings, ?link]),
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final live = liveSession(controller, link?.session);
        final line = connectionCommaLine(
          settings.value.registeredCommas,
          live: live != null,
          livePin: live?.credentials?.pin ?? live?.localNetworkPin,
        );
        final open = onOpenConnect;
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Card(
            key: const ValueKey('settings-connection-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _StateBadge(mode: controller.mode),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '내 콤마',
                                style: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                line,
                                key: const ValueKey(
                                  'settings-connection-comma',
                                ),
                                style: text.bodySmall?.copyWith(
                                  color: KovaTheme.muted,
                                ),
                              ),
                            ],
                          ),
                          if (open != null)
                            TextButton(
                              key: const ValueKey('settings-open-connect'),
                              onPressed: open,
                              // Flexible: large text wraps instead of
                              // overflowing a narrow card.
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      '장치 연결 관리',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right_rounded, size: 20),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(indent: 20, endIndent: 20),
                SwitchListTile(
                  key: const ValueKey('setting-auto-connect'),
                  title: const Text('콤마 자동으로 찾기'),
                  subtitle: const Text('같은 와이파이나 핫스팟에 있는 콤마를 찾아서 연결해요.'),
                  value: settings.value.autoConnect,
                  onChanged: (on) =>
                      settings.update((s) => s.copyWith(autoConnect: on)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The telemetry connection in words (as the road view's StatusPill).
class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.mode});

  final GatewayMode mode;

  @override
  Widget build(BuildContext context) {
    final waiting = KovaTheme.pending.withValues(alpha: .1);
    final (label, foreground, background) = switch (mode) {
      GatewayMode.live => ('연결됨', KovaTheme.accentText, KovaTheme.accentTint),
      GatewayMode.connecting => ('연결 중', KovaTheme.pending, waiting),
      GatewayMode.demo => ('데모 주행 중', KovaTheme.pending, waiting),
      GatewayMode.disconnected => (
        '연결 안 됨',
        KovaTheme.muted,
        KovaTheme.surfaceLow,
      ),
      GatewayMode.error => ('연결 오류', KovaTheme.danger, KovaTheme.dangerTint),
    };
    return Container(
      key: const ValueKey('settings-connection-state'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 콤마 설정 웹 열기: the kovapilot tab (the comma's kovaweb), the same as
/// tapping that tab.
class _OpenKovawebButton extends StatelessWidget {
  const _OpenKovawebButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: FilledButton(
        key: const ValueKey('settings-open-kovaweb'),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(64),
          padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
          alignment: Alignment.centerLeft,
        ),
        onPressed: onPressed,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '콤마 설정 웹 열기',
                    style: text.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '설정 · 버전과 Git · 연결 · 모델 · 기기 관리',
                    style: text.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: .88),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.description,
    super.key,
  });

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  /// A short line under [label]; the chosen value is on the right.
  final String? description;

  Future<void> _choose(BuildContext context) async {
    final selected = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                for (final (option, text) in options)
                  ListTile(
                    title: Text(text),
                    selected: option == value,
                    trailing: option == value
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.of(context).pop(option),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected != null && selected != value) onChanged(selected);
  }

  @override
  Widget build(BuildContext context) {
    final current = options.firstWhere((option) => option.$1 == value).$2;
    final description = this.description;
    // Token body size: ListTile would draw a trailing value at labelSmall.
    const valueStyle = TextStyle(
      color: KovaTheme.accentText,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // kovalink_unified_ui_1217 review: the value sits on the right only
        // when the label and the value fit on one line at the user's text
        // size (measured); otherwise it goes under the label, as before
        // 12/17, so the label keeps the row's width (320 px, large text).
        if (!_fitsOneLine(
          context,
          constraints.maxWidth,
          label,
          current,
          valueStyle,
        )) {
          return ListTile(
            title: Text(label),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(current, style: valueStyle),
                if (description != null) Text(description),
              ],
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: KovaTheme.accentText,
            ),
            onTap: () => _choose(context),
          );
        }
        return ListTile(
          title: Text(label),
          subtitle: description == null ? null : Text(description),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                current,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: valueStyle,
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: KovaTheme.accentText,
              ),
            ],
          ),
          onTap: () => _choose(context),
        );
      },
    );
  }
}

/// [label] and [value] on one ListTile line of [width] at the current text
/// size: tile padding 20 + 20, title gap 16, chevron 24.
bool _fitsOneLine(
  BuildContext context,
  double width,
  String label,
  String value,
  TextStyle valueStyle,
) {
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double measure(String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final result = painter.width;
    painter.dispose();
    return result;
  }

  final labelStyle = Theme.of(context).textTheme.bodyLarge;
  return measure(label, labelStyle) + measure(value, valueStyle) + 80 <= width;
}

class _DisplaySection extends StatelessWidget {
  const _DisplaySection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final value = settings.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupHeading(
          title: '화면과 로드뷰',
          subtitle: '로드뷰는 새 후방 시점을 사용합니다. 밝기는 기기 밝기가 아닌 앱의 주행 화면만 조절합니다.',
        ),
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              const ListTile(
                title: Text('로드뷰 시점'),
                subtitle: Text('새 로드뷰 · 후방 시점'),
              ),
              _Choice<SceneTheme>(
                key: const ValueKey('setting-scene-theme'),
                label: '로드뷰 밝기 테마',
                description: '휴대폰 로드뷰에만 적용돼요.',
                value: value.sceneTheme == SceneTheme.night
                    ? SceneTheme.night
                    : SceneTheme.clear,
                options: const [
                  (SceneTheme.clear, '밝게'),
                  (SceneTheme.night, '어둡게'),
                ],
                onChanged: (v) =>
                    settings.update((s) => s.copyWith(sceneTheme: v)),
              ),
              _Choice<SpeedUnit>(
                key: const ValueKey('setting-unit'),
                label: '속도 단위',
                value: value.speedUnit,
                options: const [
                  (SpeedUnit.kph, 'km/h'),
                  (SpeedUnit.mph, 'mph'),
                ],
                onChanged: (v) =>
                    settings.update((s) => s.copyWith(speedUnit: v)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.brightness_6_outlined,
                          size: 20,
                          color: KovaTheme.muted,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            '로드뷰 밝기',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${(value.brightness * 100).round()}%',
                          style: const TextStyle(
                            color: KovaTheme.accentText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      key: const ValueKey('setting-brightness'),
                      value: value.brightness,
                      min: AppSettings.minBrightness,
                      divisions: 6,
                      label: '${(value.brightness * 100).round()}%',
                      onChanged: (v) =>
                          settings.update((s) => s.copyWith(brightness: v)),
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                key: const ValueKey('setting-keep-settings-screen-on'),
                title: const Text('설정 화면 자동 꺼짐 방지'),
                subtitle: const Text('켜 두면 설정 화면을 보는 동안 휴대폰 화면이 꺼지지 않아요.'),
                value: value.keepSettingsScreenOn,
                onChanged: (on) => settings.update(
                  (s) => s.copyWith(keepSettingsScreenOn: on),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShowroomSection extends StatelessWidget {
  const _ShowroomSection({required this.settings});
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final value = settings.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('정차 쇼룸'),
        const _SectionNote('쇼룸 화질만 바뀝니다. 주행 로드뷰는 경량 렌더러를 사용합니다.'),
        Card(
          child: Column(
            children: [
              _Choice<RenderQuality>(
                key: const ValueKey('setting-render-quality'),
                label: '쇼룸 화질',
                value: value.renderQuality,
                options: const [
                  (RenderQuality.auto, '자동'),
                  (RenderQuality.high, '고품질'),
                  (RenderQuality.saver, '절약'),
                ],
                onChanged: (v) =>
                    settings.update((s) => s.copyWith(renderQuality: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LayerSection extends StatelessWidget {
  const _LayerSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final value = settings.value;
    Widget toggle(
      String key,
      String title,
      bool current,
      AppSettings Function(AppSettings, bool) apply,
    ) => SwitchListTile(
      key: ValueKey('setting-$key'),
      title: Text(title),
      value: current,
      onChanged: (on) => settings.update((s) => apply(s, on)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('로드뷰 표시 항목'),
        const _SectionNote(
          '차선·주변 객체·모델 예측 경로는 주행 로드뷰에만 적용됩니다. 차선 변경 조건은 좌우 차선의 색으로 표시하며 안전을 보장하지 않습니다. 경로는 모델의 예측이며 제어 명령이나 안전 통로를 뜻하지 않습니다. 카메라 합성 화면과 쇼룸에는 적용되지 않습니다.',
          strong: true,
        ),
        Card(
          child: Column(
            children: [
              toggle(
                'lanes',
                '차선',
                value.showLanes,
                (s, on) => s.copyWith(showLanes: on),
              ),
              toggle(
                'objects',
                '주변 객체·거리 표시',
                value.showObjects,
                (s, on) => s.copyWith(showObjects: on),
              ),
              toggle(
                'path',
                '모델 예측 경로',
                value.showPath,
                (s, on) => s.copyWith(showPath: on),
              ),
              toggle(
                'navigation',
                '로드뷰 네비 카드 표시',
                value.showNavigation,
                (s, on) => s.copyWith(showNavigation: on),
              ),
              toggle(
                'hud',
                '속도·설정속도·제한속도',
                value.showHud,
                (s, on) => s.copyWith(showHud: on),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DemoSection extends StatelessWidget {
  const _DemoSection({required this.settings, required this.controller});

  final SettingsController settings;
  final GatewayController controller;

  @override
  Widget build(BuildContext context) {
    final value = settings.value;
    final live =
        controller.mode == GatewayMode.live ||
        controller.mode == GatewayMode.connecting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('데모'),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                key: const ValueKey('setting-demo'),
                title: const Text('데모 모드'),
                subtitle: live
                    ? const Text('차에 연결된 동안에는 데모가 나오지 않아요.')
                    : const Text('차 없이 예시 주행을 보여 줘요.'),
                value: value.demoMode,
                onChanged: (on) =>
                    settings.update((s) => s.copyWith(demoMode: on)),
              ),
              _Choice<DemoRoute>(
                key: const ValueKey('setting-demo-route'),
                label: '데모 경로',
                value: value.demoRoute,
                options: const [
                  (DemoRoute.city, '도심'),
                  (DemoRoute.highway, '고속도로'),
                ],
                onChanged: (v) =>
                    settings.update((s) => s.copyWith(demoRoute: v)),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }
}

class _VehicleModelSection extends StatefulWidget {
  const _VehicleModelSection({
    required this.settings,
    required this.library,
    required this.current,
    required this.picker,
  });

  final SettingsController settings;
  final VehicleModelLibrary library;
  final VehicleModelLoadResult current;
  final ModelFilePicker picker;

  @override
  State<_VehicleModelSection> createState() => _VehicleModelSectionState();
}

class _VehicleModelSectionState extends State<_VehicleModelSection> {
  List<VehicleModelEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    widget.library.revision.addListener(_refresh);
    widget.library.list().then((entries) {
      if (mounted) setState(() => _entries = entries);
    });
  }

  @override
  void dispose() {
    widget.library.revision.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _entries = widget.library.cachedEntries);
  }

  Future<void> _import() async {
    await VehicleModelImportFlow.run(
      context,
      library: widget.library,
      settings: widget.settings,
      picker: widget.picker,
    );
  }

  Future<void> _delete(VehicleModelEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('이 모델을 지울까요?'),
        content: Text(entry.manifest.displayName),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('model-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.library.delete(entry.id);
    if (widget.settings.value.vehicleModelId == entry.id) {
      await widget.settings.update((s) => s.copyWith(clearVehicleModel: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        widget.settings.value.vehicleModelId ??
        VehicleModelLibrary.defaultModelId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('화면에 표시할 차량'),
        VehicleModelCard(result: widget.current),
        Card(
          child: Builder(
            builder: (context) {
              final list = _entries;
              return Column(
                children: [
                  for (final entry in list)
                    ListTile(
                      key: ValueKey('model-${entry.id}'),
                      leading: SizedBox(
                        width: 72,
                        height: 48,
                        child: VehicleModelPreview(entry: entry),
                      ),
                      title: Text(entry.manifest.displayName),
                      subtitle: Text(
                        '${entry.builtIn ? '기본 모델' : '가져온 모델'} · ${entry.manifest.license ?? '라이선스 없음'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: entry.id == selected,
                      onTap: () => widget.settings.update(
                        (s) => s.copyWith(vehicleModelId: entry.id),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (entry.id == selected)
                            const Icon(
                              Icons.check_circle,
                              color: KovaTheme.accent,
                            ),
                          if (!entry.builtIn)
                            IconButton(
                              key: ValueKey('model-delete-${entry.id}'),
                              tooltip: '삭제',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(entry),
                            ),
                        ],
                      ),
                    ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('model-import'),
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('모델 파일 가져오기'),
                    subtitle: const Text('.kovamodel 파일'),
                    onTap: _import,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Small preview: the pack's preview.png if present, otherwise the built-in
/// renderer drawing the pack's size and paint.
class VehicleModelPreview extends StatelessWidget {
  const VehicleModelPreview({required this.entry, super.key});

  final VehicleModelEntry entry;

  @override
  Widget build(BuildContext context) {
    final preview = entry.previewPath;
    if (preview != null && !kIsWeb) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(File(preview), fit: BoxFit.cover),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final profile = EgoVehicleProfile.fromManifest(entry.manifest);
          final base = SceneDirector().update(
            RoadScene.idle,
            constraints.biggest,
            vehicle: profile,
          );
          return CustomPaint(
            painter: RoadWorldPainter(
              scene: RoadScene.idle,
              vehicle: profile,
              theme: SceneTheme.overcast,
              layers: const SceneLayers(scenery: false),
              viewpoint: SceneViewpoint.chase,
              director: SceneDirector.showroomFrame(
                base,
                constraints.biggest,
                profile,
                1,
              ),
            ),
          );
        },
      ),
    );
  }
}

class VehicleModelCard extends StatelessWidget {
  const VehicleModelCard({required this.result, super.key});

  final VehicleModelLoadResult result;

  @override
  Widget build(BuildContext context) {
    final manifest = result.manifest;
    final dimensions = result.profile.dimensions;
    String meters(double value) => value.toStringAsFixed(2);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: Color(manifest.appearance.paintArgb),
                    shape: BoxShape.circle,
                    border: Border.all(color: KovaTheme.muted),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    manifest.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '길이 ${meters(dimensions.length)} m   폭 ${meters(dimensions.width)} m'
              '   높이 ${meters(dimensions.height)} m'
              '   축간거리 ${meters(dimensions.wheelbase)} m',
              style: const TextStyle(color: KovaTheme.muted, fontSize: 13),
            ),
            for (final warning in result.warnings) ...[
              const SizedBox(height: 6),
              Text(
                warning,
                style: const TextStyle(color: KovaTheme.warning, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
