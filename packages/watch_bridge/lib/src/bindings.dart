import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef _SignalNative = Void Function(Int64);

/// The native side of the package (watchos/Classes/watch_bridge_ffi.m) over dart:ffi, present only in a build of flutter-watchos.
///
/// Native wakes Dart through one [NativeCallable.listener] with a number and no payload: 0 when the player changed, the id of an HTTP request when it finished. Dart then reads the state or the response synchronously, so nothing is passed that native could free first.
class WatchBridge {
  WatchBridge._(DynamicLibrary library) : _library = library;

  /// The entry point that flutter-watchos registers; the bridge needs no setup before [instance].
  static void registerWith() {}

  static WatchBridge? _instance;
  static bool _probed = false;

  /// The bridge in a watch build, null anywhere else (stock Flutter on Linux, tests).
  static WatchBridge? get instance {
    if (_probed) return _instance;
    _probed = true;
    final process = DynamicLibrary.process();
    if (process.providesSymbol('wb_set_callback')) {
      _instance = WatchBridge._(process).._listen();
    }
    return _instance;
  }

  final DynamicLibrary _library;
  late final NativeCallable<_SignalNative> _callable;

  final _audioChanges = StreamController<void>.broadcast(sync: true);
  final _pending = <int, Completer<void>>{};
  int _nextRequestId = 1;

  /// Fires each time the player changed.
  Stream<void> get audioChanges => _audioChanges.stream;

  void _listen() {
    _callable = NativeCallable<_SignalNative>.listener(_onSignal)
      ..keepIsolateAlive = false;
    _setCallback(_callable.nativeFunction);
  }

  void _onSignal(int value) {
    if (value == 0) {
      _audioChanges.add(null);
    } else {
      _pending.remove(value)?.complete();
    }
  }

  late final _setCallback = _library
      .lookupFunction<
        Void Function(Pointer<NativeFunction<_SignalNative>>),
        void Function(Pointer<NativeFunction<_SignalNative>>)
      >('wb_set_callback');

  late final _audioActivate = _library
      .lookupFunction<Void Function(), void Function()>('wb_audio_activate');
  late final _audioSetQueue = _library
      .lookupFunction<
        Void Function(Pointer<Utf8>, Int32),
        void Function(Pointer<Utf8>, int)
      >('wb_audio_set_queue');
  late final _audioPlay = _library
      .lookupFunction<Void Function(), void Function()>('wb_audio_play');
  late final _audioPause = _library
      .lookupFunction<Void Function(), void Function()>('wb_audio_pause');
  late final _audioSkipTo = _library
      .lookupFunction<Void Function(Int32), void Function(int)>(
        'wb_audio_skip_to',
      );
  late final _audioUpdateQueue = _library
      .lookupFunction<
        Void Function(Pointer<Utf8>, Int32),
        void Function(Pointer<Utf8>, int)
      >('wb_audio_update_queue');
  late final _audioSetRepeat = _library
      .lookupFunction<Void Function(Int32), void Function(int)>(
        'wb_audio_set_repeat',
      );
  late final _audioStop = _library
      .lookupFunction<Void Function(), void Function()>('wb_audio_stop');
  late final _audioState = _library
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        'wb_audio_state',
      );
  late final _httpStart = _library
      .lookupFunction<
        Void Function(
          Int64,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Pointer<Uint8>,
          Int64,
          Double,
        ),
        void Function(
          int,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Pointer<Uint8>,
          int,
          double,
        )
      >('wb_http_start');
  late final _httpCancel = _library
      .lookupFunction<Void Function(Int64), void Function(int)>(
        'wb_http_cancel',
      );
  late final _httpTakeHead = _library
      .lookupFunction<
        Pointer<Utf8> Function(Int64),
        Pointer<Utf8> Function(int)
      >('wb_http_take_head');
  late final _httpTakeBody = _library
      .lookupFunction<
        Pointer<Uint8> Function(Int64, Pointer<Int64>),
        Pointer<Uint8> Function(int, Pointer<Int64>)
      >('wb_http_take_body');
  late final _free = _library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('wb_free');

  String? _takeString(Pointer<Utf8> pointer) {
    if (pointer == nullptr) return null;
    try {
      return pointer.toDartString();
    } finally {
      _free(pointer.cast());
    }
  }

  // ------------------------------------------------------------ audio

  void activateAudio() => _audioActivate();

  void setQueue(String queueJson, int startIndex) {
    using((arena) {
      _audioSetQueue(queueJson.toNativeUtf8(allocator: arena), startIndex);
    });
  }

  void play() => _audioPlay();
  void pause() => _audioPause();
  void skipTo(int index) => _audioSkipTo(index);
  void stop() => _audioStop();

  /// Replaces the queue while the song plays on, as song [currentIndex] of the new one.
  void updateQueue(String queueJson, int currentIndex) {
    using((arena) {
      _audioUpdateQueue(queueJson.toNativeUtf8(allocator: arena), currentIndex);
    });
  }

  /// 0 off, 1 all, 2 one, as [AudioRepeat].
  void setRepeat(int mode) => _audioSetRepeat(mode);

  /// The player's state as JSON (see AudioSnapshot.fromJson).
  String audioState() => _takeString(_audioState()) ?? '{}';

  // ------------------------------------------------------------ HTTP

  /// Starts a request and returns its id and a future that completes when it finished.
  (int, Future<void>) startRequest({
    required String method,
    required String url,
    required String headersJson,
    required List<int> body,
    required Duration timeout,
  }) {
    final id = _nextRequestId++;
    final done = Completer<void>();
    _pending[id] = done;
    using((arena) {
      final bodyPointer = body.isEmpty
          ? nullptr.cast<Uint8>()
          : arena<Uint8>(body.length);
      if (body.isNotEmpty) bodyPointer.asTypedList(body.length).setAll(0, body);
      _httpStart(
        id,
        method.toNativeUtf8(allocator: arena),
        url.toNativeUtf8(allocator: arena),
        headersJson.toNativeUtf8(allocator: arena),
        bodyPointer,
        body.length,
        timeout.inMilliseconds / 1000,
      );
    });
    return (id, done.future);
  }

  void cancelRequest(int id) {
    _pending.remove(id);
    _httpCancel(id);
  }

  /// The status and headers, or the error, of a finished request, as JSON.
  String? takeHead(int id) => _takeString(_httpTakeHead(id));

  /// The body of a finished request, after which native forgets it.
  List<int> takeBody(int id) => using((arena) {
    final length = arena<Int64>();
    final pointer = _httpTakeBody(id, length);
    if (pointer == nullptr) return const <int>[];
    try {
      return List<int>.of(pointer.asTypedList(length.value));
    } finally {
      _free(pointer.cast());
    }
  });
}
