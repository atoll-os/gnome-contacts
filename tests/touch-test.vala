/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// What a swipe and the menu of a row in the contact list offer. This needs
// Priel, the test is not built without.

void main (string[] args) {
  Test.init (ref args);

  // The apps that open the URIs, in the XDG_DATA_HOME of this test
  try {
    var app = AppInfo.create_from_commandline ("true", "Fake", AppInfoCreateFlags.SUPPORTS_URIS);
    foreach (unowned var scheme in new string[] { "tel", "sms", "mailto" })
      app.set_as_default_for_type ("x-scheme-handler/" + scheme);
  } catch (Error e) {
    error ("Couldn't register an app: %s", e.message);
  }

  Test.add_func ("/touch/with-number", Contacts.TouchTests.with_number);
  Test.add_func ("/touch/without-number", Contacts.TouchTests.without_number);
  Test.add_func ("/touch/no-contact", Contacts.TouchTests.no_contact);
  Test.add_func ("/touch/no-app", Contacts.TouchTests.no_app);
  Test.add_func ("/touch/nothing-selected", Contacts.TouchTests.nothing_selected);
  if (Gtk.init_check ()) {
    Adw.init ();
    Test.add_func ("/touch/swipe-never-calls", Contacts.TouchTests.swipe_never_calls);
    Test.add_func ("/touch/swipe-keeps-contact", Contacts.TouchTests.swipe_keeps_contact);
    Test.add_func ("/touch/menu-keeps-contact", Contacts.TouchTests.menu_keeps_contact);
  } else {
    Test.message ("No display, the tests with widgets are left out");
  }
  Test.run ();
}

namespace Contacts.TouchTests {

  private const string[] NO_PROPERTIES = {};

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
    }
  }

  private uint n_personas = 0;

  private class FakePersona : Persona, PhoneDetails {
    private Gee.Set<PhoneFieldDetails> _phone_numbers = new Gee.HashSet<PhoneFieldDetails> ();

    public override string[] linkable_properties { get { return NO_PROPERTIES; } }
    public override string[] writeable_properties { get { return NO_PROPERTIES; } }

    [CCode (notify = false)]
    public Gee.Set<PhoneFieldDetails> phone_numbers {
      get { return this._phone_numbers; }
      set { }
    }

    public FakePersona (PersonaStore store, string? number) {
      var id = (++n_personas).to_string ();
      Object (store: store, uid: "fake:fake:" + id, iid: "fake:" + id, display_id: id, is_user: false);
      if (number != null)
        this._phone_numbers.add (new PhoneFieldDetails (number));
    }
  }

  private PersonaStore? store = null;

  private Individual create_individual (string? number) {
    if (store == null)
      store = new FakePersonaStore ();
    var personas = new Gee.HashSet<Persona> ();
    personas.add (new FakePersona (store, number));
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

  // As in the selection mode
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

  private void no_contact () {
    assert_null (RowTouch.create_swipe_action (null));
    assert_cmpint (RowTouch.create_menu (null).get_n_items (), CompareOperator.EQ, 0);
  }

  // Nothing opens "sms:": the swipe does not become something else
  private void no_app () {
    var individual = create_individual ("+49 30 23125 001");
    var app = AppInfo.get_default_for_uri_scheme ("sms");
    assert_nonnull (app);

    AppInfo.reset_type_associations ("x-scheme-handler/sms");
    if (AppInfo.get_default_for_uri_scheme ("sms") != null) {
      Test.skip ("This system has an app for sms: of its own");
    } else {
      assert_null (RowTouch.create_swipe_action (individual));
      assert_cmpstr (list_actions (RowTouch.create_menu (individual)), CompareOperator.EQ,
                     "call-contact toggle-favorite-of show-qr-code-of select-contact delete-contact-of");
    }

    try {
      app.set_as_default_for_type ("x-scheme-handler/sms");
    } catch (Error e) {
      error ("Couldn't register the app again: %s", e.message);
    }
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
        assert_cmpstr (action.action_name, CompareOperator.EQ, "win.message-contact");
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
}
