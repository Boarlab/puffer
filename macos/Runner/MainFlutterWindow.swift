import AudioToolbox
import Cocoa
import CoreAudio
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // The smallest window that still fits the phone layout; AppKit keeps the frame across starts.
    self.contentMinSize = NSSize(width: 400, height: 560)
    self.setFrameAutosaveName("PufferMainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)
    AudioOutputPlugin.register(
      with: flutterViewController.registrar(forPlugin: "AudioOutputPlugin"))
    SystemVolumePlugin.register(
      with: flutterViewController.registrar(forPlugin: "SystemVolumePlugin"))

    super.awakeFromNib()
  }
}

/// Answers `puffer/audio_output` with the default output device of the system, which AVPlayer plays through: its name, the sample rate it runs at and how it is connected. Asked once each time the signal path opens.
class AudioOutputPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "puffer/audio_output", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(AudioOutputPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "current" else {
      result(FlutterMethodNotImplemented)
      return
    }
    result(AudioOutputPlugin.defaultOutput())
  }

  private static func defaultOutput() -> [String: Any]? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
    else { return nil }

    var info: [String: Any] = ["kind": "other"]
    var name: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    address.mSelector = kAudioObjectPropertyName
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
      let name = name
    {
      info["name"] = name.takeRetainedValue() as String
    }
    var rate = Float64(0)
    size = UInt32(MemoryLayout<Float64>.size)
    address.mSelector = kAudioDevicePropertyNominalSampleRate
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr {
      info["sampleRate"] = rate
    }
    var transport = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    address.mSelector = kAudioDevicePropertyTransportType
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr {
      switch transport {
      case kAudioDeviceTransportTypeBuiltIn: info["kind"] = "speaker"
      case kAudioDeviceTransportTypeUSB: info["kind"] = "usb"
      case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
        info["kind"] = "bluetooth"
      case kAudioDeviceTransportTypeAirPlay: info["kind"] = "airplay"
      case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
        info["kind"] = "hdmi"
      default: break
      }
    }
    return info
  }
}

/// Answers `puffer/volume` (get, setVolume, setMuted) and streams `puffer/volume/changes` with the volume of the default output device, which the phone as a Sendspin speaker sets and follows: its virtual main volume, the one of the menu bar and the volume keys, and its mute. The listeners run only while Dart listens, and move to the new device when the default output changes.
class SystemVolumePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var device = AudioDeviceID(0)
  private var deviceListener: AudioObjectPropertyListenerBlock?
  private var defaultListener: AudioObjectPropertyListenerBlock?

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = SystemVolumePlugin()
    registrar.addMethodCallDelegate(
      plugin,
      channel: FlutterMethodChannel(name: "puffer/volume", binaryMessenger: registrar.messenger))
    FlutterEventChannel(name: "puffer/volume/changes", binaryMessenger: registrar.messenger)
      .setStreamHandler(plugin)
  }

  private static var defaultAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain)

  private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
  }

  private static var volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
  private static var muteAddress = address(kAudioDevicePropertyMute)

  private static func defaultDevice() -> AudioDeviceID? {
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &defaultAddress, 0, nil, &size, &device) == noErr,
      device != 0
    else { return nil }
    return device
  }

  /// The volume as a percentage and the mute, or nil for a device without a volume, such as some HDMI and USB outputs.
  private static func state(of device: AudioDeviceID) -> [String: Any]? {
    var volume = Float32(0)
    var size = UInt32(MemoryLayout<Float32>.size)
    guard AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &volume) == noErr
    else { return nil }
    var muted = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    if AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &muted) != noErr {
      muted = 0
    }
    return ["volume": Int((volume * 100).rounded()), "muted": muted != 0]
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let device = SystemVolumePlugin.defaultDevice() else {
      result(FlutterError(code: "unavailable", message: "no default output", details: nil))
      return
    }
    switch call.method {
    case "get":
      if let state = SystemVolumePlugin.state(of: device) {
        result(state)
      } else {
        result(FlutterError(code: "unavailable", message: "the output has no volume", details: nil))
      }
    case "setVolume":
      guard let percent = call.arguments as? Int else {
        result(FlutterMethodNotImplemented)
        return
      }
      var volume = Float32(min(max(percent, 0), 100)) / 100
      let status = AudioObjectSetPropertyData(
        device, &SystemVolumePlugin.volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size),
        &volume)
      respond(status, result)
    case "setMuted":
      guard let muted = call.arguments as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      var value = UInt32(muted ? 1 : 0)
      let status = AudioObjectSetPropertyData(
        device, &SystemVolumePlugin.muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
      respond(status, result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func respond(_ status: OSStatus, _ result: FlutterResult) {
    if status == noErr {
      result(nil)
    } else {
      result(
        FlutterError(
          code: "unavailable", message: "the output refused the change (\(status))", details: nil))
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    let followDefault: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.attach()
      self?.send()
    }
    defaultListener = followDefault
    AudioObjectAddPropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject), &SystemVolumePlugin.defaultAddress, .main,
      followDefault)
    attach()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    detach()
    if let listener = defaultListener {
      AudioObjectRemovePropertyListenerBlock(
        AudioObjectID(kAudioObjectSystemObject), &SystemVolumePlugin.defaultAddress, .main, listener)
    }
    defaultListener = nil
    sink = nil
    return nil
  }

  /// Listens to the volume and the mute of the default output device, in place of the previous one.
  private func attach() {
    detach()
    guard let device = SystemVolumePlugin.defaultDevice() else { return }
    let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.send() }
    AudioObjectAddPropertyListenerBlock(device, &SystemVolumePlugin.volumeAddress, .main, listener)
    AudioObjectAddPropertyListenerBlock(device, &SystemVolumePlugin.muteAddress, .main, listener)
    self.device = device
    deviceListener = listener
  }

  private func detach() {
    if let listener = deviceListener, device != 0 {
      AudioObjectRemovePropertyListenerBlock(
        device, &SystemVolumePlugin.volumeAddress, .main, listener)
      AudioObjectRemovePropertyListenerBlock(device, &SystemVolumePlugin.muteAddress, .main, listener)
    }
    deviceListener = nil
    device = 0
  }

  private func send() {
    guard let sink = sink, let device = SystemVolumePlugin.defaultDevice(),
      let state = SystemVolumePlugin.state(of: device)
    else { return }
    sink(state)
  }
}
