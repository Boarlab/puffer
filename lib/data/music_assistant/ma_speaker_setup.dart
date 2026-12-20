import 'dart:async';

import 'ma_client.dart';
import 'ma_models.dart';

/// Sends one Music Assistant API command, as [MusicAssistantClient.command] does.
typedef MaCommand = Future<Object?> Function(String command, MaJson args);

/// Why the setup of the speaker stopped before Music Assistant accepted it. [message] is the reason Music Assistant gave, in its own language, or null when it gave none.
class SpeakerSetupException implements Exception {
  const SpeakerSetupException([this.message]);

  final String? message;

  @override
  String toString() => message ?? 'SpeakerSetupException';
}

/// Pairs the phone as a speaker with Music Assistant through the setup flow of [playerId], the one an operator runs in its settings: the flow asks how the device connects, the answer is "pair", and the pairing token of the phone, [token], goes into the token step. Music Assistant then pairs with the phone over its Sendspin connection, so the speaker plays without guest access.
///
/// A step the phone cannot answer, such as a PIN, ends the flow and throws [SpeakerSetupException], and so does a flow that Music Assistant ends without a result. [poll] is the wait between two looks at a step that is still working.
Future<void> pairSpeaker(
  MaCommand command,
  String playerId,
  String token, {
  Duration poll = const Duration(seconds: 1),
}) async {
  var step = _step(
    await command('config/players/setup', {'player_id': playerId}),
  );
  // Each form is answered once; the same form back means Music Assistant refused the answer.
  final answered = <String>{};
  // A flow that works for two minutes on one step has stalled: Music Assistant itself gives up on a pairing after two minutes.
  final deadline = DateTime.now().add(const Duration(minutes: 2));
  while (true) {
    final id = step['flow_id'] as String;
    switch (step['type']) {
      case 'finish':
        return;
      case 'abort':
        throw SpeakerSetupException(step['reason'] as String?);
      case 'progress':
        if (DateTime.now().isAfter(deadline)) {
          await _abort(command, id);
          throw const SpeakerSetupException();
        }
        await Future<void>.delayed(poll);
        step = _step(await command('config/flows/get', {'flow_id': id}));
      case 'form':
        final stepId = step['step_id'] as String;
        final values = _answer(step, token);
        if (values == null || !answered.add(stepId)) {
          await _abort(command, id);
          throw SpeakerSetupException(_firstError(step));
        }
        step = _step(
          await command('config/flows/submit', {
            'flow_id': id,
            'values': values,
          }),
        );
      default:
        await _abort(command, id);
        throw const SpeakerSetupException();
    }
  }
}

/// The values for a form of the flow, or null for a form the phone cannot fill in.
MaJson? _answer(MaJson step, String token) {
  final entries = [
    for (final e in (step['entries'] as List?) ?? const [])
      if (e is Map) e,
  ];
  switch (step['step_id']) {
    case 'approve_device':
      // A choice between guest access and pairing; a device that offers no pairing has no choice, and the empty form approves guest access.
      for (final e in entries) {
        if (e['key'] != 'connect_method') continue;
        final options = [
          for (final o in (e['options'] as List?) ?? const [])
            if (o is Map) o['value'],
        ];
        return options.contains('pair') ? {'connect_method': 'pair'} : null;
      }
      return {};
    case 'enter_token':
      return {'pairing_token': token};
    default:
      return null;
  }
}

String? _firstError(MaJson step) {
  final errors = step['errors'];
  if (errors is Map && errors.isNotEmpty) return '${errors.values.first}';
  return null;
}

MaJson _step(Object? result) {
  if (result is Map<String, dynamic>) return result;
  throw const SpeakerSetupException();
}

Future<void> _abort(MaCommand command, String flowId) async {
  try {
    await command('config/flows/abort', {'flow_id': flowId});
  } on Exception {
    // The flow may have ended on its own; Music Assistant drops a stale flow after a while.
  }
}
