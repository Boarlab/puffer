#ifndef RUNNER_SYSTEM_VOLUME_H_
#define RUNNER_SYSTEM_VOLUME_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

struct IMMDeviceEnumerator;
struct IAudioEndpointVolume;
class VolumeCallback;
class DefaultDeviceCallback;

// The volume of the default output device on the channels "puffer/volume" (get, setVolume, setMuted) and "puffer/volume/changes", which the phone as a Sendspin speaker sets and follows: the master volume and mute of WASAPI, the ones of the taskbar and the volume keys. Changes are listened to only while Dart listens; the callbacks of Windows run on another thread and post a message to [window], whose handler calls HandleMessage on the thread of Flutter.
class SystemVolume {
 public:
  SystemVolume(flutter::BinaryMessenger* messenger, HWND window);
  ~SystemVolume();

  // Handles the messages the callbacks post; returns whether [message] was one of them.
  bool HandleMessage(UINT message);

 private:
  // The endpoint of the default output, opened again after the default changes; null when there is none.
  IAudioEndpointVolume* Endpoint();
  void ReleaseEndpoint();
  void Listen();
  void StopListening();
  void Send();

  HWND window_;
  IMMDeviceEnumerator* enumerator_ = nullptr;
  IAudioEndpointVolume* endpoint_ = nullptr;
  VolumeCallback* volume_callback_ = nullptr;
  DefaultDeviceCallback* default_callback_ = nullptr;
  bool listening_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> methods_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> events_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> sink_;
};

#endif  // RUNNER_SYSTEM_VOLUME_H_
