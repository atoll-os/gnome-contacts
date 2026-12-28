/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// What a swipe and the menu of a row in the contact list offer. This needs
// Priel, the test is not built without.

void main (string[] args) {
  Test.init (ref args);
  Log.set_writer_func (Contacts.TouchTests.write_log);


  // The apps that open the URIs, in the XDG_DATA_HOME of this test
  try {
    var app = AppInfo.create_from_commandline ("true", "Fake", AppInfoCreateFlags.SUPPORTS_URIS);
    foreach (unowned var scheme in new string[] { "tel", "sms", "mailto" })
      app.set_as_default_for_type ("x-scheme-handler/" + scheme);
  } catch (Error e) {
    error ("Couldn't register an app: %s", e.message);
  }

  // In a Mutter of its own, see meson.build
  if (Environment.get_variable ("CONTACTS_TEST_FINGER") != null) {
    Gtk.init ();
    Adw.init ();
    Test.add_func ("/finger/swipe-and-tap", Contacts.TouchTests.swipe_and_tap);
    Test.run ();
    return;
  }

  Test.add_func ("/touch/with-number", Contacts.TouchTests.with_number);
  Test.add_func ("/touch/without-number", Contacts.TouchTests.without_number);
  Test.add_func ("/touch/no-contact", Contacts.TouchTests.no_contact);
  Test.add_func ("/touch/no-app", Contacts.TouchTests.no_app);
  Test.add_func ("/touch/swipe-deletes", Contacts.TouchTests.swipe_deletes);
  Test.add_func ("/touch/sheet-without-shortcuts", Contacts.TouchTests.sheet_without_shortcuts);
  Test.add_func ("/touch/nothing-selected", Contacts.TouchTests.nothing_selected);
  if (Gtk.init_check ()) {
    Adw.init ();
    Test.add_func ("/touch/swipe-never-calls", Contacts.TouchTests.swipe_never_calls);
    Test.add_func ("/touch/swipe-keeps-contact", Contacts.TouchTests.swipe_keeps_contact);
    Test.add_func ("/touch/menu-keeps-contact", Contacts.TouchTests.menu_keeps_contact);
    Test.add_func ("/touch/menu-is-a-sheet", Contacts.TouchTests.menu_is_a_sheet);
    Test.add_func ("/touch/letter-at-the-top", Contacts.TouchTests.letter_at_the_top);
    Test.add_func ("/touch/jump-to-letter", Contacts.TouchTests.jump_to_letter);
    Test.add_func ("/touch/no-text-cursor", Contacts.TouchTests.no_text_cursor);
    Test.add_func ("/touch/no-search-after-delete", Contacts.TouchTests.no_search_after_delete);
    Test.add_func ("/touch/toast-with-large-text", Contacts.TouchTests.toast_with_large_text);
    Test.add_func ("/touch/large-buttons", Contacts.TouchTests.large_buttons);
    Test.add_func ("/touch/turned", Contacts.TouchTests.turned);
    Test.add_func ("/touch/undo-two-deletions", Contacts.TouchTests.undo_two_deletions);
    Test.add_func ("/touch/undo-at-the-last-moment", Contacts.TouchTests.undo_at_the_last_moment);
    Test.add_func ("/touch/flush-deletes", Contacts.TouchTests.flush_deletes);
    Test.add_func ("/touch/deleted-when-toast-is-gone", Contacts.TouchTests.deleted_when_toast_is_gone);
  } else {
    Test.message ("No display, the tests with widgets are left out");
  }
  Test.run ();
}

namespace Contacts.TouchTests {

  private const string[] NO_PROPERTIES = {};

  // Under Xvfb GDK sometimes warns about its own frame clock, which is no
  // failure of ours. Test.log_set_fatal_handler () comes too late for that.
  private LogWriterOutput write_log (LogLevelFlags level, LogField[] fields) {
    foreach (unowned var field in fields) {
      if (field.key == "MESSAGE" &&
          ((string) field.value).has_prefix ("gdk_frame_timings_submitted()"))
        return LogWriterOutput.HANDLED;
    }
    return Log.writer_default (level, fields);
  }

  // An individual wants to know how much its personas' store is trusted
  private class FakePersonaStore : PersonaStore {
    private Gee.Map<string, Persona> _personas = new Gee.HashMap<string, Persona> ();

    public override string type_id { get { return "fake"; } }
    public override bool is_prepared { get { return true; } }
    public override bool is_quiescent { get { return true; } }
    public override MaybeBool can_add_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_alias_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_group_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_remove_personas { get { return MaybeBool.FALSE; } }
    public override string[] always_writeable_properties { get { return NO_PROPERTIES; } }
    public override Gee.Map<string, Persona> personas {
      get { return this._personas; }
    }

    public FakePersonaStore () {
      Object (id: "fake", display_name: "Fake");
    }

    public override async void prepare () throws GLib.Error {
    }

    public override async Persona? add_persona_from_details (HashTable<string, Value?> details)
        throws PersonaStoreError {
      return null;
    }

    public override async void remove_persona (Persona persona) throws PersonaStoreError {
      n_removed++;
    }
  }

  private uint n_personas = 0;
  private uint n_removed = 0;

  private class FakePersona : Persona, PhoneDetails, NameDetails {
    private Gee.Set<PhoneFieldDetails> _phone_numbers = new Gee.HashSet<PhoneFieldDetails> ();
    private string name;

    [CCode (notify = false)]
    public string full_name { get { return this.name; } set { } }
    [CCode (notify = false)]
    public string nickname { get { return ""; } set { } }
    [CCode (notify = false)]
    public StructuredName? structured_name { get { return null; } set { } }

    public override string[] linkable_properties { get { return NO_PROPERTIES; } }
    public override string[] writeable_properties { get { return NO_PROPERTIES; } }

    [CCode (notify = false)]
    public Gee.Set<PhoneFieldDetails> phone_numbers {
      get { return this._phone_numbers; }
      set { }
    }

    public FakePersona (PersonaStore store, string? number, string name) {
      var id = (++n_personas).to_string ();
      Object (store: store, uid: "fake:fake:" + id, iid: "fake:" + id, display_id: id, is_user: false);
      this.name = name;
      if (number != null)
        this._phone_numbers.add (new PhoneFieldDetails (number));
    }
  }

  private PersonaStore? store = null;

  private Individual create_individual (string? number, string name = "") {
    if (store == null)
      store = new FakePersonaStore ();
    var personas = new Gee.HashSet<Persona> ();
    personas.add (new FakePersona (store, number, name));
    return new Individual (personas);
  }

  // The names of the actions, in the order of the menu
  private string list_actions (MenuModel menu) {
    var actions = new StringBuilder ();
    for (int i = 0; i < menu.get_n_items (); i++) {
      var section = menu.get_item_link (i, Menu.LINK_SECTION);
      for (int j = 0; j < section.get_n_items (); j++) {
        string action, target;
        assert_true (section.get_item_attribute (j, Menu.ATTRIBUTE_ACTION, "s", out action));
        assert_true (section.get_item_attribute (j, Menu.ATTRIBUTE_TARGET, "s", out target));
        actions.append (action.replace ("win.", "")).append (" ");
      }
    }
    return actions.str.strip ();
  }

  private void with_number () {
    var individual = create_individual ("+49 30 23125 001");

    var message = RowTouch.create_swipe_action (individual);
    assert_nonnull (message);
    assert_cmpstr (message.action_name, CompareOperator.EQ, "win.message-contact");
    assert_cmpstr (message.action_target.get_string (), CompareOperator.EQ, individual.id);

    // All that a swipe does is in the menu as well
    assert_cmpstr (list_actions (RowTouch.create_menu (individual)), CompareOperator.EQ,
                   "call-contact message-contact toggle-favorite-of show-qr-code-of select-contact delete-contact-of");
  }

  private void without_number () {
    var individual = create_individual (null);

    assert_null (RowTouch.create_swipe_action (individual));
    assert_cmpstr (list_actions (RowTouch.create_menu (individual)), CompareOperator.EQ,
                   "toggle-favorite-of show-qr-code-of select-contact delete-contact-of");
  }

  // The window comes after the contacts when another app has started Contacts
  private void nothing_selected () {
    var individuals = new ListStore (typeof (Individual));
    individuals.append (create_individual (null));

    var selection = new ContactSelectionModel (individuals);
    assert_null (selection.get_selected_individual ());

    bool changed = false;
    selection.selected.selection_changed.connect (() => { changed = true; });
    selection.select_item (0, true);
    assert_true (changed);
  }

  // Also without a number. The row's own click would take a swipe to a side
  // without an action for a tap (atoll-os/priel#49).
  private void swipe_deletes () {
    var individual = create_individual (null);

    var action = RowTouch.create_delete_action (individual);
    assert_nonnull (action);
    assert_true (action.role == Priel.SwipeRole.DESTRUCTIVE);
    assert_true (action.requires_distance);
    assert_cmpstr (action.action_name, CompareOperator.EQ, "win.delete-contact-of");
    assert_cmpstr (action.action_target.get_string (), CompareOperator.EQ, individual.id);

    assert_null (RowTouch.create_delete_action (null));

    var touch = new RowTouch (new Gtk.Label ("Row"));
    touch.set_individual (individual);
    assert_nonnull (((Priel.SwipeBin) touch.widget.child).end_action);
    touch.set_individual (null);
    assert_null (((Priel.SwipeBin) touch.widget.child).end_action);
  }

  private MenuModel create_main_menu () {
    var section = new Menu ();
    section.append ("Preferences", "app.show-preferences");
    section.append ("Keyboard Shortcuts", "app.shortcuts");
    section.append ("Help", "app.help");
    var menu = new Menu ();
    menu.append_section ("Title", section);
    return menu;
  }

  private void sheet_without_shortcuts () {
    var copy = MenuSheet.copy_model (create_main_menu ());
    assert_cmpint (copy.get_n_items (), CompareOperator.EQ, 1);

    string? title = null;
    copy.get_item_attribute (0, Menu.ATTRIBUTE_LABEL, "s", out title);
    assert_cmpstr (title, CompareOperator.EQ, "Title");

    var actions = new StringBuilder ();
    var section = copy.get_item_link (0, Menu.LINK_SECTION);
    for (int i = 0; i < section.get_n_items (); i++) {
      string action;
      assert_true (section.get_item_attribute (i, Menu.ATTRIBUTE_ACTION, "s", out action));
      actions.append (action).append (" ");
    }
    assert_cmpstr (actions.str, CompareOperator.EQ, "app.show-preferences app.help ");
  }

  // As in the selection mode
  private void no_contact () {
    assert_null (RowTouch.create_swipe_action (null));
    assert_cmpint (RowTouch.create_menu (null).get_n_items (), CompareOperator.EQ, 0);
  }

  // Nothing opens "sms:": the swipe does not become something else
  private void no_app () {
    var individual = create_individual ("+49 30 23125 001");
    var app = AppInfo.get_default_for_uri_scheme ("sms");
    assert_nonnull (app);

    assert_true (Reach.Kind.MESSAGE.is_supported ());
    AppInfo.reset_type_associations ("x-scheme-handler/sms");
    if (AppInfo.get_default_for_uri_scheme ("sms") != null) {
      Test.skip ("This system has an app for sms: of its own");
    } else {
      // The answer from before is not kept for good
      wait_for_support (false);
      assert_null (RowTouch.create_swipe_action (individual));
      assert_cmpstr (list_actions (RowTouch.create_menu (individual)), CompareOperator.EQ,
                     "call-contact toggle-favorite-of show-qr-code-of select-contact delete-contact-of");
    }

    try {
      app.set_as_default_for_type ("x-scheme-handler/sms");
    } catch (Error e) {
      error ("Couldn't register the app again: %s", e.message);
    }
    wait_for_support (true);
  }

  // GLib takes a moment to notice that the apps have changed
  private void wait_for_support (bool supported) {
    for (int i = 0; i < 100 && Reach.Kind.MESSAGE.is_supported () != supported; i++)
      wait (100);
    assert_true (Reach.Kind.MESSAGE.is_supported () == supported);
  }

  // A quick jerk counts as a swipe, and a call can't be taken back. This looks
  // at the row itself, so that it also sees an action that is added later.
  private void swipe_never_calls () {
    var touch = new RowTouch (new Gtk.Label ("Row"));
    var swipe_bin = (Priel.SwipeBin) touch.widget.child;
    touch.set_individual (create_individual ("+49 30 23125 001"));

    assert_nonnull (swipe_bin.start_action);
    foreach (var action in new Priel.SwipeAction?[] { swipe_bin.start_action, swipe_bin.end_action }) {
      if (action != null)
        assert_true (action.action_name in new string[] { "win.message-contact", "win.delete-contact-of" });
    }
  }

  // The list gives the row to somebody else while the swipe is still settling:
  // Priel runs the action it has kept, and that has to be the first one's
  private void swipe_keeps_contact () {
    var first = create_individual ("+49 30 23125 001");
    var second = create_individual ("+49 30 23125 002");
    assert_cmpstr (first.id, CompareOperator.NE, second.id);

    var touch = new RowTouch (new Gtk.Label ("Row"));
    var swipe_bin = (Priel.SwipeBin) touch.widget.child;
    touch.set_individual (first);
    var message = swipe_bin.start_action;

    touch.set_individual (null);
    assert_null (swipe_bin.start_action);
    touch.set_individual (second);

    assert_cmpstr (message.action_target.get_string (), CompareOperator.EQ, first.id);
    assert_cmpstr (swipe_bin.start_action.action_target.get_string (), CompareOperator.EQ, second.id);
  }

  private Gtk.Popover? find_popover (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      var popover = (child as Gtk.Popover) ?? find_popover (child);
      if (popover != null)
        return popover;
    }
    return null;
  }

  // The same with an open menu: it must not turn into the menu of somebody
  // else under the finger
  private void menu_keeps_contact () {
    var touch = new RowTouch (new Gtk.Label ("Row"));
    touch.set_individual (create_individual ("+49 30 23125 001"));
    var window = new Gtk.Window ();
    window.child = touch.widget;
    window.present ();
    while (!touch.widget.get_mapped ())
      MainContext.default ().iteration (true);

    touch.widget.popup ();
    var popover = find_popover (touch.widget);
    assert_nonnull (popover);
    assert_true (popover.get_mapped ());

    // A number that arrives is no reason to close it
    touch.update ();
    assert_true (popover.get_mapped ());

    touch.set_individual (create_individual ("+49 30 23125 002"));
    assert_false (popover.get_mapped ());

    window.destroy ();
  }

  // One and the same button: a sheet in a narrow window, a popover in a wide one
  private void menu_is_a_sheet () {
    var button = new Gtk.MenuButton ();
    button.menu_model = create_main_menu ();
    var view = new Adw.NavigationSplitView ();
    view.sidebar = new Adw.NavigationPage (button, "List");
    view.content = new Adw.NavigationPage (new Gtk.Label ("Content"), "Content");
    MenuSheet.use_when_collapsed (button, "Main Menu", view);
    var window = new Adw.Window ();
    window.set_default_size (700, 500);
    window.content = view;
    window.present ();
    while (!button.get_mapped ())
      MainContext.default ().iteration (true);

    foreach (var collapsed in new bool[] { false, true, false }) {
      view.collapsed = collapsed;
      button.popup ();
      wait (400);
      var sheet = window.visible_dialog;
      if (collapsed) {
        assert_true (sheet is Priel.MenuSheet);
        assert_cmpstr (sheet.title, CompareOperator.EQ, "Main Menu");
        assert_null (button.popover);
        assert_true (sheet.close ());
        wait (400);
      } else {
        assert_null (sheet);
        assert_nonnull (button.popover);
        assert_true (button.popover.get_mapped ());
        button.popdown ();
        wait (200);
      }
      assert_false (button.active);
    }

    window.destroy ();
  }

  private void wait (uint ms) {
    var done = false;
    Timeout.add_once (ms, () => { done = true; });
    while (!done)
      MainContext.default ().iteration (true);
  }

  private void add_contact (Contacts.Store store, string name) {
    var changes = new Gee.HashMultiMap<Individual?, Individual?> ();
    changes.set (null, create_individual (null, name));
    store.aggregator.individuals_changed_detailed (changes);
  }

  private T? find_child<T> (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      T? found = (child is T)? (T) child : find_child<T> (child);
      if (found != null)
        return found;
    }
    return null;
  }

  // The label of an avatar has no space
  private Gtk.Label? find_name (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      unowned var label = child as Gtk.Label;
      var found = (label != null && label.label.contains (" "))? label : find_name (child);
      if (found != null)
        return found;
    }
    return null;
  }

  // Contacts come in one after the other and in no order. The title that stays
  // at the top is still the one of the contacts under it.
  private void letter_at_the_top () {
    var contacts = new Contacts.Store (new GLib.Settings ("org.gnome.Contacts"), new SimpleQuery ("", {}));
    var list = new ContactList (contacts, new ContactSelectionModel (contacts.individuals));
    var window = new Gtk.Window ();
    window.set_default_size (360, 400);
    window.child = list;
    window.present ();

    for (int i = 0; i < 26; i++) {
      var letter = (char) ('A' + (i * 7) % 26);
      add_contact (contacts, "%c Test".printf (letter));
      add_contact (contacts, "%c Invented".printf (letter));
      wait (20);
    }
    wait (300);

    var scrolled_window = find_child<Gtk.ScrolledWindow> (list);
    var view = find_child<Gtk.ListView> (list);
    var pinned_header = find_child<Priel.PinnedHeader> (list);
    uint n_compared = 0;
    foreach (var letter in new string[] { "", "Ab Added Above" }) {
      if (letter != "")
        add_contact (contacts, letter);
      wait (300);
      for (var value = 40.0; value < scrolled_window.vadjustment.upper - 400; value += 170) {
        scrolled_window.vadjustment.value = value;
        wait (60);

        // Who is at the lower edge of the title that stays, or behind it
        unowned var pinned = pinned_header.get_first_child ().get_next_sibling ();
        var row = view.pick (100, pinned.get_height () - 4, Gtk.PickFlags.DEFAULT);
        while (row != null && row.css_name != "row")
          row = row.get_parent ();
        if (row == null)
          continue;
        var title = find_child<Gtk.Label> (pinned);
        assert_nonnull (title);
        assert_cmpstr (title.label, CompareOperator.EQ, find_name (row).label.substring (0, 1));
        n_compared++;
      }
    }
    assert_cmpuint (n_compared, CompareOperator.GT, 10);

    window.destroy ();
  }

  private Gtk.Button? find_button (Gtk.Widget widget, string text) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      var button = child as Gtk.Button;
      if (button != null && button.get_mapped ()) {
        var label = find_child<Gtk.Label> (button);
        if (label != null && label.label == text)
          return button;
      }
      button = find_button (child, text);
      if (button != null)
        return button;
    }
    return null;
  }

  // The title of a section opens a sheet with all of them, and a key there
  // goes to its section
  private void jump_to_letter () {
    var contacts = new Contacts.Store (new GLib.Settings ("org.gnome.Contacts"), new SimpleQuery ("", {}));
    var list = new ContactList (contacts, new ContactSelectionModel (contacts.individuals));
    var window = new Adw.Window ();
    window.set_default_size (360, 600);
    window.content = list;
    window.present ();
    for (var letter = 'A'; letter <= 'Z'; letter++) {
      if (letter == 'Q')
        continue;
      add_contact (contacts, "%c Test".printf ((char) letter));
      add_contact (contacts, "%c Invented".printf ((char) letter));
    }
    wait (500);

    find_button (list, "A").clicked ();
    wait (500);
    var sheet = window.visible_dialog;
    assert_true (sheet is Priel.SectionSheet);
    assert_null (find_button (sheet, "Q"));
    find_button (sheet, "M").clicked ();
    wait (1000);
    assert_null (window.visible_dialog);

    // What can be seen at the top is the title of the section
    unowned var top = list.pick (24, 18, Gtk.PickFlags.DEFAULT);
    while (top != null && !(top is Gtk.Button))
      top = top.get_parent ();
    assert_nonnull (top);
    assert_cmpstr (find_child<Gtk.Label> (top).label, CompareOperator.EQ, "M");
    window.destroy ();
  }

  private App? app = null;

  private MainWindow create_main_window (OperationList operations, out Contacts.Store contacts, int width = 360) {
    if (app == null) {
      app = new App ();
      app.flags |= ApplicationFlags.NON_UNIQUE;
      try {
        app.register ();
      } catch (Error e) {
        error ("Couldn't register: %s", e.message);
      }
    }
    var settings = new Contacts.Settings (app);
    contacts = new Contacts.Store (settings, new SimpleQuery ("", Query.MATCH_FIELDS_NAMES));
    var window = new MainWindow (settings, operations, app, contacts);
    window.set_default_size (width, 700);
    foreach (unowned var name in new string[] { "Ada Test", "Bert Test", "Cleo Test" })
      add_contact (contacts, name);
    window.show_contact_list ();
    window.present ();
    wait (500);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 3);
    return window;
  }

  // All buttons that can be seen in widget are large enough for a finger
  private uint check_buttons (Gtk.Widget widget) {
    uint n_buttons = 0;
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Button && child.get_mapped ()) {
        Graphene.Rect bounds;
        assert_true (child.compute_bounds (child, out bounds));
        Test.message ("%s: %gx%g", string.joinv (" ", child.css_classes), bounds.get_width (), bounds.get_height ());
        assert_cmpfloat (bounds.get_width (), CompareOperator.GE, 44);
        assert_cmpfloat (bounds.get_height (), CompareOperator.GE, 44);
        n_buttons++;
      } else {
        n_buttons += check_buttons (child);
      }
    }
    return n_buttons;
  }

  private Gtk.Widget? find_with_class (Gtk.Widget widget, string css_class) {
    if (widget.has_css_class (css_class) && widget.get_mapped ())
      return widget;
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      var found = find_with_class (child, css_class);
      if (found != null)
        return found;
    }
    return null;
  }

  private Gtk.Widget? find_header (Gtk.Widget widget) {
    if (widget is Adw.HeaderBar && widget.get_mapped ())
      return widget;
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      var found = find_header (child);
      if (found != null)
        return found;
    }
    return null;
  }

  private void large_buttons () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    var header = find_header (window);
    assert_nonnull (header);
    assert_cmpuint (check_buttons (header), CompareOperator.GE, 2);
    // As in the other apps
    assert_cmpint (header.get_height (), CompareOperator.LE, 47);
    var bottom_bar = find_with_class (window, "contacts-bottom-bar");
    assert_cmpuint (check_buttons (bottom_bar), CompareOperator.GE, 1);
    // The one button for something new, as in the calendar
    assert_nonnull (find_with_class (bottom_bar, "suggested-action"));

    // A dialog is not inside of what makes the buttons large
    var individual = (Individual) contacts.individuals.get_item (0);
    window.activate_action ("show-qr-code-of", new Variant.string (individual.id));
    wait (500);
    assert_cmpuint (check_buttons (find_header (window.visible_dialog)), CompareOperator.GE, 1);
    window.visible_dialog.force_close ();
    window.destroy ();

    // A mouse needs none of this
    window = create_main_window (new OperationList (), out contacts, 900);
    assert_null (find_with_class (window, "priel-touch"));
    window.destroy ();
  }

  // The heights of all buttons in widget that can be seen
  private void add_heights (Gtk.Widget widget, Gee.Set<int> heights) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Button && child.get_mapped ()) {
        Graphene.Rect bounds;
        assert_true (child.compute_bounds (child, out bounds));
        heights.add ((int) bounds.get_height ());
      } else {
        add_heights (child, heights);
      }
    }
  }

  // A phone is turned on its side and back, or a window gets another width,
  // with a dialog open. Its buttons are always those of the window.
  private void turned () {
    foreach (var start in new int[] { 360, 900 }) {
      Contacts.Store contacts;
      var window = create_main_window (new OperationList (), out contacts, start);
      var individual = (Individual) contacts.individuals.get_item (0);
      window.activate_action ("show-qr-code-of", new Variant.string (individual.id));
      wait (500);
      assert_nonnull (window.visible_dialog);

      foreach (var width in new int[] { start, 1260 - start, start }) {
        window.set_default_size (width, 700);
        wait (500);
        // Without a compositor the shadow is a part of the size
        if (window.get_width () < width) {
          window.set_default_size (2 * width - window.get_width (), 700);
          wait (500);
        }
        assert_cmpint (window.get_width (), CompareOperator.EQ, width);
        foreach (var widget in new Gtk.Widget[] { window.content, window.visible_dialog }) {
          var heights = new Gee.HashSet<int> ();
          add_heights (find_header (widget), heights);
          foreach (var height in heights)
            Test.message ("%s at %d: %d", widget.get_type ().name (), width, height);
          assert_cmpint (heights.size, CompareOperator.EQ, 1);
          assert_true (heights.contains (width == 360 ? 44 : 34));
        }
      }
      window.visible_dialog.force_close ();
      window.destroy ();
    }
  }

  // The name of a contact can be selected. With the focus in it, there was a
  // text cursor in front of it.
  private void no_text_cursor () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    var changes = new Gee.HashMultiMap<Individual?, Individual?> ();
    changes.set (null, create_individual ("+49 30 23125 001", "Dora Test"));
    contacts.aggregator.individuals_changed_detailed (changes);
    wait (300);

    var view = find_child<Gtk.ListView> (window);
    // Without a number, and with one
    foreach (var position in new uint[] { 0, 3 }) {
      view.activate_action_variant ("list.select-item", new Variant ("(ubb)", position, false, false));
      // Nor while the page slides in
      for (int i = 0; i < 80; i++) {
        assert_false (window.get_focus () is Gtk.Label);
        wait (10);
      }
      assert_true (window.state == UiState.SHOWING);
      var focus = window.get_focus ();
      Test.message ("Focus: %s", focus != null ? focus.get_type ().name () : "none");
      // A number is there to be called
      if (position == 3)
        assert_cmpstr (((Gtk.Button) focus).action_name, CompareOperator.EQ, "win.call-contact");
      window.activate_action_variant ("navigation.pop", null);
      find_child<Adw.NavigationSplitView> (window).show_content = false;
      wait (800);
    }
    window.destroy ();
  }

  // The last result goes away, and its focus does not go to the search: that
  // would open the on-screen keyboard
  private void no_search_after_delete () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    var search = find_child<Gtk.SearchEntry> (window);
    search.text = "Bert";
    wait (800);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 1);

    var row = find_child<Gtk.ListView> (window).get_first_child ();
    while (row.css_name != "row")
      row = row.get_next_sibling ();
    assert_true (row.grab_focus ());
    delete_first (window, contacts);
    wait (800);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 0);
    var focus = window.get_focus ();
    assert_nonnull (focus);
    assert_false (focus.is_ancestor (search));

    // Nor when it comes back
    find_undo (window).clicked ();
    wait (800);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 1);
    focus = window.get_focus ();
    assert_false (focus != null && focus.is_ancestor (search));
    window.destroy ();
  }

  // With a real finger. A swipe to a side without an action is no tap: it
  // opened the contact.
  private void swipe_and_tap () {
    Finger finger;
    try {
      finger = new Finger ();
    } catch (Error e) {
      // It needs PipeWire
      Test.skip ("No virtual touchscreen: " + e.message);
      return;
    }

    try {
      Contacts.Store contacts;
      var window = create_main_window (new OperationList (), out contacts);
      // Mutter has to have placed the window first, else no touch arrives
      for (int i = 0; i < 100 && !window.is_active; i++)
        wait (50);
      assert_true (window.is_active);
      wait (300);
      window.fullscreen ();
      for (int i = 0; i < 100 && !window.fullscreened; i++)
        wait (50);
      wait (500);
      n_removed = 0;

      // A contact without a number has nothing to the right
      Graphene.Point middle;
      var name = find_name (find_child<Gtk.ListView> (window));
      assert_true (name.compute_point (window, { 10, name.get_height () / 2 }, out middle));
      finger.swipe (middle.x, middle.y, 180);
      assert_true (window.state == UiState.NORMAL);
      assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 3);

      // The finger does reach the row
      finger.tap (middle.x, middle.y);
      assert_true (window.state == UiState.SHOWING);
      assert_false (window.get_focus () is Gtk.Label);
      find_child<Adw.NavigationSplitView> (window).show_content = false;
      wait (800);

      finger.swipe (middle.x + 150, middle.y, -200);
      assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 2);
      assert_true (window.state == UiState.NORMAL);
      find_undo (window).clicked ();
      wait (500);
      assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 3);
      window.destroy ();
    } catch (Error e) {
      error ("The finger is gone: %s", e.message);
    }
  }

  private void delete_first (MainWindow window, Contacts.Store contacts) {
    var individual = (Individual) contacts.individuals.get_item (0);
    window.activate_action ("delete-contact-of", new Variant.string (individual.id));
  }

  // The button of the toast that can be seen
  private Gtk.Button? find_undo (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      var button = child as Gtk.Button;
      if (button != null && button.get_mapped () && button.label == "_Undo")
        return button;
      button = find_undo (child);
      if (button != null)
        return button;
    }
    return null;
  }

  // With text at 150 % a phone has room for one word and "Undo", both whole
  private void toast_with_large_text () {
    var settings = Gtk.Settings.get_default ();
    var dpi = settings.gtk_xft_dpi;
    settings.gtk_xft_dpi = 96 * 1024 * 3 / 2;
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);

    delete_first (window, contacts);
    wait (500);
    var undo = find_undo (window);
    assert_nonnull (undo);
    assert_false (find_child<Gtk.Label> (undo).get_layout ().is_ellipsized ());
    var title = find_child<Gtk.Label> (undo.get_parent ());
    assert_cmpstr (title.label, CompareOperator.EQ, "Deleted");
    assert_false (title.get_layout ().is_ellipsized ());
    undo.clicked ();
    wait (1000);

    window.destroy ();
    settings.gtk_xft_dpi = dpi;
  }

  // Two contacts swiped away one after the other: as long as there is a way
  // back, it has to be on the screen, and it has to work
  private void undo_two_deletions () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    n_removed = 0;

    delete_first (window, contacts);
    wait (1500);
    delete_first (window, contacts);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 1);

    // The first toast would be gone by now, the time of the second one not
    wait (4500);
    assert_cmpuint (n_removed, CompareOperator.EQ, 0);
    var undo = find_undo (window);
    assert_nonnull (undo);
    undo.clicked ();
    wait (6000);
    assert_cmpuint (n_removed, CompareOperator.EQ, 0);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 3);

    window.destroy ();
  }

  // The button of a toast that is going away still works
  private void undo_at_the_last_moment () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    n_removed = 0;

    delete_first (window, contacts);
    wait (500);
    var undo = find_undo (window);
    assert_nonnull (undo);
    find_child<Adw.ToastOverlay> (window).dismiss_all ();
    wait (100);
    assert_true (undo.get_mapped ());
    undo.clicked ();
    wait (1500);
    assert_cmpuint (n_removed, CompareOperator.EQ, 0);
    assert_cmpuint (contacts.individuals.get_n_items (), CompareOperator.EQ, 3);

    window.destroy ();
  }

  // Leaving the app is no reason to forget what was deleted, and what was
  // brought back stays
  private void flush_deletes () {
    Contacts.Store contacts;
    var operations = new OperationList ();
    var window = create_main_window (operations, out contacts);
    n_removed = 0;

    delete_first (window, contacts);
    wait (500);
    find_undo (window).clicked ();
    wait (500);
    delete_first (window, contacts);
    wait (500);
    assert_cmpuint (n_removed, CompareOperator.EQ, 0);
    operations.flush.begin ();
    window.destroy ();
    wait (1500);
    assert_cmpuint (n_removed, CompareOperator.EQ, 1);
    assert_false (operations.has_pending_operations ());
  }

  // Nothing is deleted before its toast is gone, and all of it is after
  private void deleted_when_toast_is_gone () {
    Contacts.Store contacts;
    var window = create_main_window (new OperationList (), out contacts);
    n_removed = 0;

    delete_first (window, contacts);
    wait (1000);
    delete_first (window, contacts);
    for (int i = 0; i < 100 && (n_removed == 0 || find_undo (window) != null); i++) {
      wait (100);
      assert_true (n_removed == 0 || find_undo (window) == null);
    }
    wait (300);
    assert_cmpuint (n_removed, CompareOperator.EQ, 2);

    window.destroy ();
  }
}
