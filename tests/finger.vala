/*
 * SPDX-FileCopyrightText: 2026 Pascal Garber
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * A finger on the virtual touchscreen of a Mutter that shows nothing. Only for
 * a test that has a Mutter of its own: it touches whatever is on the screen.
 */
public class Contacts.Finger : Object {

  private const string REMOTE_DESKTOP = "org.gnome.Mutter.RemoteDesktop";
  private const string SCREEN_CAST = "org.gnome.Mutter.ScreenCast";

  private DBusConnection bus;
  private string session;
  private string stream;

  public Finger () throws Error {
    this.bus = Bus.get_sync (BusType.SESSION);
    this.session = call (REMOTE_DESKTOP, "/org/gnome/Mutter/RemoteDesktop", REMOTE_DESKTOP,
                         "CreateSession").get_child_value (0).get_string ();
    var id = call (REMOTE_DESKTOP, this.session, "org.freedesktop.DBus.Properties", "Get",
                   new Variant ("(ss)", REMOTE_DESKTOP + ".Session", "SessionId"));
    var options = new VariantDict ();
    options.insert_value ("remote-desktop-session-id", id.get_child_value (0).get_variant ());
    var cast = call (SCREEN_CAST, "/org/gnome/Mutter/ScreenCast", SCREEN_CAST, "CreateSession",
                     new Variant.tuple ({ options.end () })).get_child_value (0).get_string ();
    var monitor = new Variant.tuple ({ new Variant.string ("Meta-0"), new VariantDict ().end () });
    this.stream = call (SCREEN_CAST, cast, SCREEN_CAST + ".Session", "RecordMonitor",
                        monitor).get_child_value (0).get_string ();
    remote ("Start");

    // The seat has a touchscreen after the first touch, beside the monitor,
    // and a keyboard after the first key, which Mutter needs for a popover
    down (-100, -100);
    wait (100);
    up ();
    remote ("NotifyKeyboardKeysym", new Variant ("(ub)", 0xffe1, true));
    remote ("NotifyKeyboardKeysym", new Variant ("(ub)", 0xffe1, false));
    wait (300);
  }

  private Variant call (string name, string path, string iface, string method, Variant? args = null) throws Error {
    return this.bus.call_sync (name, path, iface, method, args, null, DBusCallFlags.NONE, 10000);
  }

  private void remote (string method, Variant? args = null) throws Error {
    call (REMOTE_DESKTOP, this.session, REMOTE_DESKTOP + ".Session", method, args);
  }

  private void down (double x, double y) throws Error {
    remote ("NotifyTouchDown", new Variant ("(sudd)", this.stream, 0, x, y));
  }

  private void move (double x, double y) throws Error {
    remote ("NotifyTouchMotion", new Variant ("(sudd)", this.stream, 0, x, y));
  }

  private void up () throws Error {
    remote ("NotifyTouchUp", new Variant ("(u)", 0));
  }

  private static void wait (uint ms) {
    var done = false;
    Timeout.add_once (ms, () => { done = true; });
    while (!done)
      MainContext.default ().iteration (true);
  }

  public void tap (double x, double y) throws Error {
    down (x, y);
    wait (60);
    up ();
    wait (700);
  }

  public void swipe (double x, double y, double dx) throws Error {
    down (x, y);
    for (int i = 1; i <= 15; i++) {
      wait (12);
      move (x + dx * i / 15, y);
    }
    wait (12);
    up ();
    wait (700);
  }
}
