package io.github.boarlab.puffer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // "current" is asked once each time the signal path opens; nothing listens for changes of route. "deviceName" is asked once when the speaker starts.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puffer/audio_output")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "current" -> result.success(currentOutput())
                    "deviceName" -> result.success(deviceName())
                    else -> result.notImplemented()
                }
            }
        // The media volume, which the phone as a Sendspin speaker plays at: Music Assistant sets it, and the volume buttons reach Music Assistant through the changes, which are listened to only while the speaker plays for a server.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puffer/volume")
            .setMethodCallHandler { call, result ->
                val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                when (call.method) {
                    "get" -> result.success(volumeState(audio))
                    "setVolume" -> {
                        val percent = (call.arguments as Number).toInt().coerceIn(0, 100)
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        audio.setStreamVolume(AudioManager.STREAM_MUSIC, (percent * max / 100.0).roundToInt(), 0)
                        result.success(null)
                    }
                    "setMuted" -> {
                        val direction = if (call.arguments as Boolean) AudioManager.ADJUST_MUTE else AudioManager.ADJUST_UNMUTE
                        audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, direction, 0)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "puffer/volume/changes")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var receiver: BroadcastReceiver? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    receiver = object : BroadcastReceiver() {
                        override fun onReceive(context: Context, intent: Intent) {
                            if (intent.getIntExtra(EXTRA_STREAM, -1) != AudioManager.STREAM_MUSIC) return
                            events.success(volumeState(audio))
                        }
                    }
                    // The system sends both to apps that register at run time; neither is part of the public SDK, and nothing else reports the volume buttons to an app in the background.
                    val filter = IntentFilter().apply {
                        addAction(VOLUME_CHANGED)
                        addAction(MUTE_CHANGED)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
                    } else {
                        registerReceiver(receiver, filter)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    receiver?.let { unregisterReceiver(it) }
                    receiver = null
                }
            })
    }

    /** The media volume as a percentage of its steps, and whether it is muted. */
    private fun volumeState(audio: AudioManager): Map<String, Any> {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val index = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        return mapOf(
            "volume" to (index * 100.0 / max).roundToInt(),
            "muted" to audio.isStreamMute(AudioManager.STREAM_MUSIC),
        )
    }

    private companion object {
        const val VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
        const val MUTE_CHANGED = "android.media.STREAM_MUTE_CHANGED_ACTION"
        const val EXTRA_STREAM = "android.media.EXTRA_VOLUME_STREAM_TYPE"
    }

    /** The name the person gave the phone in the system settings (About phone → Device name), or its model when the system has none. */
    private fun deviceName(): String =
        Settings.Global.getString(contentResolver, "device_name")?.takeIf { it.isNotBlank() } ?: Build.MODEL

    /** The device media plays through: the one the system routes media to, from Android 13, and before it the likeliest of the connected outputs, Bluetooth before USB before wired before the speaker. The name is the product name of the device; the speaker's would be that of the phone, so it has none. */
    private fun currentOutput(): Map<String, Any?>? {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val routed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                audio.getAudioDevicesForAttributes(
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build(),
                ).firstOrNull()
            } catch (e: Exception) {
                null
            }
        } else {
            null
        }
        val device = routed
            ?: audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .filter { rank(kind(it.type)) > 0 }
                .maxByOrNull { rank(kind(it.type)) }
            ?: return null
        val kind = kind(device.type)
        return mapOf(
            "kind" to kind,
            "name" to if (kind == "speaker") null else device.productName?.toString(),
        )
    }

    private fun kind(type: Int): String = when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE -> "speaker"
        AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL,
        AudioDeviceInfo.TYPE_AUX_LINE -> "wired"
        AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_BLE_BROADCAST -> "bluetooth"
        AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC,
        AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
        AudioDeviceInfo.TYPE_BUS -> "car"
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE, AudioDeviceInfo.TYPE_TELEPHONY,
        AudioDeviceInfo.TYPE_REMOTE_SUBMIX -> "none"
        else -> "other"
    }

    /** How likely media plays through a device of [kind] when several are connected. */
    private fun rank(kind: String): Int = when (kind) {
        "bluetooth" -> 6
        "usb" -> 5
        "wired" -> 4
        "hdmi" -> 3
        "car" -> 2
        "speaker" -> 1
        else -> 0
    }
}
