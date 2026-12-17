// kovalink_webtab_fix4 (비서실장님께 보낸 최소안 12:12 · 설계 DESIGN_FIX4 ·
// 비서실장님 12:20 글 1582960765407727661): which Android WebView profile is
// each comma's kovaweb storage, and which profiles are retired.
//
// A profile is attached to a comma (pin) and its registration. Its name is
// random (`kovaweb-` + 32 hex digits); it is written down here before it is
// first used, and it is never handed out again - not while it is active,
// and not after it is retired, in any deletion state. A retired profile is
// never bound to a view again; its deletion goes through the states below
// and is never reported as finished on the disk (no public API shows that).
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Where a retired profile's deletion is (the four names of 12:2x).
enum KovawebDeletion {
  /// 재사용 금지·삭제 대기: the retirement is written down, nothing deleted yet.
  waiting,

  /// 삭제 접수: ProfileStore.deleteProfile answered true (asynchronous by its
  /// documentation - not a finished disk deletion).
  accepted,

  /// 목록에서 사라짐: no longer in ProfileStore.getAllProfileNames. Whether its
  /// files are gone from the disk stays 미확인 (디스크 삭제 미확인).
  gone,
}

/// One retired profile.
@immutable
class KovawebRetired {
  const KovawebRetired({
    this.pin,
    this.state = KovawebDeletion.waiting,
    this.gate = false,
    this.cleared = false,
  });

  /// The comma it was for; null for a profile found on the device that the
  /// table did not know.
  final String? pin;
  final KovawebDeletion state;

  /// Its registration was removed: a new registration of [pin] opens only
  /// once this one is [settled].
  final bool gate;

  /// Its cookies and web data were removed, both reported done by the
  /// WebView (removeAllCookies and deleteBrowsingData callbacks).
  final bool cleared;

  /// Releases the re-registration gate after clear callbacks, deletion
  /// acceptance or observed absence. The retired name stays unavailable;
  /// none of these results proves late responses have finished.
  bool get settled => cleared || state != KovawebDeletion.waiting;

  KovawebRetired copyWith({KovawebDeletion? state, bool? cleared}) =>
      KovawebRetired(
        pin: pin,
        state: state ?? this.state,
        gate: gate,
        cleared: cleared ?? this.cleared,
      );

  /// The same record, now also waited for by a new registration of [pin].
  KovawebRetired gated() =>
      KovawebRetired(pin: pin, state: state, gate: true, cleared: cleared);

  Map<String, Object?> toJson() => {
    'pin': ?pin,
    'state': state.name,
    if (gate) 'gate': true,
    if (cleared) 'cleared': true,
  };
}

/// The pin -> profile table of the comma web storages.
@immutable
class KovawebProfileTable {
  const KovawebProfileTable({
    this.active = const {},
    this.unbound = const {},
    this.retired = const {},
  });

  static const empty = KovawebProfileTable();
  static final pinPattern = RegExp(r'^[0-9a-f]{64}$');
  static final namePattern = RegExp(r'^kovaweb-[0-9a-f]{32}$');

  /// pin -> its comma's profile.
  final Map<String, String> active;

  /// Active names never bound to a view yet: the next bind must find the
  /// name absent on the device (it creates the profile).
  final Set<String> unbound;

  /// name -> retirement; kept for good (no name comes back).
  final Map<String, KovawebRetired> retired;

  bool get isEmpty => active.isEmpty && retired.isEmpty;

  /// The name is the table's in any way (active or retired).
  bool knows(String name) =>
      active.containsValue(name) || retired.containsKey(name);

  KovawebProfileTable _with({
    Map<String, String>? active,
    Set<String>? unbound,
    Map<String, KovawebRetired>? retired,
  }) => KovawebProfileTable(
    active: Map.unmodifiable(active ?? this.active),
    unbound: Set.unmodifiable(unbound ?? this.unbound),
    retired: Map.unmodifiable(retired ?? this.retired),
  );

  /// [pin] gets the new [name] (not bound yet).
  KovawebProfileTable withActive(String pin, String name) =>
      _with(active: {...active, pin: name}, unbound: {...unbound, name});

  /// [name] was bound to a view (the device has it now).
  KovawebProfileTable boundNow(String name) =>
      _with(unbound: {...unbound}..remove(name));

  /// [pin]'s profile is retired: never bound again. [gate]: its registration
  /// was removed (see [KovawebRetired.gate]).
  KovawebProfileTable retiring(String pin, {required bool gate}) {
    final name = active[pin];
    if (name == null) return this;
    return _with(
      active: {...active}..remove(pin),
      unbound: {...unbound}..remove(name),
      retired: {
        ...retired,
        name: KovawebRetired(pin: pin, gate: gate),
      },
    );
  }

  /// A profile on the device that the table did not know: retired.
  KovawebProfileTable retiringUnknown(String name) => knows(name)
      ? this
      : _with(retired: {...retired, name: const KovawebRetired()});

  /// [pin]'s registration was removed: its active profile is retired and
  /// every profile of [pin] retired before (an A->B->A rotation, a
  /// collision) is gated too - a new registration of [pin] opens only once
  /// each is settled (비서실장님 c955f94 검토 (3)).
  KovawebProfileTable retiringAll(String pin) {
    final next = retiring(pin, gate: true);
    if (!next.retired.values.any((r) => r.pin == pin && !r.gate)) return next;
    return next._with(
      retired: {
        for (final MapEntry(key: name, value: record) in next.retired.entries)
          name: record.pin == pin && !record.gate ? record.gated() : record,
      },
    );
  }

  KovawebProfileTable withRetired(String name, KovawebRetired record) =>
      retired.containsKey(name)
      ? _with(retired: {...retired, name: record})
      : this;

  Map<String, Object?> toJson() => {
    if (active.isNotEmpty)
      'active': {
        for (final pin in active.keys.toList()..sort()) pin: active[pin],
      },
    if (unbound.isNotEmpty) 'unbound': unbound.toList()..sort(),
    if (retired.isNotEmpty)
      'retired': {
        for (final name in retired.keys.toList()..sort())
          name: retired[name]!.toJson(),
      },
  };

  /// Tolerant reader: only well-formed entries. A name that is active for
  /// two commas, or active and retired, is not active any more (retired):
  /// it must never serve two commas or come back.
  factory KovawebProfileTable.fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final retired = <String, KovawebRetired>{};
    final rawRetired = raw['retired'];
    if (rawRetired is Map) {
      for (final MapEntry(key: name, value: entry) in rawRetired.entries) {
        if (name is! String || !namePattern.hasMatch(name) || entry is! Map) {
          continue;
        }
        final pin = entry['pin'];
        final state = KovawebDeletion.values
            .where((s) => s.name == entry['state'])
            .firstOrNull;
        retired[name] = KovawebRetired(
          pin: pin is String && pinPattern.hasMatch(pin) ? pin : null,
          state: state ?? KovawebDeletion.waiting,
          gate: entry['gate'] == true,
          cleared: entry['cleared'] == true,
        );
      }
    }
    final active = <String, String>{};
    final rawActive = raw['active'];
    if (rawActive is Map) {
      for (final MapEntry(key: pin, value: name) in rawActive.entries) {
        if (pin is String &&
            name is String &&
            pinPattern.hasMatch(pin) &&
            namePattern.hasMatch(name)) {
          active[pin] = name;
        }
      }
    }
    final counts = <String, int>{};
    for (final name in active.values) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    for (final MapEntry(key: pin, value: name) in active.entries.toList()) {
      if (counts[name]! > 1 || retired.containsKey(name)) {
        active.remove(pin);
        retired.putIfAbsent(name, KovawebRetired.new);
      }
    }
    final rawUnbound = raw['unbound'];
    final unbound = {
      if (rawUnbound is List)
        for (final name in rawUnbound)
          if (name is String && active.containsValue(name)) name,
    };
    return KovawebProfileTable(
      active: Map.unmodifiable(active),
      unbound: Set.unmodifiable(unbound),
      retired: Map.unmodifiable(retired),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KovawebProfileTable &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
