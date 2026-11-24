import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/dynamic_window_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sends window operations through the platform channel', () async {
    const channel = MethodChannel('euca_player/window_test');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'getDynamicMode' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final manager = MethodChannelDynamicWindowManager(
      channel: channel,
      supported: true,
    );

    expect(await manager.getIsDynamic(), isTrue);
    await manager.setDynamic(true);
    await manager.setSize(330, 86);
    await manager.startDrag();

    expect(calls.map((call) => call.method), [
      'getDynamicMode',
      'setDynamicMode',
      'setWindowSize',
      'startWindowDrag',
    ]);
    expect(calls[1].arguments, isTrue);
    expect(calls[2].arguments, {'width': 330.0, 'height': 86.0});
  });
}
