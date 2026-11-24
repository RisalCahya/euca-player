import 'dart:io';

import 'package:flutter/services.dart';

abstract interface class DynamicWindowManager {
  bool get isSupported;

  Future<bool> getIsDynamic();
  Future<void> setDynamic(bool enabled);
  Future<void> setSize(double width, double height);
  Future<void> startDrag();
}

class MethodChannelDynamicWindowManager implements DynamicWindowManager {
  MethodChannelDynamicWindowManager({
    this.channel = const MethodChannel('euca_player/window'),
    bool? supported,
  }) : _supported = supported ?? Platform.isWindows;

  final MethodChannel channel;
  final bool _supported;

  @override
  bool get isSupported => _supported;

  @override
  Future<bool> getIsDynamic() async {
    if (!isSupported) return false;
    return await channel.invokeMethod<bool>('getDynamicMode') ?? false;
  }

  @override
  Future<void> setDynamic(bool enabled) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('setDynamicMode', enabled);
  }

  @override
  Future<void> setSize(double width, double height) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('setWindowSize', {
      'width': width,
      'height': height,
    });
  }

  @override
  Future<void> startDrag() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('startWindowDrag');
  }
}
