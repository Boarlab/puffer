import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/data/music_assistant/ma_speaker_setup.dart';

/// A Music Assistant that answers each command with the next of [steps] and records the commands.
class FakeFlow {
  FakeFlow(this.steps);

  final List<MaJson> steps;
  final sent = <(String, MaJson)>[];

  Future<Object?> call(String command, MaJson args) async {
    sent.add((command, args));
    if (command == 'config/flows/abort') return null;
    return steps.removeAt(0);
  }
}

MaJson form(String stepId, {List<String>? options, Map? errors}) => {
  'flow_id': 'f',
  'type': 'form',
  'step_id': stepId,
  'entries': [
    if (options != null)
      {
        'key': 'connect_method',
        'options': [
          for (final o in options) {'value': o},
        ],
      },
  ],
  'errors': ?errors,
};

const finish = {'flow_id': 'f', 'type': 'finish', 'step_id': 'done'};

void main() {
  test(
    'the speaker pairs with its own token rather than taking guest access',
    () async {
      final flow = FakeFlow([
        form('approve_device', options: ['unpaired', 'pair']),
        form('enter_token'),
        {'flow_id': 'f', 'type': 'progress', 'step_id': 'pairing'},
        finish,
      ]);
      await pairSpeaker(flow.call, 'phone', 'TOKEN', poll: Duration.zero);
      expect(flow.sent.map((c) => c.$1), [
        'config/players/setup',
        'config/flows/submit',
        'config/flows/submit',
        'config/flows/get',
      ]);
      expect(flow.sent[0].$2, {'player_id': 'phone'});
      expect(flow.sent[1].$2['values'], {'connect_method': 'pair'});
      expect(flow.sent[2].$2['values'], {'pairing_token': 'TOKEN'});
    },
  );

  test(
    'a refused token ends the flow with the reason of Music Assistant',
    () async {
      final flow = FakeFlow([
        form('enter_token'),
        form('enter_token', errors: {'base': 'The token is not valid'}),
      ]);
      await expectLater(
        pairSpeaker(flow.call, 'phone', 'TOKEN', poll: Duration.zero),
        throwsA(
          isA<SpeakerSetupException>().having(
            (e) => e.message,
            'message',
            'The token is not valid',
          ),
        ),
      );
      expect(flow.sent.last.$1, 'config/flows/abort');
    },
  );

  test(
    'a step the phone cannot answer, such as a PIN, ends the flow',
    () async {
      final flow = FakeFlow([form('enter_dynamic_pin')]);
      await expectLater(
        pairSpeaker(flow.call, 'phone', 'TOKEN', poll: Duration.zero),
        throwsA(isA<SpeakerSetupException>()),
      );
      expect(flow.sent.last.$1, 'config/flows/abort');
    },
  );

  test('an aborted flow throws the reason Music Assistant gives', () async {
    final flow = FakeFlow([
      {
        'flow_id': 'f',
        'type': 'abort',
        'step_id': 'abort',
        'reason': 'Nothing to configure',
      },
    ]);
    await expectLater(
      pairSpeaker(flow.call, 'phone', 'TOKEN', poll: Duration.zero),
      throwsA(
        isA<SpeakerSetupException>().having(
          (e) => e.message,
          'message',
          'Nothing to configure',
        ),
      ),
    );
  });
}
