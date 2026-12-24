/*
 * Copyright (C) 2011 Alexander Larsson <alexl@redhat.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * The ContactList is the widget that diplays the list of contacts
 * ({@link Folks.Individual}s) that the user sees on the left. It is contained
 * by the {@link Contacts.ListPane}, which also provides other functionality,
 * such as an action bar.
 *
 * On top of the list models, we have a {@link Gtk.SelectionModel} which keeps
 * track of the contacts that were selected.
 */
public class Contacts.ContactList : Adw.Bin {

  public Store store { get; construct; }

  public Contacts.ContactSelectionModel selection_model { get; construct; }

  public UiState state { get; set; }

  private unowned Gtk.ListView list_view;
  private Gtk.ScrolledWindow scrolled_window;

  private uint top_callback = 0;
#if HAVE_PRIEL
  private uint renew_headers_id = 0;
#endif

  construct {
    // Build the factory for the items/contacts
    var factory = new Gtk.SignalListItemFactory ();
    factory.setup.connect (on_setup_item);
    factory.bind.connect (on_bind_item);
    factory.unbind.connect (on_unbind_item);
    factory.teardown.connect (on_teardown_item);

    // Build the factory for the headers
    var header_factory = new Gtk.SignalListItemFactory ();
    header_factory.setup.connect (on_create_header);
    header_factory.bind.connect (on_bind_header);

    // Now the listview that will actually show the contact list
    var listview = new Gtk.ListView (this.selection_model, factory);
    listview.header_factory = header_factory;
    listview.tab_behavior = Gtk.ListTabBehavior.ITEM;
    listview.add_css_class ("contact-list");
    listview.add_css_class ("navigation-sidebar");
    this.list_view = listview;

    // Wrap the listview in a scrolled window
    var sw = new Gtk.ScrolledWindow ();
    sw.hscrollbar_policy = Gtk.PolicyType.NEVER;
#if HAVE_PRIEL
    listview.add_css_class ("flush-rows");
    var pinned_header = new Priel.PinnedHeader ();
    pinned_header.child = listview;
    sw.child = pinned_header;
#else
    sw.child = listview;
#endif
    this.scrolled_window = sw;
    this.selection_model.items_changed.connect (on_items_changed);
    this.child = sw;
  }

  public ContactList (Store store, ContactSelectionModel selection_model) {
    Object (store: store, selection_model: selection_model);
  }

#if HAVE_PRIEL
  /**
   * Lets a pull at the top of the list sync the address books. Without an
   * address book on a server a pull does nothing.
   */
  public void sync_on_pull (AddressBookSync sync) {
    this.child = null;
    var refresh_view = new Priel.RefreshView ();
    refresh_view.child = this.scrolled_window;
    refresh_view.refresh_requested.connect (() => {
      activate_action_variant ("win.sync", null);
    });
    sync.bind_property ("available", refresh_view, "enabled", BindingFlags.SYNC_CREATE);
    sync.bind_property ("running", refresh_view, "refreshing", BindingFlags.SYNC_CREATE);
    this.child = refresh_view;
  }
#endif

  private void on_setup_item (Object object) {
    unowned var item = (Gtk.ListItem) object;

    // Create the row widget
    var row = new ContactListRow ();
#if HAVE_PRIEL
    var touch = new RowTouch (row);
    item.child = touch.widget;
    item.set_data<RowTouch> ("touch", touch);
    row.reach_changed.connect (touch.update);
#else
    item.child = row;
#endif

    // Update the selection mode on state changes
    row.selection_mode = (this.state == UiState.SELECTING);
    var state_notify_handler = this.notify["state"].connect ((obj, pspec) => {
      row.selection_mode = (this.state == UiState.SELECTING);
#if HAVE_PRIEL
      update_touch (item);
#endif
    });
    item.set_data<ulong> ("state-notify-handler", state_notify_handler);

    // Bind the GtkItemList "selected" property, we use it for the checkmark
    var sel_binding = item.bind_property ("selected", row, "selected",
                                          BindingFlags.SYNC_CREATE);
    item.set_data<Binding> ("sel-binding", sel_binding);

    // Without this, a screen reader has no name for the item itself
    row.name_label.bind_property ("label", item, "accessible-label",
                                  BindingFlags.SYNC_CREATE);

    // Listen to the toggle-marked signal
    row.toggle_marked.connect ((select) => {
      this.state = UiState.SELECTING;
      if (!select)
        return;

      if (this.selection_model.is_selected (item.position)) {
        this.selection_model.unselect_item (item.position);
      } else {
        this.selection_model.select_item (item.position, false);
      }
    });
  }

  private void on_teardown_item (Object object) {
    unowned var item = (Gtk.ListItem) object;

    // Disconnect all signals from setup-item
    var state_notify_handler = item.steal_data<ulong> ("state-notify-handler");
    disconnect (state_notify_handler);

    var sel_binding = item.steal_data<Binding> ("sel-binding");
    sel_binding.unbind ();
  }

  private void on_bind_item (Object object) {
    unowned var item = (Gtk.ListItem) object;
    unowned var row = get_row (item);
    unowned var individual = (Individual?) item.item;

    row.individual = individual;
#if HAVE_PRIEL
    update_touch (item);
#endif
  }

#if HAVE_PRIEL
  // In the selection mode a row can only be selected
  private void update_touch (Gtk.ListItem item) {
    unowned var touch = item.get_data<RowTouch> ("touch");
    unowned var row = get_row (item);
    touch.set_individual (row.selection_mode? null : row.individual);
  }
#endif

  private void on_unbind_item (Object object) {
    unowned var item = (Gtk.ListItem) object;
    unowned var row = get_row (item);

    row.individual = null;
#if HAVE_PRIEL
    update_touch (item);
#endif
  }

  private unowned ContactListRow get_row (Gtk.ListItem item) {
#if HAVE_PRIEL
    unowned var context_bin = (Priel.ContextBin) item.child;
    return (ContactListRow) ((Priel.SwipeBin) context_bin.child).child;
#else
    return (ContactListRow) item.child;
#endif
  }

  private void on_create_header (Object object) {
    unowned var header = (Gtk.ListHeader) object;

    var label = new Gtk.Label ("");
    label.add_css_class ("heading");
    label.add_css_class ("dim-label");

    var arrow = new Gtk.Image.from_icon_name ("pan-down-symbolic");
    arrow.add_css_class ("dim-label");

    var content = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
    content.append (label);
    content.append (arrow);

    var button = new Gtk.Button ();
    button.child = content;
    button.halign = Gtk.Align.START;
    button.tooltip_text = _("Jump to Another Letter");
    button.add_css_class ("flat");
    button.clicked.connect (choose_letter);

    header.child = button;
  }

  private void on_bind_header (Object object) {
    unowned var header = (Gtk.ListHeader) object;
    unowned var button = (Gtk.Button) header.child;
    unowned var label = (Gtk.Label) button.child.get_first_child ();

    label.label = get_section_label ((Individual) header.item);
  }

  private string get_section_label (Individual individual) {
    if (individual.is_favourite)
      return _("Favorites");
    return this.store.section_sorter.get_letter (individual);
  }

  private void choose_letter () {
    var dialog = new LetterDialog ();

    uint start = 0, end = 0;
    while (end < this.selection_model.get_n_items ()) {
      this.selection_model.get_section (end, out start, out end);
      dialog.add_section (get_section_label ((Individual) this.selection_model.get_item (start)), start);
    }

    dialog.chosen.connect (scroll_to_section);
    dialog.present (this);
  }

  // All headers are a line of text and so have the same height
  private int get_header_height () {
    for (unowned var child = this.list_view.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child.css_name == "header" && child.get_height () > 0)
        return child.get_height ();
    }
    return 0;
  }

  private void scroll_to_section (uint position) {
    // The list scrolls only as far as it has to for the row to be visible, so
    // move the header of its section up after that. How high that is depends on
    // the size of the text.
    this.list_view.scroll_to (position, Gtk.ListScrollFlags.FOCUS, null);
    unowned var row = this.list_view.get_focus_child ();
    if (row == null)
      return;

    // The list only guesses the heights of rows that were never shown, and so
    // its own height: go on until the row stays where it is
    var frames = 0;
    var still = 0;
    this.list_view.add_tick_callback (() => {
      unowned var adjustment = this.scrolled_window.vadjustment;
      var before = adjustment.value;
      Graphene.Rect bounds;
      if (row.compute_bounds (this.scrolled_window, out bounds))
        adjustment.value += bounds.origin.y - get_header_height ();
      still = (Math.fabs (adjustment.value - before) < 1)? still + 1 : 0;
      return (still < 3 && ++frames < 30)? Source.CONTINUE : Source.REMOVE;
    });
  }

#if HAVE_PRIEL
  // A header that is shown keeps its start when a contact comes or goes above
  // it (GTK 4.24), and the title that stays at the top is looked up by that
  // start: it was the one of another letter. So let the list make them again,
  // once for all contacts that come together.
  private void renew_headers () {
    if (this.renew_headers_id != 0)
      return;

    this.renew_headers_id = Timeout.add_once (100, () => {
      this.renew_headers_id = 0;
      var factory = this.list_view.header_factory;
      this.list_view.header_factory = null;
      this.list_view.header_factory = factory;
    });
  }

  public override void dispose () {
    if (this.renew_headers_id != 0)
      Source.remove (this.renew_headers_id);
    this.renew_headers_id = 0;
    base.dispose ();
  }
#endif

  // The list stays with the row that is at its top edge, and so hides what is
  // sorted in before that: while contacts are loading, the first header and the
  // favorites. Who is at the top wants to see the top.
  private void on_items_changed () {
#if HAVE_PRIEL
    renew_headers ();
#endif
    if (this.scrolled_window.vadjustment.value > 0 || this.top_callback != 0)
      return;

    var frames = 0;
    this.top_callback = this.list_view.add_tick_callback (() => {
      this.scrolled_window.vadjustment.value = 0;
      // The list has moved in the layout of the first frame
      if (++frames < 3)
        return Source.CONTINUE;
      this.top_callback = 0;
      return Source.REMOVE;
    });
  }

  public void scroll_to_selected () {
    var selected = this.selection_model.selected.selected;
    if (selected != Gtk.INVALID_LIST_POSITION)
        this.list_view.scroll_to (selected, Gtk.ListScrollFlags.NONE, null);
  }

  /** A widget that shows a small summary for a contact */
  private class ContactListRow : Gtk.Box {

    private const int LIST_AVATAR_SIZE = 48;

    public unowned Gtk.Label name_label { get; private set; }
    private unowned Avatar avatar;
    private unowned Gtk.CheckButton selector_button;

    public Individual? individual {
      get { return this._individual; }
      set {
        if (this._individual == value)
          return;

        update_individual (value);
        notify_property ("individual");
      }
    }
    private Individual? _individual = null;

    public bool selection_mode {
      get { return this.selector_button.visible; }
      set { this.selector_button.visible = value; }
    }

    public bool selected {
      get { return this.selector_button.active; }
      set {
        this.ignore_selected = true;
        this.selector_button.active = value;
        this.ignore_selected = false;
      }
    }
    private bool ignore_selected = false;

    public signal void toggle_marked (bool select);

    // The contact got or lost a phone number or an email address
    public signal void reach_changed ();

    construct {
      this.orientation = Gtk.Orientation.HORIZONTAL;
      this.spacing = 12;

      add_css_class ("contact-list-row");

      var avatar = new Avatar (LIST_AVATAR_SIZE);
      append (avatar);
      this.avatar = avatar;

      var label = new Gtk.Label ("");
      label.ellipsize = Pango.EllipsizeMode.END;
      label.valign = Gtk.Align.CENTER;
      label.halign = Gtk.Align.START;
      // Make sure it doesn't "twitch" when the checkbox becomes visible
      label.xalign = 0;
      append (label);
      this.name_label = label;

      var selector_button = new Gtk.CheckButton ();
      selector_button.visible = false;
      selector_button.valign = Gtk.Align.CENTER;
      selector_button.halign = Gtk.Align.END;
      selector_button.hexpand = true;
      selector_button.add_css_class ("selection-mode");
      // Make sure it doesn't overlap with the scrollbar
      selector_button.margin_end = 12;
      selector_button.toggled.connect (on_selector_button_toggled);
      append (selector_button);
      this.selector_button = selector_button;

#if !HAVE_PRIEL
      // Connect events right-click and long-press
      var secondary_click_gesture = new Gtk.GestureClick ();
      secondary_click_gesture.button = Gdk.BUTTON_SECONDARY;
      secondary_click_gesture.pressed.connect (on_right_click);
      add_controller (secondary_click_gesture);

      var long_press_gesture = new Gtk.GestureLongPress ();
      long_press_gesture.pressed.connect (on_long_press);
      add_controller (long_press_gesture);
#endif
    }

    private void update_individual (Individual? individual) {
      if (this._individual != null) {
        this._individual.notify["display-name"].disconnect (on_name_notify);
        this._individual.notify["phone-numbers"].disconnect (on_reach_notify);
        this._individual.notify["email-addresses"].disconnect (on_reach_notify);
      }
      this._individual = individual;

      if (individual == null) {
        this.name_label.label = "";
        this.avatar.individual = null;
        return;
      }

      this.name_label.label = individual.display_name;
      this._individual.notify["display-name"].connect (on_name_notify);
      this._individual.notify["phone-numbers"].connect (on_reach_notify);
      this._individual.notify["email-addresses"].connect (on_reach_notify);
      this.avatar.individual = individual;
    }

    private void on_reach_notify (Object object, ParamSpec pspec) {
      reach_changed ();
    }

    private void on_name_notify (Object object, ParamSpec pspec) {
      this.name_label.label = this.individual.display_name;
    }

#if !HAVE_PRIEL
    private void on_right_click (Gtk.GestureClick gesture, int n_press, double x, double y) {
      toggle_marked (true);
    }

    private void on_long_press (Gtk.GestureLongPress gesture, double x, double y) {
      toggle_marked (false);
    }
#endif

    private void on_selector_button_toggled (Gtk.CheckButton selector_button) {
      // We have to be careful here: we want to handle the case where a user
      // directly toggles the check button, _but_ once the SelectionModel also
      // marks this row as selected, we'll end up in an infinite loop as that
      // toggles the check button again.
      // Awkwardly work around this by ignoring this signal when set externally
      if (!this.ignore_selected)
        toggle_marked (true);
    }
  }
}
