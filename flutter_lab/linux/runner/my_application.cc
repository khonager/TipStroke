#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <libportal/portal.h>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

void tipstroke_watch_tilt();

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// GDK normalizes hardware pad buttons across tablet vendors. Pen contact,
// pressure and barrel buttons follow Flutter's existing pointer pipeline.
static gboolean pad_event(GtkWidget*, GdkEvent* event, gpointer channel) {
  if (event->type != GDK_PAD_BUTTON_PRESS) return FALSE;
  g_autoptr(FlValue) button = fl_value_new_int(event->pad_button.button);
  fl_basic_message_channel_send(FL_BASIC_MESSAGE_CHANNEL(channel), button,
                                nullptr, nullptr, nullptr);
  return TRUE;
}

static void share_finished(GObject* source, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  if (xdp_portal_compose_email_finish(XDP_PORTAL(source), result, &error) ||
      g_error_matches(error, G_IO_ERROR, G_IO_ERROR_CANCELLED)) {
    g_autoptr(FlValue) sent = fl_value_new_bool(error == nullptr);
    fl_method_call_respond_success(call, sent, nullptr);
  } else {
    fl_method_call_respond_error(call, "share", error->message, nullptr, nullptr);
  }
}

static void stylus_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  GtkWindow* window = GTK_WINDOW(data);
  const char* method = fl_method_call_get_name(call);
  if (g_str_equal(method, "setDrawingFocus")) {
    FlValue* value = fl_method_call_get_args(call);
    const bool focus = fl_value_get_type(value) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(value);
    if (focus && !(gdk_window_get_state(gtk_widget_get_window(GTK_WIDGET(window))) & GDK_WINDOW_STATE_FULLSCREEN)) {
      gtk_window_fullscreen(window);
      g_object_set_data(G_OBJECT(window), "canvas-fullscreen", GINT_TO_POINTER(1));
    } else if (!focus && g_object_get_data(G_OBJECT(window), "canvas-fullscreen")) {
      gtk_window_unfullscreen(window);
      g_object_set_data(G_OBJECT(window), "canvas-fullscreen", nullptr);
    }
  } else if (!g_str_equal(method, "setEditorActive")) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

static void desktop_call(FlMethodChannel*, FlMethodCall* call, gpointer) {
  if (!g_str_equal(fl_method_call_get_name(call), "shareFiles")) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  FlValue* files = fl_method_call_get_args(call);
  std::vector<const gchar*> paths;
  for (size_t i = 0; i < fl_value_get_length(files); ++i) {
    paths.push_back(fl_value_get_string(fl_value_get_list_value(files, i)));
  }
  paths.push_back(nullptr);
  g_autoptr(XdpPortal) portal = xdp_portal_new();
  xdp_portal_compose_email(portal, nullptr, nullptr, nullptr, nullptr, nullptr,
                           nullptr, paths.data(), XDP_EMAIL_FLAG_NONE, nullptr,
                           share_finished, g_object_ref(call));
}

static void drop_files(GtkWidget*, GdkDragContext* drag, gint, gint,
                       GtkSelectionData* data, guint, guint time, gpointer channel) {
  g_auto(GStrv) uris = gtk_selection_data_get_uris(data);
  g_autoptr(FlValue) paths = fl_value_new_list();
  for (int i = 0; uris && uris[i] && i < 64; ++i) {
    g_autofree gchar* path = g_filename_from_uri(uris[i], nullptr, nullptr);
    if (path) fl_value_append_take(paths, fl_value_new_string(path));
  }
  bool ok = fl_value_get_length(paths) > 0;
  fl_method_channel_invoke_method(FL_METHOD_CHANNEL(channel), ok ? "drop" : "failed",
                                  paths, nullptr, nullptr, nullptr);
  gtk_drag_finish(drag, ok, FALSE, time);
}

static void send_file(GtkWidget*, GdkDragContext* drag, GtkSelectionData* data,
                      guint, guint, gpointer) {
  auto uri = static_cast<gchar*>(g_object_get_data(G_OBJECT(drag), "export-uri"));
  gchar* uris[] = {uri, nullptr};
  if (uri) gtk_selection_data_set_uris(data, uris);
}

static void start_drag(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  if (!g_str_equal(fl_method_call_get_name(call), "drag")) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  auto view = GTK_WIDGET(data);
  auto path = fl_value_lookup_string(fl_method_call_get_args(call), "path");
  GtkTargetList* formats = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_uri_targets(formats, 0);
  auto drag = gtk_drag_begin_with_coordinates(view, formats, GDK_ACTION_COPY, 1, nullptr, -1, -1);
  gtk_target_list_unref(formats);
  if (drag) {
    g_object_set_data_full(G_OBJECT(drag), "export-uri",
        g_filename_to_uri(fl_value_get_string(path), nullptr, nullptr), g_free);
    gtk_drag_set_icon_default(drag);
  }
  g_autoptr(FlValue) started = fl_value_new_bool(drag != nullptr);
  fl_method_call_respond_success(call, started, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (GtkWindow* existing = gtk_application_get_active_window(GTK_APPLICATION(application))) {
    gtk_window_present(existing);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);
  gtk_widget_add_events(GTK_WIDGET(window), GDK_TABLET_PAD_MASK);
  tipstroke_watch_tilt();

  gtk_window_set_title(window, "TipStroke");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_autoptr(FlStandardMessageCodec) codec = fl_standard_message_codec_new();
  g_autoptr(FlBasicMessageChannel) pad = fl_basic_message_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dev.tipstroke/pad", FL_MESSAGE_CODEC(codec));
  g_object_set_data_full(G_OBJECT(window), "tipstroke-pad", g_object_ref(pad),
                         g_object_unref);
  g_signal_connect(window, "event", G_CALLBACK(pad_event), pad);

  g_autoptr(FlStandardMethodCodec) methods = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) files = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dev.tipstroke/files", FL_METHOD_CODEC(methods));
  fl_method_channel_set_method_call_handler(files, start_drag, view, nullptr);
  g_object_set_data_full(G_OBJECT(view), "file-channel", g_object_ref(files), g_object_unref);
  gtk_drag_dest_set(GTK_WIDGET(view), GTK_DEST_DEFAULT_ALL, nullptr, 0, GDK_ACTION_COPY);
  gtk_drag_dest_add_uri_targets(GTK_WIDGET(view));
  g_signal_connect(view, "drag-data-received", G_CALLBACK(drop_files), files);
  g_signal_connect(view, "drag-data-get", G_CALLBACK(send_file), nullptr);

  g_autoptr(FlMethodChannel) desktop = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dev.tipstroke/desktop", FL_METHOD_CODEC(methods));
  fl_method_channel_set_method_call_handler(desktop, desktop_call, nullptr, nullptr);
  g_autoptr(FlMethodChannel) stylus = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dev.tipstroke/stylus", FL_METHOD_CODEC(methods));
  fl_method_channel_set_method_call_handler(stylus, stylus_call,
                                            window, nullptr);
  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0), nullptr));
}
