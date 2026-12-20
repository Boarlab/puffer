#include "system_volume.h"

#include <endpointvolume.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>
#include <mmdeviceapi.h>

#include <atomic>
#include <cmath>

namespace {

// Posted by the callbacks of Windows to the window, so the change reaches Dart on the thread of Flutter.
constexpr UINT kVolumeChanged = WM_APP + 0x50;
constexpr UINT kDefaultChanged = WM_APP + 0x51;

flutter::EncodableValue StateOf(IAudioEndpointVolume* endpoint) {
  float level = 0;
  BOOL muted = FALSE;
  endpoint->GetMasterVolumeLevelScalar(&level);
  endpoint->GetMute(&muted);
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("volume"),
       flutter::EncodableValue(static_cast<int>(std::lround(level * 100)))},
      {flutter::EncodableValue("muted"),
       flutter::EncodableValue(muted != FALSE)},
  });
}

}  // namespace

// Reference counting of a COM object that lives on the heap.
#define COM_REFCOUNT                                                  \
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }       \
  ULONG STDMETHODCALLTYPE Release() override {                        \
    const ULONG left = --refs_;                                       \
    if (left == 0) delete this;                                       \
    return left;                                                      \
  }                                                                   \
                                                                      \
 private:                                                             \
  std::atomic<ULONG> refs_{1};                                        \
                                                                      \
 public:

class VolumeCallback : public IAudioEndpointVolumeCallback {
 public:
  explicit VolumeCallback(HWND window) : window_(window) {}

  HRESULT STDMETHODCALLTYPE OnNotify(PAUDIO_VOLUME_NOTIFICATION_DATA) override {
    ::PostMessage(window_, kVolumeChanged, 0, 0);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** object) override {
    if (iid == __uuidof(IUnknown) ||
        iid == __uuidof(IAudioEndpointVolumeCallback)) {
      *object = static_cast<IAudioEndpointVolumeCallback*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  COM_REFCOUNT

 private:
  HWND window_;
};

class DefaultDeviceCallback : public IMMNotificationClient {
 public:
  explicit DefaultDeviceCallback(HWND window) : window_(window) {}

  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role,
                                                   LPCWSTR) override {
    if (flow == eRender && role == eConsole) {
      ::PostMessage(window_, kDefaultChanged, 0, 0);
    }
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override {
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR,
                                                   const PROPERTYKEY) override {
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** object) override {
    if (iid == __uuidof(IUnknown) || iid == __uuidof(IMMNotificationClient)) {
      *object = static_cast<IMMNotificationClient*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  COM_REFCOUNT

 private:
  HWND window_;
};

SystemVolume::SystemVolume(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  ::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                     IID_PPV_ARGS(&enumerator_));
  const auto& codec = flutter::StandardMethodCodec::GetInstance();
  methods_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "puffer/volume", &codec);
  methods_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        IAudioEndpointVolume* endpoint = Endpoint();
        if (endpoint == nullptr) {
          result->Error("unavailable", "no default output");
          return;
        }
        const auto* args = call.arguments();
        HRESULT hr = S_OK;
        if (call.method_name() == "get") {
          result->Success(StateOf(endpoint));
          return;
        } else if (call.method_name() == "setVolume" && args != nullptr &&
                   std::holds_alternative<int32_t>(*args)) {
          int32_t percent = std::get<int32_t>(*args);
          percent = percent < 0 ? 0 : (percent > 100 ? 100 : percent);
          hr = endpoint->SetMasterVolumeLevelScalar(
              static_cast<float>(percent) / 100.0f, nullptr);
        } else if (call.method_name() == "setMuted" && args != nullptr &&
                   std::holds_alternative<bool>(*args)) {
          hr = endpoint->SetMute(std::get<bool>(*args) ? TRUE : FALSE,
                                 nullptr);
        } else {
          result->NotImplemented();
          return;
        }
        if (SUCCEEDED(hr)) {
          result->Success();
        } else {
          result->Error("unavailable", "the output refused the change");
        }
      });

  events_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, "puffer/volume/changes", &codec);
  events_->SetStreamHandler(
      std::make_unique<
          flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     sink)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            sink_ = std::move(sink);
            Listen();
            return nullptr;
          },
          [this](const flutter::EncodableValue*)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            StopListening();
            sink_ = nullptr;
            return nullptr;
          }));
}

SystemVolume::~SystemVolume() {
  StopListening();
  ReleaseEndpoint();
  if (enumerator_ != nullptr) enumerator_->Release();
}

IAudioEndpointVolume* SystemVolume::Endpoint() {
  if (endpoint_ != nullptr || enumerator_ == nullptr) return endpoint_;
  IMMDevice* device = nullptr;
  if (FAILED(enumerator_->GetDefaultAudioEndpoint(eRender, eConsole,
                                                  &device))) {
    return nullptr;
  }
  device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                   reinterpret_cast<void**>(&endpoint_));
  device->Release();
  return endpoint_;
}

void SystemVolume::ReleaseEndpoint() {
  if (endpoint_ == nullptr) return;
  if (volume_callback_ != nullptr) {
    endpoint_->UnregisterControlChangeNotify(volume_callback_);
  }
  endpoint_->Release();
  endpoint_ = nullptr;
}

void SystemVolume::Listen() {
  listening_ = true;
  if (enumerator_ != nullptr && default_callback_ == nullptr) {
    default_callback_ = new DefaultDeviceCallback(window_);
    enumerator_->RegisterEndpointNotificationCallback(default_callback_);
  }
  if (volume_callback_ == nullptr) {
    volume_callback_ = new VolumeCallback(window_);
  }
  if (IAudioEndpointVolume* endpoint = Endpoint()) {
    endpoint->RegisterControlChangeNotify(volume_callback_);
  }
}

void SystemVolume::StopListening() {
  listening_ = false;
  if (endpoint_ != nullptr && volume_callback_ != nullptr) {
    endpoint_->UnregisterControlChangeNotify(volume_callback_);
  }
  if (volume_callback_ != nullptr) {
    volume_callback_->Release();
    volume_callback_ = nullptr;
  }
  if (enumerator_ != nullptr && default_callback_ != nullptr) {
    enumerator_->UnregisterEndpointNotificationCallback(default_callback_);
    default_callback_->Release();
    default_callback_ = nullptr;
  }
}

void SystemVolume::Send() {
  if (!listening_ || sink_ == nullptr) return;
  if (IAudioEndpointVolume* endpoint = Endpoint()) {
    sink_->Success(StateOf(endpoint));
  }
}

bool SystemVolume::HandleMessage(UINT message) {
  if (message == kVolumeChanged) {
    Send();
    return true;
  }
  if (message == kDefaultChanged) {
    // The endpoint of the new default output replaces the old one.
    ReleaseEndpoint();
    if (listening_ && volume_callback_ != nullptr) {
      if (IAudioEndpointVolume* endpoint = Endpoint()) {
        endpoint->RegisterControlChangeNotify(volume_callback_);
      }
    }
    Send();
    return true;
  }
  return false;
}
