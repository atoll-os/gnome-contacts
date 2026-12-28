/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Loaded into an unchanged GTK 4 app with LD_PRELOAD. It times what the app does in the "bind" and
 * "unbind" of its lists, scrolls the longest list by itself, and prints how long the frames took.
 * With SCROLL_PROBE=seed it instead fills an empty address book with invented contacts, and quits.
 *
 * It prints numbers only, never anything out of the list.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <linux/perf_event.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <gtk/gtk.h>

#define MAX_SAMPLES 60000

typedef struct {
  double *v;
  guint   n;
} Samples;

enum { ROW_BIND_WORK, ROW_UNBIND_WORK, FRAME_WORK, ROW_BIND, ROW_UNBIND, HEADER_BIND, HEADER_UNBIND, FRAME_LIST, FRAME_ALL, FRAME_CPU, INTERVAL, N_SERIES };

static const char *const series_names[N_SERIES] = { "row bind, k-instr", "row unbind, k-instr", "until paint, k-instr",
                                                    "row bind",        "row unbind", "header bind",
                                                    "header unbind",   "frame until paint",
                                                    "frame, whole",    "frame, cpu", "frame interval" };

static Samples series[N_SERIES];
static guint   n_apps, n_pictures;
static gboolean measuring;

/* How many instructions the main thread has run, which does not depend on what else the computer does or how
 * fast its clock runs. Without permission for it these lines are left out. */
static double
k_instructions (void)
{
  static int fd = -2;
  guint64    count = 0;

  if (fd == -2) {
    struct perf_event_attr attr = { .type = PERF_TYPE_HARDWARE, .size = sizeof attr,
                                    .config = PERF_COUNT_HW_INSTRUCTIONS, .exclude_kernel = 1, .exclude_hv = 1 };
    fd = syscall (SYS_perf_event_open, &attr, 0, -1, -1, 0);
  }
  if (fd < 0 || read (fd, &count, sizeof count) != sizeof count)
    return -1;
  return count / 1e3;
}

static double
now_ms (clockid_t clock)
{
  struct timespec t;

  clock_gettime (clock, &t);
  return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static void
add (int which, double value)
{
  Samples *s = &series[which];

  if (!s->v)
    s->v = malloc (MAX_SAMPLES * sizeof (double));
  if (measuring && s->n < MAX_SAMPLES)
    s->v[s->n++] = value;
}

/* ---- the handlers of the lists ---- */

static double handler_start, handler_work;

static void
before_cb (void)
{
  handler_work = k_instructions ();
  handler_start = now_ms (CLOCK_THREAD_CPUTIME_ID);
}

static void
after_cb (GtkSignalListItemFactory *factory G_GNUC_UNUSED, GObject *item, gpointer is_bind)
{
  double took = now_ms (CLOCK_THREAD_CPUTIME_ID) - handler_start;
  double work = k_instructions () - handler_work;

  if (GTK_IS_LIST_ITEM (item) && handler_work >= 0)
    add (is_bind ? ROW_BIND_WORK : ROW_UNBIND_WORK, work);
  if (GTK_IS_LIST_ITEM (item))
    add (is_bind ? ROW_BIND : ROW_UNBIND, took);
  else
    add (is_bind ? HEADER_BIND : HEADER_UNBIND, took);
}

static gulong (*real_connect_data) (gpointer, const char *, GCallback, gpointer, GClosureNotify, GConnectFlags);
static gulong (*real_connect_object) (gpointer, const char *, GCallback, gpointer, GConnectFlags);

static gboolean
is_list_signal (gpointer instance, const char *name)
{
  return name && (!strcmp (name, "bind") || !strcmp (name, "unbind")) && GTK_IS_SIGNAL_LIST_ITEM_FACTORY (instance);
}

static void
surround (gpointer instance, const char *name, gboolean before)
{
  if (!real_connect_data)
    real_connect_data = dlsym (RTLD_NEXT, "g_signal_connect_data");
  real_connect_data (instance, name, before ? G_CALLBACK (before_cb) : G_CALLBACK (after_cb),
                     GINT_TO_POINTER (!strcmp (name, "bind")), NULL, 0);
}

gulong
g_signal_connect_data (gpointer instance, const char *name, GCallback cb, gpointer data, GClosureNotify destroy,
                       GConnectFlags flags)
{
  gboolean ours = is_list_signal (instance, name);
  gulong   id;

  if (!real_connect_data)
    real_connect_data = dlsym (RTLD_NEXT, "g_signal_connect_data");
  if (ours)
    surround (instance, name, TRUE);
  id = real_connect_data (instance, name, cb, data, destroy, flags);
  if (ours)
    surround (instance, name, FALSE);
  return id;
}

gulong
g_signal_connect_object (gpointer instance, const char *name, GCallback cb, gpointer object, GConnectFlags flags)
{
  gboolean ours = is_list_signal (instance, name);
  gulong   id;

  if (!real_connect_object)
    real_connect_object = dlsym (RTLD_NEXT, "g_signal_connect_object");
  if (ours)
    surround (instance, name, TRUE);
  id = real_connect_object (instance, name, cb, object, flags);
  if (ours)
    surround (instance, name, FALSE);
  return id;
}

/* ---- calls that ask the disk or another process ---- */

GAppInfo *
g_app_info_get_default_for_uri_scheme (const char *scheme)
{
  static GAppInfo *(*real) (const char *);

  if (!real)
    real = dlsym (RTLD_NEXT, "g_app_info_get_default_for_uri_scheme");
  if (measuring)
    n_apps++;
  return real (scheme);
}

gpointer
gly_loader_new_for_stream (GInputStream *stream)
{
  static gpointer (*real) (GInputStream *);

  if (!real)
    real = dlsym (RTLD_NEXT, "gly_loader_new_for_stream");
  if (measuring)
    n_pictures++;
  return real (stream);
}

gpointer
gly_loader_new (GFile *file)
{
  static gpointer (*real) (GFile *);

  if (!real)
    real = dlsym (RTLD_NEXT, "gly_loader_new");
  if (measuring)
    n_pictures++;
  return real (file);
}

/* ---- frames ---- */

static double frame_work, frame_start, frame_cpu_start, last_start;
static gboolean frame_open;

static void
before_paint_cb (void)
{
  frame_start = now_ms (CLOCK_MONOTONIC);
  frame_cpu_start = now_ms (CLOCK_THREAD_CPUTIME_ID);
  frame_work = k_instructions ();
  frame_open = TRUE;
  if (last_start > 0)
    add (INTERVAL, frame_start - last_start);
  last_start = frame_start;
}

static void
paint_cb (void)
{
  if (frame_open && frame_work >= 0)
    add (FRAME_WORK, k_instructions () - frame_work);
  if (frame_open)
    add (FRAME_LIST, now_ms (CLOCK_THREAD_CPUTIME_ID) - frame_cpu_start);
}

static void
after_paint_cb (void)
{
  if (!frame_open)
    return;
  frame_open = FALSE;
  add (FRAME_ALL, now_ms (CLOCK_MONOTONIC) - frame_start);
  add (FRAME_CPU, now_ms (CLOCK_THREAD_CPUTIME_ID) - frame_cpu_start);
}

/* ---- the report ---- */

static int
compare (const void *a, const void *b)
{
  double x = *(const double *) a, y = *(const double *) b;

  return (x > y) - (x < y);
}

static void
report (const char *title, double refresh)
{
  printf ("\n%s\n%-22s %6s %8s %8s %8s %8s\n", title, "ms", "count", "mean", "median", "p95", "max");
  for (int i = 0; i < N_SERIES; i++) {
    Samples *s = &series[i];
    double   sum = 0;

    if (s->n == 0)
      continue;
    qsort (s->v, s->n, sizeof (double), compare);
    for (guint k = 0; k < s->n; k++)
      sum += s->v[k];
    printf ("%-22s %6u %8.3f %8.3f %8.3f %8.3f\n", series_names[i], s->n, sum / s->n, s->v[s->n / 2],
            s->v[(guint) (s->n * 0.95)], s->v[s->n - 1]);
  }

  {
    Samples *s = &series[INTERVAL];
    guint    late = 0;

    for (guint k = 0; k < s->n; k++)
      late += s->v[k] > refresh * 1.5;
    printf ("late frames: %u of %u (over %.1f ms)\n", late, s->n, refresh * 1.5);
  }
  printf ("default apps asked for: %u, pictures decoded: %u\n", n_apps, n_pictures);
  fflush (stdout);

  for (int i = 0; i < N_SERIES; i++)
    series[i].n = 0;
  n_apps = n_pictures = 0;
}

/* ---- scrolling ---- */

typedef struct {
  const char *title;
  double      speed;    /* px per second */
  double      friction; /* 0: steady */
  double      seconds;
  int         times;
} Leg;

static const Leg legs[] = {
  { "slowly down, 400 px/s", 400, 0, 6, 1 },
  { "flung down, 5 times 6000 px/s", 6000, 3, 1.4, 5 },
  { "flung back up, the same rows", -6000, 3, 1.4, 5 },
};

static GtkWidget     *list;
static guint          leg, turn;
static double         turn_start, turn_from, refresh = 1000.0 / 60;
static guint          last_n;
static int            quiet;

static void
find_list (GtkWidget *widget, guint *most)
{
  if (GTK_IS_LIST_VIEW (widget) && gtk_widget_get_mapped (widget)) {
    GtkSelectionModel *model = gtk_list_view_get_model (GTK_LIST_VIEW (widget));
    guint              n = model ? g_list_model_get_n_items (G_LIST_MODEL (model)) : 0;

    if (n > *most) {
      *most = n;
      list = widget;
    }
  }
  for (GtkWidget *c = gtk_widget_get_first_child (widget); c; c = gtk_widget_get_next_sibling (c))
    find_list (c, most);
}

static gboolean
next_leg_cb (gpointer data G_GNUC_UNUSED);

static gboolean
tick_cb (GtkWidget *widget, GdkFrameClock *clock, gpointer data G_GNUC_UNUSED)
{
  GtkAdjustment *adj = gtk_scrollable_get_vadjustment (GTK_SCROLLABLE (list));
  const Leg     *l = &legs[leg];
  double         now = gdk_frame_clock_get_frame_time (clock) / 1e6, t;

  if (turn_start == 0) {
    turn_start = now;
    turn_from = gtk_adjustment_get_value (adj);
  }
  t = MIN (now - turn_start, l->seconds);
  gtk_adjustment_set_value (adj, turn_from + (l->friction > 0 ? l->speed / l->friction * (1 - exp (-l->friction * t))
                                                              : l->speed * t));
  gtk_widget_queue_draw (widget);

  if (now - turn_start < l->seconds)
    return G_SOURCE_CONTINUE;

  turn_start = 0;
  if (++turn < (guint) l->times)
    return G_SOURCE_CONTINUE;

  measuring = FALSE;
  report (l->title, refresh);
  turn = 0;
  last_start = 0;
  leg++;
  g_timeout_add (700, next_leg_cb, NULL);
  return G_SOURCE_REMOVE;
}

static gboolean
next_leg_cb (gpointer data G_GNUC_UNUSED)
{
  if (leg == G_N_ELEMENTS (legs)) {
    printf ("\nDONE\n");
    fflush (stdout);
    _exit (0);
  }
  last_start = 0;
  measuring = TRUE;
  gtk_widget_add_tick_callback (list, tick_cb, NULL, NULL);
  return G_SOURCE_REMOVE;
}

static gboolean
wait_cb (gpointer data G_GNUC_UNUSED)
{
  GListModel      *tops = gtk_window_get_toplevels ();
  guint            most = 40;
  GdkFrameClock   *clock;
  GdkMonitor      *monitor;
  GdkSurface      *surface;

  list = NULL;
  for (guint i = 0; i < g_list_model_get_n_items (tops); i++) {
    g_autoptr (GtkWidget) top = g_list_model_get_item (tops, i);
    find_list (top, &most);
  }
  if (!list)
    return G_SOURCE_CONTINUE;
  /* The contacts trickle in: wait for two quiet seconds */
  if (most != last_n) {
    last_n = most;
    quiet = 0;
    return G_SOURCE_CONTINUE;
  }
  if (++quiet < 8)
    return G_SOURCE_CONTINUE;

  clock = gtk_widget_get_frame_clock (list);
  g_signal_connect (clock, "before-paint", G_CALLBACK (before_paint_cb), NULL);
  g_signal_connect (clock, "paint", G_CALLBACK (paint_cb), NULL);
  g_signal_connect (clock, "after-paint", G_CALLBACK (after_paint_cb), NULL);
  surface = gtk_native_get_surface (gtk_widget_get_native (list));
  monitor = gdk_display_get_monitor_at_surface (gdk_surface_get_display (surface), surface);
  if (monitor && gdk_monitor_get_refresh_rate (monitor) > 0)
    refresh = 1e6 / gdk_monitor_get_refresh_rate (monitor);

  printf ("GTK %u.%u.%u, %s, %s, %dx%d at %g, %.1f Hz, %u entries\n", gtk_get_major_version (),
          gtk_get_minor_version (), gtk_get_micro_version (), G_OBJECT_TYPE_NAME (gdk_surface_get_display (surface)),
          G_OBJECT_TYPE_NAME (gtk_native_get_renderer (gtk_widget_get_native (list))),
          gtk_widget_get_width (GTK_WIDGET (gtk_widget_get_root (list))),
          gtk_widget_get_height (GTK_WIDGET (gtk_widget_get_root (list))), gdk_surface_get_scale (surface),
          1000 / refresh, most);
  next_leg_cb (NULL);
  return G_SOURCE_REMOVE;
}

/* ---- an address book of invented people ---- */

#define SYM(type, name, args) type (*name) args = (type (*) args) dlsym (RTLD_DEFAULT, #name); g_assert (name)

static char *
make_picture (guint seed)
{
  const int        size = 400;
  g_autofree guchar *pixels = g_malloc (size * size * 3);
  g_autoptr (GBytes) bytes = NULL;
  g_autoptr (GdkTexture) texture = NULL;
  g_autoptr (GBytes) png = NULL;

  for (int y = 0; y < size; y++)
    for (int x = 0; x < size; x++) {
      guchar *p = pixels + (y * size + x) * 3;
      p[0] = (x * (seed % 5 + 1) / 4 + seed * 37) & 0xff;
      p[1] = (y * (seed % 3 + 1) / 3 + seed * 91) & 0xff;
      p[2] = ((x ^ y) + seed * 13) & 0xff;
    }
  bytes = g_bytes_new (pixels, size * size * 3);
  texture = gdk_memory_texture_new (size, size, GDK_MEMORY_R8G8B8, bytes, size * 3);
  png = gdk_texture_save_to_png_bytes (texture);
  return g_base64_encode (g_bytes_get_data (png, NULL), g_bytes_get_size (png));
}

static void
seed (void)
{
  static const char *const given[] = { "Ada", "Bruno", "Clara", "Dario", "Edda", "Falk", "Greta", "Hanno", "Ida",
                                       "Jonte", "Kira", "Lars", "Mona", "Nils", "Olga", "Piet", "Quinn", "Rosa",
                                       "Sven", "Tilda", "Udo", "Vera", "Wim", "Xenia", "Yara" };
  static const char *const family[] = { "Adler", "Birke", "Conrad", "Dorn", "Eiche", "Farn", "Ginster", "Hasel",
                                        "Iltis", "Jasmin", "Kiefer", "Linde", "Moos", "Nessel", "Otter", "Pappel",
                                        "Quitte", "Reiher", "Salbei", "Tanne" };
  g_autoptr (GError) error = NULL;
  g_autoptr (GPtrArray) contacts = g_ptr_array_new ();
  gpointer registry, source, client;
  GSList  *list_ = NULL;

  SYM (gpointer, e_source_registry_new_sync, (GCancellable *, GError **));
  SYM (gpointer, e_source_registry_ref_builtin_address_book, (gpointer));
  SYM (gpointer, e_book_client_connect_sync, (gpointer, guint32, GCancellable *, GError **));
  SYM (gpointer, e_contact_new_from_vcard, (const char *));
  SYM (gboolean, e_book_client_add_contacts_sync, (gpointer, GSList *, guint32, GSList **, GCancellable *, GError **));

  registry = e_source_registry_new_sync (NULL, &error);
  if (!registry)
    g_error ("No registry: %s", error->message);
  source = e_source_registry_ref_builtin_address_book (registry);
  client = e_book_client_connect_sync (source, 10, NULL, &error);
  if (!client)
    g_error ("No address book: %s", error->message);

  for (int i = 0; i < 500; i++) {
    g_autoptr (GString) card = g_string_new ("BEGIN:VCARD\r\nVERSION:3.0\r\n");
    const char *a = given[i % 25], *b = family[i / 25];

    g_string_append_printf (card, "UID:scroll-%d\r\nFN:%s %s\r\nN:%s;%s;;;\r\n", i, a, b, b, a);
    /* 555-01xx is kept free for made-up numbers */
    for (int k = 0; k < i % 4; k++)
      g_string_append_printf (card, "TEL;TYPE=%s:+1 %d 555 01%02d\r\n", k == 0 ? "CELL" : k == 1 ? "HOME" : "WORK",
                              201 + i, k);
    if (i % 3 == 0)
      g_string_append_printf (card, "EMAIL:scroll%d@example.org\r\n", i);
    if (i % 3 == 1) {
      /* Files of their own in the end, but a phone needs its time to make each */
      static char *pictures[12];
      int          which = i / 3 % 12;

      if (!pictures[which])
        pictures[which] = make_picture (which);
      g_string_append_printf (card, "PHOTO;ENCODING=b;TYPE=PNG:%s\r\n", pictures[which]);
    }
    g_string_append (card, "END:VCARD\r\n");
    list_ = g_slist_prepend (list_, e_contact_new_from_vcard (card->str));
  }
  if (!e_book_client_add_contacts_sync (client, list_, 0, NULL, NULL, &error))
    g_error ("Not added: %s", error->message);
  printf ("500 invented contacts\n");
}


int
g_application_run (GApplication *app, int argc, char **argv)
{
  static int (*real) (GApplication *, int, char **);
  const char *mode = g_getenv ("SCROLL_PROBE"), *dir = g_getenv ("SCROLL_PROBE_DIR");

  if (!real)
    real = dlsym (RTLD_NEXT, "g_application_run");

  /* Only ever in the throw-away folder: nobody's own contacts */
  if (mode && (!dir || !*dir || !g_str_has_prefix (g_get_user_data_dir (), dir))) {
    fprintf (stderr, "scroll-probe: not in its own folder, stopping\n");
    _exit (2);
  }
  if (g_strcmp0 (mode, "seed") == 0) {
    seed ();
    fflush (stdout);
    _exit (0);
  }
  if (g_strcmp0 (mode, "scroll") == 0)
    g_timeout_add (250, wait_cb, NULL);
  return real (app, argc, argv);
}
