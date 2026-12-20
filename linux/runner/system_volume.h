#ifndef RUNNER_SYSTEM_VOLUME_H_
#define RUNNER_SYSTEM_VOLUME_H_

#include <flutter_linux/flutter_linux.h>

// The volume of the default output of PipeWire or PulseAudio on the channels "puffer/volume" (get, setVolume, setMuted) and "puffer/volume/changes", which the phone as a Sendspin speaker sets and follows. The sound server is reached on first use, and changes are subscribed to only while Dart listens.
void system_volume_register(FlBinaryMessenger* messenger);

#endif  // RUNNER_SYSTEM_VOLUME_H_
