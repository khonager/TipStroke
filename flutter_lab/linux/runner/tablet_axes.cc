#include <gtk/gtk.h>
#include <atomic>
#include <cmath>
#include <cstdint>

// The Linux embedder carries GDK pressure and buttons but omits X/Y tilt.
// Match its pointer timestamps without queuing a second pointer stream.
static std::atomic<uint64_t> samples[256]{};

static gboolean capture(GSignalInvocationHint*, guint n, const GValue* args,
                        gpointer) {
  if (n < 2) return TRUE;
  auto* event = static_cast<GdkEvent*>(g_value_get_boxed(&args[1]));
  if (!event || (event->type != GDK_MOTION_NOTIFY &&
                 event->type != GDK_BUTTON_PRESS)) return TRUE;
  auto* device = gdk_event_get_source_device(event);
  if (!device) return TRUE;
  const auto source = gdk_device_get_source(device);
  if (source != GDK_SOURCE_PEN && source != GDK_SOURCE_ERASER) return TRUE;
  gdouble x, y;
  if (!gdk_event_get_axis(event, GDK_AXIS_XTILT, &x) ||
      !gdk_event_get_axis(event, GDK_AXIS_YTILT, &y)) return TRUE;
  const auto encode = [](double axis) -> uint32_t {
    return static_cast<uint32_t>(std::lround((CLAMP(axis, -1.0, 1.0) + 1) * 32767));
  };
  // Match the low 32 bits even on embedders that wrap the conversion to µs.
  const uint32_t time = gdk_event_get_time(event) * 1000u;
  const uint32_t axes = (encode(x) << 16) | encode(y);
  samples[(time / 1000) % 256].store((uint64_t{time} << 32) | axes);
  return TRUE;
}

void tipstroke_watch_tilt() {
  g_signal_add_emission_hook(g_signal_lookup("event", GTK_TYPE_WIDGET), 0,
                             capture, nullptr, nullptr);
}

extern "C" G_MODULE_EXPORT int64_t tipstroke_tablet_axes(uint32_t time) {
  const uint64_t value = samples[(time / 1000) % 256].load();
  return (value != 0 && (value >> 32) == time)
             ? static_cast<int64_t>(static_cast<uint32_t>(value)) : -1;
}
