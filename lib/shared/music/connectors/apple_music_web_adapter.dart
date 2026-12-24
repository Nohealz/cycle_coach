import 'dart:js_interop';
import 'dart:convert';

@JS('cycleCoachMusicKit.call')
external JSPromise<JSString> _call(JSString method, JSString args);
Future<dynamic> invokeMusic(String method, Map<String, dynamic> args) async {
  final result = await _call(method.toJS, jsonEncode(args).toJS).toDart;
  return jsonDecode(result.toDart);
}
