#include "system_volume.h"

#include <dlfcn.h>
#include <pulse/glib-mainloop.h>
#include <pulse/pulseaudio.h>

#include <cmath>
#include <functional>
#include <string>
#include <vector>

namespace {

// The libpulse callbacks run on the GLib main loop of GTK, the thread Flutter's channels expect, so nothing here locks.
pa_glib_mainloop* mainloop = nullptr;

// libpulse-mainloop-glib is loaded when first needed rather than linked: most desktops have it, but one without it must still start the app, whose speaker then scales its samples. libpulse itself comes with libmpv.
using GlibNew = pa_glib_mainloop* (*)(GMainContext*);
using GlibApi = pa_mainloop_api* (*)(pa_glib_mainloop*);
GlibNew glib_new = nullptr;
GlibApi glib_api = nullptr;

bool load_glib_mainloop() {
  if (glib_new != nullptr) return true;
  void* library = dlopen("libpulse-mainloop-glib.so.0", RTLD_NOW | RTLD_LOCAL);
  if (library == nullptr) return false;
  glib_new = reinterpret_cast<GlibNew>(dlsym(library, "pa_glib_mainloop_new"));
  glib_api =
      reinterpret_cast<GlibApi>(dlsym(library, "pa_glib_mainloop_get_api"));
  if (glib_new == nullptr || glib_api == nullptr) {
    glib_new = nullptr;
    return false;
  }
  return true;
}
pa_context* context = nullptr;
bool ready = false;
// Work that waits for the connection to the sound server; each gets false when it fails.
std::vector<std::function<void(bool)>> waiting;

FlEventChannel* events = nullptr;
bool listening = false;

// The default sink, whichever device it is now.
constexpr const char* kDefaultSink = "@DEFAULT_SINK@";

void run_waiting(bool ok) {
  auto work = std::move(waiting);
  waiting.clear();
  for (auto& w : work) w(ok);
}

void context_state_cb(pa_context* c, void*) {
  switch (pa_context_get_state(c)) {
    case PA_CONTEXT_READY:
      ready = true;
      run_waiting(true);
      break;
    case PA_CONTEXT_FAILED:
    case PA_CONTEXT_TERMINATED:
      // A later call connects again, for example after the sound server restarts.
      ready = false;
      // The context calls this, so it is released once the call returns.
      g_idle_add(
          [](gpointer old) -> gboolean {
            pa_context_unref(static_cast<pa_context*>(old));
            return G_SOURCE_REMOVE;
          },
          c);
      context = nullptr;
      run_waiting(false);
      break;
    default:
      break;
  }
}

// Calls [work] with the connection once it is ready, or with false when the sound server cannot be reached.
void with_context(std::function<void(bool)> work) {
  if (ready && context != nullptr) {
    work(true);
    return;
  }
  waiting.push_back(std::move(work));
  if (context != nullptr) return;
  if (!load_glib_mainloop()) {
    run_waiting(false);
    return;
  }
  if (mainloop == nullptr) mainloop = glib_new(nullptr);
  context = pa_context_new(glib_api(mainloop), "Puffer");
  pa_context_set_state_callback(context, context_state_cb, nullptr);
  if (pa_context_connect(context, nullptr, PA_CONTEXT_NOFLAGS, nullptr) < 0) {
    pa_context_unref(context);
    context = nullptr;
    run_waiting(false);
  }
}

// The volume as a percentage of the normal volume, which is how the volume controls of the desktop show it, and the mute.
FlValue* state_of(const pa_sink_info* info) {
  const double average = pa_cvolume_avg(&info->volume);
  const int64_t percent =
      std::lround(average * 100.0 / static_cast<double>(PA_VOLUME_NORM));
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "volume",
                           fl_value_new_int(percent > 100 ? 100 : percent));
  fl_value_set_string_take(map, "muted", fl_value_new_bool(info->mute != 0));
  return map;
}

// Reads the default sink and hands its info to [done], or null when there is none.
void read_sink(std::function<void(const pa_sink_info*)> done) {
  auto* callback = new std::function<void(const pa_sink_info*)>(std::move(done));
  pa_operation* op = pa_context_get_sink_info_by_name(
      context, kDefaultSink,
      [](pa_context*, const pa_sink_info* info, int eol, void* data) {
        auto* cb = static_cast<std::function<void(const pa_sink_info*)>*>(data);
        // The list ends with eol and no info; an error ends it with a negative eol.
        if (info != nullptr) {
          (*cb)(info);
          *cb = nullptr;
          return;
        }
        if (*cb) (*cb)(nullptr);
        delete cb;
      },
      callback);
  if (op == nullptr) {
    (*callback)(nullptr);
    delete callback;
    return;
  }
  pa_operation_unref(op);
}

void respond_error(FlMethodCall* call, const char* message) {
  fl_method_call_respond_error(call, "unavailable", message, nullptr, nullptr);
}

void respond_state(FlMethodCall* call) {
  read_sink([call](const pa_sink_info* info) {
    if (info == nullptr) {
      respond_error(call, "no default output");
    } else {
      g_autoptr(FlValue) state = state_of(info);
      fl_method_call_respond_success(call, state, nullptr);
    }
    g_object_unref(call);
  });
}

void success_cb(pa_context*, int ok, void* data) {
  auto* call = static_cast<FlMethodCall*>(data);
  if (ok) {
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    respond_error(call, "the sound server refused the change");
  }
  g_object_unref(call);
}

void set_volume(FlMethodCall* call, int64_t percent) {
  read_sink([call, percent](const pa_sink_info* info) {
    if (info == nullptr) {
      respond_error(call, "no default output");
      g_object_unref(call);
      return;
    }
    // Scales every channel alike, so the balance between them stays.
    pa_cvolume volume = info->volume;
    const pa_volume_t target = static_cast<pa_volume_t>(
        std::lround(static_cast<double>(PA_VOLUME_NORM) * percent / 100.0));
    pa_cvolume_scale(&volume, target);
    pa_operation* op = pa_context_set_sink_volume_by_name(
        context, kDefaultSink, &volume, success_cb, call);
    if (op == nullptr) {
      respond_error(call, "the sound server refused the change");
      g_object_unref(call);
      return;
    }
    pa_operation_unref(op);
  });
}

void set_muted(FlMethodCall* call, bool muted) {
  pa_operation* op = pa_context_set_sink_mute_by_name(
      context, kDefaultSink, muted ? 1 : 0, success_cb, call);
  if (op == nullptr) {
    respond_error(call, "the sound server refused the change");
    g_object_unref(call);
    return;
  }
  pa_operation_unref(op);
}

void method_call_cb(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_object_ref(call);
  with_context([call, method = std::string(method), args = args != nullptr
                                                          ? fl_value_ref(args)
                                                          : nullptr](bool ok) {
    if (!ok) {
      respond_error(call, "no PipeWire or PulseAudio server");
      g_object_unref(call);
    } else if (method == "get") {
      respond_state(call);
    } else if (method == "setVolume" && args != nullptr &&
               fl_value_get_type(args) == FL_VALUE_TYPE_INT) {
      int64_t percent = fl_value_get_int(args);
      set_volume(call, percent < 0 ? 0 : (percent > 100 ? 100 : percent));
    } else if (method == "setMuted" && args != nullptr &&
               fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      set_muted(call, fl_value_get_bool(args));
    } else {
      fl_method_call_respond_not_implemented(call, nullptr);
      g_object_unref(call);
    }
    if (args != nullptr) fl_value_unref(args);
  });
}

// Sends the state of the default sink to Dart after a change of a sink or of the default one.
void send_state() {
  read_sink([](const pa_sink_info* info) {
    if (info == nullptr || !listening || events == nullptr) return;
    g_autoptr(FlValue) state = state_of(info);
    fl_event_channel_send(events, state, nullptr, nullptr);
  });
}

void subscribe_cb(pa_context*, pa_subscription_event_type_t type, uint32_t,
                  void*) {
  const auto facility = type & PA_SUBSCRIPTION_EVENT_FACILITY_MASK;
  if (facility == PA_SUBSCRIPTION_EVENT_SINK ||
      facility == PA_SUBSCRIPTION_EVENT_SERVER) {
    send_state();
  }
}

void subscribe(bool on) {
  if (context == nullptr || !ready) return;
  pa_context_set_subscribe_callback(context, on ? subscribe_cb : nullptr,
                                    nullptr);
  pa_operation* op = pa_context_subscribe(
      context,
      on ? static_cast<pa_subscription_mask_t>(PA_SUBSCRIPTION_MASK_SINK |
                                               PA_SUBSCRIPTION_MASK_SERVER)
         : PA_SUBSCRIPTION_MASK_NULL,
      nullptr, nullptr);
  if (op != nullptr) pa_operation_unref(op);
}

FlMethodErrorResponse* listen_cb(FlEventChannel*, FlValue*, gpointer) {
  listening = true;
  with_context([](bool ok) {
    if (ok && listening) subscribe(true);
  });
  return nullptr;
}

FlMethodErrorResponse* cancel_cb(FlEventChannel*, FlValue*, gpointer) {
  listening = false;
  subscribe(false);
  return nullptr;
}

}  // namespace

void system_volume_register(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  // The channels live as long as the app.
  FlMethodChannel* methods = fl_method_channel_new(
      messenger, "puffer/volume", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(methods, method_call_cb, nullptr,
                                            nullptr);
  events = fl_event_channel_new(messenger, "puffer/volume/changes",
                                FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(events, listen_cb, cancel_cb, nullptr,
                                       nullptr);
}
