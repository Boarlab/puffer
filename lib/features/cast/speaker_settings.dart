import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/widgets/text_input_dialog.dart';
import '../../app/playback_providers.dart';
import '../../app/sendspin_providers.dart';
import '../../data/music_assistant/ma_client.dart';
import '../../data/music_assistant/ma_models.dart';
import '../../data/music_assistant/ma_speaker_setup.dart';
import '../../sendspin/session.dart';
import '../../ui/messages.dart';
import '../../l10n/l10n.dart';

/// The phone as a Sendspin speaker of Music Assistant. Signed in to Music Assistant, the phone connects to it; otherwise Music Assistant finds the phone on the local network. Either way it plays on the phone once an operator pairs or approves it, which the app does for them when its Music Assistant account may set up players.
class SpeakerSettings extends ConsumerWidget {
  const SpeakerSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(sendspinEnabledProvider);
    final name = ref.watch(sendspinNameProvider);
    final status =
        ref.watch(sendspinStatusProvider).value ?? const SendspinStatus();
    final service = ref.watch(sendspinServiceProvider).value;
    final token = service?.pairingToken;
    final outbound = service?.webserver;
    // Music Assistant accepts a new speaker only once an operator pairs or approves it.
    final setup = status.connected
        ? ref.watch(ownPlayerNeedingSetupProvider)
        : null;
    final client = ref.watch(maClientProvider);
    return Column(
      children: [
        SwitchListTile(
          title: Text(l10n.playSpeaker),
          subtitle: Text(l10n.musicAssistantCanPlayPhone),
          value: enabled,
          onChanged: (v) => ref.read(sendspinEnabledProvider.notifier).set(v),
        ),
        if (enabled) ...[
          ListTile(
            title: Text(l10n.speakerName),
            subtitle: Text(name),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () async {
              final value = await askText(
                context,
                title: l10n.speakerName,
                initial: name,
              );
              if (value != null) {
                await ref.read(sendspinCustomNameProvider.notifier).set(value);
              }
            },
          ),
          ListTile(
            leading: Icon(
              status.connected ? Icons.check_circle : Icons.wifi_tethering,
              color: status.connected
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: Text(
              status.connected
                  ? l10n.connectedTo(status.serverName ?? 'Music Assistant')
                  : l10n.waitingMusicAssistant,
            ),
            subtitle: Text(
              !status.connected
                  // Connecting out, the address it connects to; otherwise Music Assistant has to find the phone.
                  ? [
                      ?outbound?.baseUrl.host,
                      ?status.problem,
                    ].join(' · ').ifEmpty(l10n.musicAssistantFindsPhoneLocal)
                  : setup != null
                  ? l10n.speakerNeedsSetup
                  : [
                      if (status.groupName case final group?) l10n.group(group),
                      if (status.playing) l10n.playingNow,
                    ].join(' · ').ifEmpty(l10n.speakerReady),
            ),
          ),
          if (setup != null && token != null && client != null)
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(l10n.pairWithMusicAssistant),
              onTap: () => runSpeakerPairing(client, setup, token),
            ),
          if (token != null)
            ExpansionTile(
              title: Text(l10n.advanced),
              children: [
                if (status.connected)
                  ListTile(
                    leading: Icon(
                      status.paired ? Icons.lock_outline : Icons.lock_open,
                    ),
                    title: Text(status.paired ? l10n.paired : l10n.notPaired),
                  ),
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: Text(l10n.pairingToken),
                  subtitle: Text(l10n.pasteIntoSettingsNamePlayer(name)),
                  trailing: IconButton(
                    tooltip: l10n.copyPairingToken,
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: token));
                      showMessage(l10n.pairingTokenCopied);
                    },
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

/// Pairs [player], the phone as a speaker, with the Music Assistant of [client], and says how it went.
Future<void> runSpeakerPairing(
  MusicAssistantClient client,
  MaPlayer player,
  String token,
) async {
  try {
    await pairSpeaker(client.command, player.id, token);
    showMessage(l10n.speakerPairedMusicAssistant);
  } on Exception catch (e) {
    final reason = switch (e) {
      SpeakerSetupException(:final message?) => message,
      MaException(:final message) => message,
      _ => null,
    };
    showMessage(
      [?reason, l10n.speakerSetUpInMusicAssistant(player.name)].join(' '),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
