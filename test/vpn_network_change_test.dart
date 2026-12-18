import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/services/auto_connect_controller.dart';
import 'auto_connect_controller_test.dart' show Rig, settle, cellular;

void main() {
  testWidgets('VPN activation retries saved endpoint before long backoff', (
    tester,
  ) async {
    final rig = Rig(nets: [cellular], last: 'https://100.90.80.70:8083');
    rig.auto.setEnabled(true);
    await settle(tester);
    for (final s in [1, 2, 5, 10]) {
      await settle(tester, Duration(seconds: s));
    }
    expect(rig.auto.nextRetry, const Duration(seconds: 15));
    expect(rig.probe.calls, isEmpty);
    rig.probe.device("100.90.80.70", 8083);
    rig.networks = [cellular, LocalNetwork.named('tun0', '100.69.151.78')];
    await settle(tester, const Duration(seconds: 4));
    expect(rig.log, contains('네트워크가 바뀌었어요.'));
    expect(rig.probe.calls, ['100.90.80.70:8083']);
    expect(rig.auto.phase, AutoConnectPhase.connected);
    rig.finish();
  });

  testWidgets('VPN without saved peer explains setup, never scans tailnet', (
    tester,
  ) async {
    final rig = Rig(
      nets: [cellular, LocalNetwork.named('tun0', '100.69.151.78')],
    );
    rig.auto.setEnabled(true);
    await settle(tester);
    expect(rig.auto.phase, AutoConnectPhase.waiting);
    expect(rig.probe.calls, isEmpty);
    expect(rig.log.any((s) => s.contains('콤마의 VPN 주소')), isTrue);
    expect(rig.log.any((s) => s.contains('연결된 와이파이·핫스팟이 없어요.')), isFalse);
    rig.finish();
  });
}
