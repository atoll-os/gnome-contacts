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

  // The button of a header, see style.css
  private const int HEADER_HEIGHT = 36;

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
    item.child = create_touch_row (row);
#else
    item.child = row;
#endif

    // Update the selection mode on state changes
    row.selection_mode = (this.state == UiState.SELECTING);
    var state_notify_handler = this.notify["state"].connect ((obj, pspec) => {
      row.selection_mode = (this.state == UiState.SELECTING);
#if HAVE_PRIEL
      update_touch (row);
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
    update_touch (row);
#endif
  }

  private void on_unbind_item (Object object) {
    unowned var item = (Gtk.ListItem) object;
    unowned var row = get_row (item);

    row.individual = null;
  }

  private unowned ContactListRow get_row (Gtk.ListItem item) {
#if HAVE_PRIEL
    unowned var context_bin = (Priel.ContextBin) item.child;
    return (ContactListRow) ((Priel.SwipeBin) context_bin.child).child;
#else
    return (ContactListRow) item.child;
#endif
  }

#if HAVE_PRIEL
  // A swipe calls or writes, a long press or a right click opens a menu with
  // that and more. In the selection mode a row can only be selected.
  private Gtk.Widget create_touch_row (ContactListRow row) {
    var swipe_bin = new Priel.SwipeBin ();
    swipe_bin.child = row;

    var context_bin = new Priel.ContextBin ();
    context_bin.child = swipe_bin;
    // Right before it opens, as a favorite may have changed since
    context_bin.setup_menu.connect (() => {
      context_bin.menu_model = create_menu (get_touched (row));
    });
    row.reach_changed.connect (update_touch);
    return context_bin;
  }

  private void update_touch (ContactListRow row) {
    unowned var individual = get_touched (row);

    unowned var context_bin = (Priel.ContextBin) row.get_ancestor (typeof (Priel.ContextBin));
    // Without a menu, the bin has no gesture and says no "has popup"
    context_bin.menu_model = create_menu (individual);

    unowned var swipe_bin = (Priel.SwipeBin) row.get_ancestor (typeof (Priel.SwipeBin));
    swipe_bin.start_action = create_swipe_action (individual, Reach.Kind.CALL, Priel.SwipeRole.SUCCESS);
    swipe_bin.end_action = create_swipe_action (individual, Reach.Kind.MESSAGE, Priel.SwipeRole.ACCENT);
  }

  private unowned Individual? get_touched (ContactListRow row) {
    return row.selection_mode? null : row.individual;
  }

  public static Priel.SwipeAction? create_swipe_action (Individual? individual,
                                                        Reach.Kind kind,
                                                        Priel.SwipeRole role) {
    if (!kind.is_supported () || !kind.is_possible (individual))
      return null;

    var action = new Priel.SwipeAction ();
    action.title = kind.get_label ();
    action.icon_name = kind.get_icon_name ();
    action.role = role;
    action.action_name = kind.get_action_name ();
    action.action_target = new Variant.string (individual.id);
    return action;
  }

  public static Menu? create_menu (Individual? individual) {
    if (individual == null)
      return null;

    var menu = new Menu ();
    var id = new Variant.string (individual.id);

    var reach_section = new Menu ();
    foreach (var kind in new Reach.Kind[] { Reach.Kind.CALL, Reach.Kind.MESSAGE, Reach.Kind.EMAIL }) {
      if (kind.is_supported () && kind.is_possible (individual))
        append_item (reach_section, kind.get_label (), kind.get_action_name (), id);
    }
    menu.append_section (null, reach_section);

    var section = new Menu ();
    append_item (section,
                 individual.is_favourite? _("Unmark as Favorite") : _("Mark as Favorite"),
                 "win.toggle-favorite-of", id);
    append_item (section, _("Share as QR Code"), "win.show-qr-code-of", id);
    append_item (section, _("Select"), "win.select-contact", id);
    menu.append_section (null, section);

    var delete_section = new Menu ();
    append_item (delete_section, _("Delete Contact"), "win.delete-contact-of", id);
    menu.append_section (null, delete_section);

    return menu;
  }

  private static void append_item (Menu menu, string label, string action_name, Variant target) {
    var item = new MenuItem (label, null);
    item.set_action_and_target_value (action_name, target);
    menu.append_item (item);
  }
#endif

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

  private void scroll_to_section (uint position) {
    // The list scrolls only as far as it has to for the row to be visible, so
    // move the row up after that, to below the header of its section
    this.list_view.scroll_to (position, Gtk.ListScrollFlags.FOCUS, null);
    unowned var row = this.list_view.get_focus_child ();
    if (row == null)
      return;

    var frames = 0;
    this.list_view.add_tick_callback (() => {
      Graphene.Rect bounds;
      if (row.compute_bounds (this.scrolled_window, out bounds))
        this.scrolled_window.vadjustment.value += bounds.origin.y - HEADER_HEIGHT;
      // The heights of rows that were never shown are a guess at first
      return (++frames < 4)? Source.CONTINUE : Source.REMOVE;
    });
  }

  // The list stays with the row that is at its top edge, and so hides what is
  // sorted in before that: while contacts are loading, the first header and the
  // favorites. Who is at the top wants to see the top.
  private void on_items_changed () {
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
