import 'package:flutter/services.dart';

const _channel = MethodChannel('cycle_coach/apple_music');
Future<dynamic> invokeMusic(String method, Map<String, dynamic> args) =>
    _channel.invokeMethod(method, args);
