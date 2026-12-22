// kova_gwlight_1222: KovaParamsWatch keeps the settings read while shown (a
// widget test of its own: the binding of widget tests answers HttpClient
// requests with 400, see gateway_light_1222_test.dart for the real ones).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';
import 'package:kovalink/src/kova_params/kova_params_watch.dart';

import 'support/fake_kova_gateway.dart';

void main() {
  testWidgets('KovaParamsWatch watches while it is shown', (tester) async {
    final kova = KovaParamsController(
      clientFactory: (endpoint, onError) => KovaParamsClient.tryCreate(
        endpoint,
        transport: FakeKovaGateway(),
        onError: onError,
      ),
      pollInterval: null,
      pollWhileWatchedOnly: true,
      readOnly: true,
    );
    addTearDown(kova.dispose);
    await tester.pumpWidget(
      KovaParamsWatch(controller: kova, child: const SizedBox()),
    );
    expect(kova.watching, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(kova.watching, isFalse);
  });
}
