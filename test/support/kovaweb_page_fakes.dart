// kovaweb_fullview_1218: a stand-in for kovaweb's page in layout tests and
// review captures - a profile store that always has room and a "page" that
// is only a box (no WebView, no network). It reports through its host what
// the real view would: bound to the comma's own profile first, then loaded,
// then (on [PageSurface.finish]) the main frame done.
import 'package:flutter/material.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';

class PageStores implements KovawebStores {
  final device = <String>{};
  final live = <String>{};

  @override
  Future<bool> isFree(String profile) async => !live.contains(profile);

  @override
  Future<List<String>> names() async => device.toList();

  @override
  Future<KovawebClear> clear(String profile) async =>
      device.contains(profile) ? KovawebClear.cleared : KovawebClear.absent;

  @override
  Future<KovawebDelete> delete(String profile) async =>
      device.remove(profile) ? KovawebDelete.accepted : KovawebDelete.absent;
}

class PageSurface implements KovawebSurface {
  PageSurface(this.host, this.stores, {this.failLoad = false, this.painted});

  final KovawebSurfaceHost host;
  final PageStores stores;

  /// load() throws, as a page that does not open.
  final bool failLoad;

  /// Captures paint the page's area so its edges show; tests leave it empty.
  final Widget? painted;
  int loads = 0;
  bool closed = false;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    key: ValueKey('fake-web-${host.target.host}'),
    child: painted,
  );

  @override
  Future<void> initialize() async {
    stores
      ..device.add(host.profile)
      ..live.add(host.profile);
    host.bound();
  }

  @override
  Future<void> load() async {
    if (failLoad) throw StateError('load failed');
    loads++;
  }

  /// The main frame finished: the tab shows the page.
  void finish() => host.finished(host.target.origin.toString());

  @override
  Future<void> close() async {
    closed = true;
    stores.live.remove(host.profile);
  }
}
