import 'package:flutter_test/flutter_test.dart';
import 'package:watch_bridge/watch_bridge.dart';

void main() {
  test('reads the head of a response, with lower-case header names', () {
    final head = parseHead(
      '{"status":200,"headers":{"Content-Type":"application/json"}}',
    );
    expect(head.status, 200);
    expect(head.headers, {'content-type': 'application/json'});
    expect(head.error, isNull);
  });

  test('reads a failed request as its error', () {
    expect(
      parseHead('{"error":"The request timed out."}').error,
      'The request timed out.',
    );
    expect(parseHead(null).error, isNotNull);
  });

  test('extrapolates the position only while the song advances', () {
    final at = DateTime(2026, 12, 26, 12);
    final snapshot = AudioSnapshot.fromJson({
      'index': 2,
      'playing': true,
      'advancing': true,
      'position': 10.5,
      'at': at.millisecondsSinceEpoch,
      'session': 'active',
    });
    expect(snapshot.index, 2);
    expect(snapshot.session, AudioSession.active);
    expect(
      snapshot.positionAt(at.add(const Duration(seconds: 5))),
      const Duration(milliseconds: 15500),
    );

    final paused = AudioSnapshot.fromJson({
      'playing': false,
      'advancing': false,
      'position': 10.5,
      'at': at.millisecondsSinceEpoch,
      'session': 'unknown',
    });
    expect(paused.session, AudioSession.inactive);
    expect(
      paused.positionAt(at.add(const Duration(minutes: 5))),
      const Duration(milliseconds: 10500),
    );
  });

  test('reads flags written as numbers', () {
    final snapshot = AudioSnapshot.fromJson({
      'playing': 1,
      'buffering': 0,
      'advancing': true,
      'ended': false,
      'at': 0,
    });
    expect(snapshot.playing, isTrue);
    expect(snapshot.buffering, isFalse);
    expect(snapshot.advancing, isTrue);
    expect(snapshot.ended, isFalse);
  });

  test('is absent outside a watch build', () {
    expect(WatchBridge.instance, isNull);
  });
}
