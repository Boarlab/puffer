import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/core/device_name.dart';

void main() {
  test('a host name loses its domain', () {
    expect(cleanDeviceName('studio.local'), 'studio');
    expect(cleanDeviceName('fedora'), 'fedora');
  });

  test('a device name with spaces keeps its dots', () {
    expect(cleanDeviceName("Jo's Pixel 8 v.2"), "Jo's Pixel 8 v.2");
  });

  test('no name, or only localhost, gives none', () {
    expect(cleanDeviceName(null), isNull);
    expect(cleanDeviceName('  '), isNull);
    expect(cleanDeviceName('localhost'), isNull);
    expect(cleanDeviceName('localhost.localdomain'), isNull);
  });

  test('a long name is capped at 30 characters', () {
    expect(cleanDeviceName('a' * 50), 'a' * 30);
  });

  test('the default speaker name is Puffer and the device', () {
    expect(defaultSpeakerName('Pixel 8'), 'Puffer (Pixel 8)');
    expect(defaultSpeakerName(null), 'Puffer');
  });
}
