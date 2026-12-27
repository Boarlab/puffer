// The C interface Dart binds over dart:ffi (lib/src/bindings.dart).
//
// One callback wakes Dart: 0 when the player changed, a positive number when the HTTP request with that id finished. It carries no payload, because a NativeCallable.listener runs after the native call returns; Dart reads the state or the response with the synchronous calls below.
#ifndef WATCH_BRIDGE_FFI_H
#define WATCH_BRIDGE_FFI_H

#include <stdint.h>

#define WB_EXPORT __attribute__((visibility("default"))) __attribute__((used))

typedef void (*wb_signal)(int64_t value);

WB_EXPORT void wb_set_callback(wb_signal callback);

// Audio. The queue is a JSON array of {"url", "title", "artist", "album", "duration" (seconds), "artwork" (URL or null)}.
WB_EXPORT void wb_audio_activate(void);
WB_EXPORT void wb_audio_set_queue(const char *queue_json, int32_t start_index);
WB_EXPORT void wb_audio_play(void);
WB_EXPORT void wb_audio_pause(void);
WB_EXPORT void wb_audio_skip_to(int32_t index);
// Replaces the queue while the song plays on, as song current_index of the new queue.
WB_EXPORT void wb_audio_update_queue(const char *queue_json, int32_t current_index);
// 0 off, 1 all, 2 one.
WB_EXPORT void wb_audio_set_repeat(int32_t mode);
WB_EXPORT void wb_audio_stop(void);
// A JSON snapshot of the player; free it with wb_free.
WB_EXPORT char *wb_audio_state(void);

// HTTP through URLSession. headers_json is an object of strings.
WB_EXPORT void wb_http_start(int64_t id, const char *method, const char *url, const char *headers_json, const uint8_t *body, int64_t body_length, double timeout_seconds);
WB_EXPORT void wb_http_cancel(int64_t id);
// {"status", "headers"} or {"error"} once the request finished, NULL before; free it with wb_free.
WB_EXPORT char *wb_http_take_head(int64_t id);
// The body of a finished request, which it then forgets; free it with wb_free.
WB_EXPORT uint8_t *wb_http_take_body(int64_t id, int64_t *length);

WB_EXPORT void wb_free(void *pointer);

#endif
