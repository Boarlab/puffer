import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

const _channel = MethodChannel('puffer/audio_output');

/// The name a person gave this device: on Android the device name of the system settings (`MainActivity.kt`), elsewhere the host name without its domain. Null when the system gives none or only `localhost`. Asked once, when the speaker starts or its settings open.
Future<String?> deviceName() async {
  String? name;
  try {
    name = Platform.isAndroid
        ? await _channel.invokeMethod<String>('deviceName')
        : Platform.localHostname;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  return cleanDeviceName(name);
}

/// [raw] without a domain (`studio.local` is `studio`) and capped at 30 characters; null when nothing is left or it is `localhost`.
String? cleanDeviceName(String? raw) {
  var name = raw?.trim() ?? '';
  // A host name carries its domain after the first dot; a device name such as "Jo's Pixel 8" has none to drop.
  if (!name.contains(' ')) name = name.split('.').first;
  if (name.isEmpty || name.toLowerCase() == 'localhost') return null;
  return name.characters.take(30).toString();
}

/// The name Music Assistant shows for this speaker until a person picks one: "Puffer" and the name of the device.
String defaultSpeakerName(String? device) =>
    device == null ? 'Puffer' : 'Puffer ($device)';
