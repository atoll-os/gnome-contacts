/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;
using Contacts.Fakes;

// What a row of the contact list costs when it scrolls by, counted in calls and
// not in time, and whose picture an avatar shows.

void main (string[] args) {
  Test.init (ref args);
  Log.set_writer_func (Contacts.Fakes.write_log);
  if (!Gtk.init_check ()) {
    print ("1..0 # SKIP No display\n");
    return;
  }
  Adw.init ();

  // An app that opens the URIs, in the XDG_DATA_HOME of this test
  try {
    var app = AppInfo.create_from_commandline ("true", "Fake", AppInfoCreateFlags.SUPPORTS_URIS);
    foreach (unowned var scheme in new string[] { "tel", "sms", "mailto" })
      app.set_as_default_for_type ("x-scheme-handler/" + scheme);
  } catch (Error e) {
    error ("Couldn't register an app: %s", e.message);
  }

  Test.add_func ("/scroll/calls", Contacts.ScrollTests.calls);
  Test.add_func ("/scroll/pictures-once", Contacts.ScrollTests.pictures_once);
  Test.add_func ("/avatar/sharp", Contacts.ScrollTests.sharp);
  Test.add_func ("/avatar/not-of-somebody-else", Contacts.ScrollTests.not_of_somebody_else);
  Test.add_func ("/avatar/out-of-sight", Contacts.ScrollTests.out_of_sight);
  Test.add_func ("/cache/changed-file", Contacts.ScrollTests.changed_file);
  Test.add_func ("/cache/limit", Contacts.ScrollTests.limit);
  Test.run ();
}

namespace Contacts.ScrollTests {

  // See calls.c
  [CCode (cname = "calls_find_app", cheader_filename = "calls.h")]
  private extern uint calls_find_app;
  [CCode (cname = "calls_popover", cheader_filename = "calls.h")]
  private extern uint calls_popover;
  [CCode (cname = "calls_name", cheader_filename = "calls.h")]
  private extern uint calls_name;
  [CCode (cname = "calls_decode", cheader_filename = "calls.h")]
  private extern uint calls_decode;

  private uint8[] make_png (int width, int height, uint32 left, uint32 right) {
    var pixels = new uint32[width * height];
    for (int i = 0; i < pixels.length; i++)
      pixels[i] = (i % width < width / 2)? left : right;
    unowned var data = (uint8[]) pixels;
    data.length = pixels.length * 4;
    var texture = new Gdk.MemoryTexture (width, height, Gdk.MemoryFormat.R8G8B8A8, new Bytes (data), width * 4);
    return texture.save_to_png_bytes ().get_data ();
  }

  // A picture that arrives when the test wants it to
  private class FakeIcon : Object, Icon, LoadableIcon {
    public uint n_loads = 0;
    public bool is_held = false;
    private uint8[] png;
    private SourceFunc? callback = null;

    public FakeIcon (uint32 color) {
      this.png = make_png (96, 96, color, color);
    }

    public uint hash () {
      return direct_hash (this);
    }

    public bool equal (Icon? other) {
      return this == other;
    }

    public Variant? serialize () {
      return null;
    }

    public InputStream load (int size, out string? type, Cancellable? cancellable = null) throws Error {
      type = null;
      this.n_loads++;
      return new MemoryInputStream.from_data (this.png);
    }

    public async InputStream load_async (int size, Cancellable? cancellable, out string? type) throws Error {
      type = null;
      this.n_loads++;
      if (this.is_held) {
        this.callback = load_async.callback;
        yield;
      }
      return new MemoryInputStream.from_data (this.png);
    }

    public void release () {
      this.is_held = false;
      if (this.callback != null)
        this.callback ();
      this.callback = null;
    }
  }

  private Gdk.Paintable? get_picture (Avatar avatar) {
    return ((Adw.Avatar) avatar.child).custom_image;
  }

  private bool wait_for_picture (Avatar avatar) {
    for (int i = 0; i < 200 && get_picture (avatar) == null; i++)
      wait (50);
    return get_picture (avatar) != null;
  }

  // GTK keeps the rows around those in sight, up to 200 of them. With fewer
  // contacts no row ever goes from one to another.
  private const int N_CONTACTS = 500;

  private Gtk.Window present_list (GenericArray<FakeIcon> icons, out Gtk.Adjustment position) {
    var contacts = new Contacts.Store (new GLib.Settings ("org.gnome.Contacts"), new SimpleQuery ("", {}));
    var changes = new Gee.HashMultiMap<Individual?, Individual?> ();
    for (int i = 0; i < N_CONTACTS; i++) {
      FakeIcon? icon = null;
      if (i % 10 == 0) {
        icon = new FakeIcon ((uint32) (0xff000000u + (uint) i * 1000));
        icons.add (icon);
      }
      changes.set (null, create_individual ("+49 30 23125 %03d".printf (i), "Test %03d".printf (i), icon));
    }
    contacts.aggregator.individuals_changed_detailed (changes);

    var list = new ContactList (contacts, new ContactSelectionModel (contacts.individuals));
    list.set_data ("contacts", contacts);
    var window = new Gtk.Window ();
    window.set_default_size (360, 600);
    window.child = list;
    window.present ();
    wait (500);
    position = find_child<Gtk.ScrolledWindow> (list).vadjustment;
    assert_cmpfloat (position.upper, CompareOperator.GT, N_CONTACTS * 48);
    return window;
  }

  // Down to the end and back, page by page
  private void scroll_through (Gtk.Adjustment position) {
    var end = position.upper - position.page_size;
    for (var value = 0.0; value < 2 * end; value += position.page_size) {
      position.value = (value < end)? value : 2 * end - value;
      wait (30);
    }
    position.value = 0;
    wait (30);
  }

  private void calls () {
    Gtk.Adjustment position;
    var window = present_list (new GenericArray<FakeIcon> (), out position);
    // The rows themselves are made once, and more than are seen at first
    scroll_through (position);

    calls_find_app = calls_popover = calls_name = 0;
    scroll_through (position);
    // The rows did go from one contact to another
    assert_cmpuint (calls_name, CompareOperator.GT, 500);
    // Not none: the apps this test has registered may be noticed only now
    assert_cmpuint (calls_find_app, CompareOperator.LT, 100);
    // The list may still make a few new rows
    assert_cmpuint (calls_popover, CompareOperator.LT, 30);

    window.destroy ();
  }

  private uint count_missing (GenericArray<FakeIcon> icons) {
    uint n_missing = 0;
    foreach (unowned var icon in icons) {
      if (icon.n_loads == 0)
        n_missing++;
    }
    return n_missing;
  }

  private void pictures_once () {
    Gtk.Adjustment position;
    var icons = new GenericArray<FakeIcon> ();
    var window = present_list (icons, out position);

    // On a busy computer a picture may not get its turn before its row is gone
    for (int i = 0; i < 20 && count_missing (icons) > 0; i++) {
      scroll_through (position);
      wait (500);
    }
    foreach (unowned var icon in icons)
      assert_cmpuint (icon.n_loads, CompareOperator.EQ, 1);

    calls_decode = 0;
    scroll_through (position);
    wait (300);
    foreach (unowned var icon in icons)
      assert_cmpuint (icon.n_loads, CompareOperator.EQ, 1);
    assert_cmpuint (calls_decode, CompareOperator.EQ, 0);

    window.destroy ();
  }

  // One pixel of the picture for each of the screen. See meson.build, this
  // also runs with two for each unit.
  private void sharp () {
    var avatar = new Avatar (48, create_individual (null, "Test", new FakeIcon (0xff112233u)));
    var window = new Gtk.Window ();
    window.child = avatar;
    window.present ();
    assert_true (wait_for_picture (avatar));
    unowned var scale = Environment.get_variable ("GDK_SCALE");
    if (scale != null)
      assert_cmpint (avatar.scale_factor, CompareOperator.EQ, int.parse (scale));
    // The window may have a scale only once it is there
    wait (300);
    assert_cmpint (get_picture (avatar).get_intrinsic_width (), CompareOperator.EQ, 48 * avatar.scale_factor);
    assert_cmpint (get_picture (avatar).get_intrinsic_height (), CompareOperator.EQ, 48 * avatar.scale_factor);
    window.destroy ();
  }

  // A row of the list goes from one contact to the next while pictures load
  private void not_of_somebody_else () {
    var first_icon = new FakeIcon (0xff0000ffu);
    var second_icon = new FakeIcon (0xff00ff00u);
    var first = create_individual (null, "First Test", first_icon);
    var second = create_individual (null, "Second Test", second_icon);
    var without = create_individual (null, "Third Test");
    var avatar = new Avatar (48);

    // The slow one arrives when there is somebody without a picture, or nobody
    foreach (var next in new Individual?[] { without, null }) {
      first_icon = new FakeIcon (0xff0000ffu);
      first = create_individual (null, "First Test", first_icon);
      first_icon.is_held = true;
      avatar.individual = first;
      wait (50);
      assert_cmpuint (first_icon.n_loads, CompareOperator.EQ, 1);
      avatar.individual = next;
      first_icon.release ();
      wait (1500);
      assert_null (get_picture (avatar));
    }

    // It arrives after the one of the next contact
    first_icon = new FakeIcon (0xff0000ffu);
    first = create_individual (null, "First Test", first_icon);
    first_icon.is_held = true;
    avatar.individual = first;
    wait (50);
    avatar.individual = second;
    assert_true (wait_for_picture (avatar));
    var picture = get_picture (avatar);
    first_icon.release ();
    wait (1500);
    assert_true (get_picture (avatar) == picture);

    // Until its own arrives, there is none and not the last one
    var third_icon = new FakeIcon (0xffff0000u);
    var third = create_individual (null, "Fourth Test", third_icon);
    third_icon.is_held = true;
    avatar.individual = third;
    assert_null (get_picture (avatar));
    third_icon.release ();
    assert_true (wait_for_picture (avatar));
  }

  // Who has left before the picture's turn came is not read at all
  private void out_of_sight () {
    var icons = new GenericArray<FakeIcon> ();
    var avatars = new GenericArray<Avatar> ();
    var individuals = new GenericArray<Individual> ();
    for (int i = 0; i < 20; i++) {
      var icon = new FakeIcon ((uint32) (0xff000000u + (uint) i));
      icon.is_held = true;
      icons.add (icon);
      individuals.add (create_individual (null, "Test %d".printf (i), icon));
      avatars.add (new Avatar (48, individuals[i]));
    }
    wait (50);

    uint n_loads = 0;
    foreach (unowned var icon in icons)
      n_loads += icon.n_loads;
    assert_cmpuint (n_loads, CompareOperator.GT, 0);
    assert_cmpuint (n_loads, CompareOperator.LT, 6);

    // All but the last one leave
    for (int i = 0; i < 19; i++)
      avatars[i].individual = null;
    foreach (unowned var icon in icons)
      icon.release ();
    assert_true (wait_for_picture (avatars[19]));

    uint n_loads_after = 0;
    foreach (unowned var icon in icons)
      n_loads_after += icon.n_loads;
    assert_cmpuint (n_loads_after, CompareOperator.EQ, n_loads + 1);
  }

  private Gdk.Texture load (AvatarCache cache, LoadableIcon icon, int pixels) {
    Gdk.Texture? texture = null;
    cache.load.begin (icon, pixels, new Cancellable (), (obj, result) => {
      try {
        texture = cache.load.end (result);
      } catch (Error e) {
        error ("Couldn't read the picture: %s", e.message);
      }
    });
    while (texture == null)
      MainContext.default ().iteration (true);
    return texture;
  }

  private uint32 get_pixel (Gdk.Texture texture, int x, int y) {
    var pixels = new uint32[texture.width * texture.height];
    unowned var data = (uchar[]) pixels;
    texture.download (data, texture.width * 4);
    return pixels[y * texture.width + x];
  }

  // The address book writes a new picture under the name of the old one
  private void changed_file () {
    var cache = new AvatarCache ();
    try {
      var dir = File.new_for_path (DirUtils.make_tmp ("contacts-XXXXXX"));
      var file = dir.get_child ("photo");
      // Wide: what is seen is the square in the middle, blue and green
      file.replace_contents (make_png (400, 200, 0xffff0000u, 0xff00ff00u), null, false, 0, null);
      var icon = new FileIcon (file);
      assert_null (cache.look_up (icon, 48));

      var texture = load (cache, icon, 48);
      assert_cmpint (texture.width, CompareOperator.EQ, 48);
      assert_cmpint (texture.height, CompareOperator.EQ, 48);
      assert_cmphex (get_pixel (texture, 5, 5), CompareOperator.EQ, 0xff0000ffu);
      assert_cmphex (get_pixel (texture, 42, 42), CompareOperator.EQ, 0xff00ff00u);
      assert_true (cache.look_up (icon, 48) == texture);
      assert_true (cache.look_up (new FileIcon (file), 48) == texture);
      assert_null (cache.look_up (icon, 96));

      file.replace_contents (make_png (100, 100, 0xff0000ffu, 0xff0000ffu), null, false, 0, null);
      assert_null (cache.look_up (icon, 48));
      assert_cmphex (get_pixel (load (cache, icon, 48), 5, 5), CompareOperator.EQ, 0xffff0000u);
      assert_cmpuint ((uint) cache.bytes, CompareOperator.EQ, 48 * 48 * 4);

      file.delete ();
      dir.delete ();
    } catch (Error e) {
      error ("Couldn't write the picture: %s", e.message);
    }
  }

  private void limit () {
    var cache = new AvatarCache (3 * 48 * 48 * 4);
    var icons = new FakeIcon[5];
    for (int i = 0; i < icons.length; i++) {
      icons[i] = new FakeIcon ((uint32) (0xff000000u + (uint) i));
      load (cache, icons[i], 48);
      assert_cmpuint ((uint) cache.bytes, CompareOperator.EQ, uint.min (i + 1, 3) * 48 * 48 * 4);
      // The first one is in use all the time
      assert_nonnull (cache.look_up (icons[0], 48));
    }
    assert_null (cache.look_up (icons[1], 48));
    assert_null (cache.look_up (icons[2], 48));
    assert_nonnull (cache.look_up (icons[3], 48));
    assert_nonnull (cache.look_up (icons[4], 48));
  }
}
