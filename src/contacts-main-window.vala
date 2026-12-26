/*
 * Copyright (C) 2011 Alexander Larsson <alexl@redhat.com>
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

[GtkTemplate (ui = "/org/gnome/Contacts/ui/contacts-main-window.ui")]
public class Contacts.MainWindow : Adw.ApplicationWindow {

  // libadwaita 1.10 looks for the name of the close button of a dialog in the
  // translations of the app
  internal const string[] CLOSE_BUTTON_STRINGS = { N_("Close"), N_("Close the window") };

  private const GLib.ActionEntry[] ACTION_ENTRIES = {
    { "cancel", cancel_action },
    { "new-contact", new_contact },
    { "edit-contact", edit_contact },
    { "edit-contact-save", edit_contact_save },
    { "focus-search", focus_search },
    { "mark-favorite", mark_favorite },
    { "unmark-favorite", unmark_favorite },
    { "cancel-selection", cancel_selection_action },
    { "link-marked-contacts", link_marked_contacts },
    { "delete-marked-contacts", delete_marked_contacts },
    { "export-marked-contacts", export_marked_contacts },
    { "export-selected-contact", export_selected_contact },
    { "show-contact-qr-code", show_contact_qr_code },
    { "unlink-contact", unlink_contact },
    { "delete-contact", delete_contact },
    // These are for a contact in the list, the target is its id
    { "toggle-favorite-of", toggle_favorite_of, "s" },
    { "show-qr-code-of", show_qr_code_of, "s" },
    { "select-contact", select_contact, "s" },
    { "delete-contact-of", delete_contact_of, "s" },
    { "sort-on", null, "s", "'surname'", sort_on_changed },
    { "undo-operation", undo_operation_action, "s" },
  };

  [GtkChild]
  private unowned Adw.NavigationSplitView content_box;
  [GtkChild]
  private unowned Gtk.Stack list_pane_stack;
  [GtkChild]
  private unowned Adw.ToolbarView contact_pane_toolbar;
  [GtkChild]
  private unowned Adw.NavigationPage list_pane_page;
  [GtkChild]
  private unowned Gtk.Widget list_pane;
  [GtkChild]
  private unowned Gtk.Widget empty_page;
  [GtkChild]
  private unowned Gtk.Widget no_results_page;
  private bool contacts_shown = false;
  [GtkChild]
  public unowned Gtk.SearchEntry filter_entry;
  [GtkChild]
  private unowned Adw.Bin contacts_list_container;
  private unowned ContactList contacts_list;

  [GtkChild]
  private unowned Adw.NavigationPage contact_pane_page;
  private ContactPane contact_pane;
  [GtkChild]
  private unowned Adw.HeaderBar right_header;
  [GtkChild]
  private unowned Adw.ToastOverlay toast_overlay;
  [GtkChild]
  private unowned Gtk.Button select_cancel_button;
  [GtkChild]
  private unowned Gtk.MenuButton primary_menu_button;
  [GtkChild]
  private unowned Gtk.Box contact_sheet_buttons;
  [GtkChild]
  private unowned Gtk.MenuButton contact_hamburger_menu_button;
  [GtkChild]
  private unowned Gtk.Button add_button;
  [GtkChild]
  private unowned Adw.Bin top_search_bin;
  [GtkChild]
  private unowned Gtk.Box bottom_bar;
  [GtkChild]
  private unowned Adw.Bin bottom_search_bin;
  [GtkChild]
  private unowned Gtk.Button bottom_add_button;
  [GtkChild]
  private unowned Gtk.Button cancel_button;
  [GtkChild]
  private unowned Gtk.Button done_button;
  [GtkChild]
  private unowned Gtk.Button selection_button;

  [GtkChild]
  private unowned Gtk.Revealer actions_bar;

  public UiState state { get; set; default = UiState.NORMAL; }

  // Window state
  public int window_width { get; set; }
  public int window_height { get; set; }

  public Settings settings { get; construct set; }

  public Store store { get; construct set; }

  // Selection list model
  public ContactSelectionModel selection_model { get; private set; }

  public Contacts.OperationList operations { get; construct set; }

  private Reach reach;
  private AddressBookSync sync;

  // The contacts that are hidden, but not yet deleted
  private GenericArray<DeleteOperation> deletions = new GenericArray<DeleteOperation> ();
  private Adw.Toast? deletions_toast = null;
  // A toast is dismissed when it starts to go away. Its button is still there
  // for so long, in ms.
  private const uint TOAST_HIDE_TIME = 500;
  private uint deletions_src = 0;

  construct {
    // Actions
    add_action_entries (ACTION_ENTRIES, this);
    this.reach = new Reach (this);

    this.sync = new AddressBookSync (eds_source_registry);
    this.sync.failed.connect ((address_book) => {
      add_toast (new Adw.Toast (_("“%s” could not be synced").printf (Markup.escape_text (address_book))));
    });
    var sync_action = new SimpleAction ("sync", null);
    sync_action.activate.connect (() => this.sync.sync.begin ());
    this.sync.bind_property ("available", sync_action, "enabled", BindingFlags.SYNC_CREATE);
    add_action (sync_action);

    // Selection logic
    this.selection_model = new ContactSelectionModel (this.store.individuals);
    bind_property ("state", this.selection_model, "state",
                   BindingFlags.BIDIRECTIONAL | BindingFlags.SYNC_CREATE);
    this.selection_model.selected.selection_changed.connect (on_selection_changed);
    this.selection_model.marked.selection_changed.connect (on_marked_contacts_changed);
    this.selection_model.marked.unselect_all (); // Call here to sync actions

    // Search
    this.filter_entry.set_key_capture_widget (this);

    // State
    this.notify["state"].connect (on_ui_state_changed);

    // Widgets
    create_list_pane ();
    create_contact_pane ();
    MenuSheet.use_when_collapsed (this.primary_menu_button, _("Main Menu"), this.content_box);
    MenuSheet.use_when_collapsed (this.contact_hamburger_menu_button, _("Contact Menu"), this.content_box);
    restore_window_state ();

#if HAVE_PRIEL
    // No header bar buttons for a finger in a wide window. In a UI file the
    // value for this can't be a list of classes
    var wide = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("min-width: 600sp"));
    wide.add_setter (this.content_box, "css-classes", new string[] { "wide" });
    add_breakpoint (wide);

    this.notify["visible-dialog"].connect (update_dialog_buttons);
    this.content_box.notify["css-classes"].connect (update_dialog_buttons);
#endif

    // Make sure we notify in the UI when this is an unstable development build
    if (Config.PROFILE == "development")
        this.add_css_class ("devel");
  }

#if HAVE_PRIEL
  // A dialog is beside the widget with the class for a finger. It has the
  // class as long as that one, also when the window changes with it open.
  private void update_dialog_buttons () {
    if (this.visible_dialog == null)
      return;

    if (this.content_box.has_css_class ("priel-touch"))
      this.visible_dialog.add_css_class ("priel-touch");
    else
      this.visible_dialog.remove_css_class ("priel-touch");
  }
#endif

  public MainWindow (Settings settings,
                     OperationList operations,
                     App app,
                     Store contacts_store) {
    Object (
      application: app,
      operations: operations,
      settings: settings,
      store: contacts_store
    );

    unowned var sort_key = this.settings.sort_on_surname? "surname" : "firstname";
    var sort_action = (SimpleAction) this.lookup_action ("sort-on");
    sort_action.set_state (new Variant.string (sort_key));
  }

  private void restore_window_state () {
    // Apply them
    if (this.settings.window_width > 0 && this.settings.window_height > 0)
      set_default_size (this.settings.window_width, this.settings.window_height);
    this.maximized = this.settings.window_maximized;
    this.fullscreened = this.settings.window_fullscreen;
  }

  private void create_list_pane () {
    var contactslist = new ContactList (this.store, this.selection_model);
    bind_property ("state", contactslist, "state", BindingFlags.BIDIRECTIONAL | BindingFlags.SYNC_CREATE);
#if HAVE_PRIEL
    contactslist.sync_on_pull (this.sync);
#endif
    this.contacts_list = contactslist;
    this.contacts_list_container.set_child (contactslist);
  }

  private void create_contact_pane () {
    this.contact_pane = new ContactPane (this.selection_model, this.store);
    this.contact_pane.visible = true;
    this.contact_pane.hexpand = true;
    this.contact_pane.contacts_linked.connect (contact_pane_contacts_linked_cb);
    this.content_box.bind_property ("collapsed", this.contact_pane, "narrow", BindingFlags.SYNC_CREATE);
    this.contact_pane_toolbar.set_content (this.contact_pane);
    // The page of a narrow window takes the focus when it has slid in
    this.contact_pane_page.shown.connect (focus_contact);
  }

  // In a narrow window the focus is on what to do with the contact, not in its
  // name, where it would be a text cursor
  private void focus_contact () {
    if (this.content_box.collapsed && this.state == UiState.SHOWING &&
        !this.contact_pane.focus_reach_bar ())
      this.contact_sheet_buttons.child_focus (Gtk.DirectionType.TAB_FORWARD);
  }

  /**
   * This shows the contact list on the left. This needs to be called
   * explicitly when contacts are loaded, as the original setup will
   * only show a loading spinner.
   */
  public void show_contact_list () {
    if (this.contacts_shown)
      return;

    this.contacts_shown = true;
    this.store.individuals.items_changed.connect (() => update_list_page ());
    this.store.quiescent.connect (() => update_list_page ());
    update_list_page ();
  }

  private void update_list_page () {
    if (!this.contacts_shown)
      return;

    if (this.store.individuals.get_n_items () > 0)
      show_list_page (this.list_pane);
    else if (this.filter_entry.text != "")
      show_list_page (this.no_results_page);
    else if (this.store.aggregator.is_quiescent) // Else there may be more to come
      show_list_page (this.empty_page);
  }

  private void show_list_page (Gtk.Widget page) {
    if (page == this.list_pane_stack.visible_child)
      return;

    // The last row may have the focus, and be out of the list by now. GTK would
    // give it to the search then, and that opens the on-screen keyboard.
    unowned var focus = get_focus ();
    var take_focus = focus != null &&
        (focus.is_ancestor (this.list_pane_stack) || !focus.is_ancestor (this));
    this.list_pane_stack.visible_child = page;
    if (take_focus && !page.grab_focus ())
      page.child_focus (Gtk.DirectionType.TAB_FORWARD);
  }

  private void on_marked_contacts_changed (Gtk.SelectionModel marked,
                                           uint position,
                                           uint n_changed) {
    var n_selected = marked.get_selection ().get_size ();

    // Update related actions
    unowned var action = lookup_action ("delete-marked-contacts");
    ((SimpleAction) action).set_enabled (n_selected > 0);

    action = lookup_action ("export-marked-contacts");
    ((SimpleAction) action).set_enabled (n_selected > 0);

    action = lookup_action ("link-marked-contacts");
    ((SimpleAction) action).set_enabled (n_selected > 1);

    string left_title = _("Contacts");
    if (this.state == UiState.SELECTING) {
      left_title = ngettext ("%llu Selected", "%llu Selected", (ulong) n_selected)
                                   .printf (n_selected);
    }
    this.list_pane_page.title = left_title;
  }

  private void on_ui_state_changed (Object obj, ParamSpec pspec) {
    // UI when we're not editing of selecting stuff
    this.primary_menu_button.visible
        = (this.state == UiState.NORMAL || this.state == UiState.SHOWING);
    place_search_and_add ();

    // UI when showing a contact
    this.contact_sheet_buttons.visible
      = (this.state == UiState.SHOWING);

    // Selecting UI
    this.select_cancel_button.visible = (this.state == UiState.SELECTING);
    this.selection_button.visible = !(this.state == UiState.SELECTING || this.state.editing ());

    if (this.state != UiState.SELECTING)
      this.list_pane_page.title = _("Contacts");

    // Editing UI
    this.cancel_button.visible
        = this.done_button.visible
        = this.right_header.show_end_title_buttons
        = this.state.editing ();
    this.right_header.show_end_title_buttons = !this.state.editing ();
    if (this.state.editing ()) {
      // Cast is required because Gtk.Button.set_focus_on_click is deprecated and
      // we have to use Gtk.Widget.set_focus_on_click instead
      this.done_button.set_focus_on_click (true);
      // GTK has the word in more languages
      this.done_button.label = (this.state == UiState.CREATING)? _("_Add") : dgettext ("gtk40", "_Save");
    }

    // Allow the back gesture when not browsing
    this.contact_pane_page.can_pop = this.state == UiState.NORMAL ||
                                     this.state == UiState.SHOWING ||
                                     this.state == UiState.SELECTING;

    this.content_box.show_content = this.state == UiState.SHOWING ||
                                    this.state.editing ();

    // Disable when editing a contact
    this.filter_entry.sensitive
        = this.contacts_list.sensitive
        = !this.state.editing ();

    this.actions_bar.reveal_child = (this.state == UiState.SELECTING);
  }

  private void edit_contact (GLib.SimpleAction action, GLib.Variant? parameter)
      requires (get_selected_individual () != null) {

    unowned var selected = get_selected_individual ();
    this.state = UiState.UPDATING;
    var title = _("Editing %s").printf (selected.display_name);
    this.contact_pane_page.title = title;
    show_editor_title ();
    this.contact_pane.edit_contact ();
  }

  private void show_contact_qr_code (GLib.SimpleAction action, GLib.Variant? parameter) {
    unowned var selected = get_selected_individual ();
    var dialog = new QrCodeDialog.for_contact (selected);
    dialog.present (this);
  }

  private void update_favorite_actions (bool favorite) {
    var mark_action = (SimpleAction) lookup_action ("mark-favorite");
    var unmark_action = (SimpleAction) lookup_action ("unmark-favorite");

    mark_action.set_enabled (!favorite);
    unmark_action.set_enabled (favorite);
  }

  private void set_selection_is_favorite (bool favorite)
      requires (get_selected_individual () != null) {

    unowned var selected = get_selected_individual ();
    selected.is_favourite = favorite;

    update_favorite_actions (favorite);
  }

  private void mark_favorite (GLib.SimpleAction action, GLib.Variant? parameter) {
    set_selection_is_favorite (true);
  }

  private void unmark_favorite (GLib.SimpleAction action, GLib.Variant? parameter) {
    set_selection_is_favorite (false);
  }

  [GtkCallback]
  private void on_selection_button_clicked () {
    this.state = UiState.SELECTING;
    var left_title = ngettext ("%d Selected", "%d Selected", 0) .printf (0);
    this.list_pane_page.title = left_title;
  }

  private void unlink_contact (GLib.SimpleAction action, GLib.Variant? parameter)
      requires (get_selected_individual () != null) {

    unowned var selected = get_selected_individual ();
    this.selection_model.selected.unselect_all ();
    this.state = UiState.NORMAL;

    var operation = new UnlinkOperation (this.store, selected);
    this.operations.execute.begin (operation, null, (obj, res) => {
      try {
        this.operations.execute.end (res);
      } catch (GLib.Error e) {
        warning ("Error unlinking individuals: %s", e.message);
      }
    });

    add_toast_for_operation (operation, "win.undo-operation", _("_Undo"));
  }

  private void delete_contact (GLib.SimpleAction action, GLib.Variant? parameter) {
    unowned var individual = this.selection_model.get_selected_individual ();
    if (individual == null)
      return;

    var selection = this.selection_model.selected.get_selection ().copy ();
    this.contact_pane.show_contact (null);
    delete_contacts (selection);
  }

  private void toggle_favorite_of (SimpleAction action, Variant? parameter) {
    var individual = this.store.get_individual (parameter.get_string ());
    if (individual == null)
      return;

    individual.is_favourite = !individual.is_favourite;
    if (individual == get_selected_individual ())
      update_favorite_actions (individual.is_favourite);
  }

  private void show_qr_code_of (SimpleAction action, Variant? parameter) {
    var individual = this.store.get_individual (parameter.get_string ());
    if (individual != null)
      new QrCodeDialog.for_contact (individual).present (this);
  }

  private void select_contact (SimpleAction action, Variant? parameter) {
    var position = this.store.get_position (parameter.get_string ());
    if (position == Gtk.INVALID_LIST_POSITION)
      return;

    this.state = UiState.SELECTING;
    this.selection_model.marked.select_item (position, false);
  }

  private void delete_contact_of (SimpleAction action, Variant? parameter) {
    var position = this.store.get_position (parameter.get_string ());
    if (position == Gtk.INVALID_LIST_POSITION)
      return;

    var selection = new Gtk.Bitset.empty ();
    selection.add (position);
    delete_contacts (selection);
  }

  private void sort_on_changed (SimpleAction action, GLib.Variant? new_state) {
    unowned var sort_key = new_state.get_string ();
    this.settings.sort_on_surname = (sort_key == "surname");
    action.set_state (new_state);
  }

  private void undo_operation_action (SimpleAction action, GLib.Variant? parameter) {
    unowned var uuid = parameter.get_string ();
    this.operations.undo_operation.begin (uuid, (obj, res) => {
      try {
        this.operations.undo_operation.end (res);
      } catch (GLib.Error e) {
        warning ("Couldn't undo operation '%s': %s", uuid, e.message);
      }
    });
  }

  private void edit_contact_save (SimpleAction action, GLib.Variant? parameter) {
    if (this.state != UiState.CREATING && this.state != UiState.UPDATING)
      return;

    if (this.state == UiState.CREATING) {
      this.state = UiState.NORMAL;
    } else {
      this.state = UiState.SHOWING;
    }
    this.contact_pane.stop_editing (false);
    focus_contact ();
    this.contacts_list.scroll_to_selected ();

    this.contact_pane_page.title = _("Select a Contact");
    this.right_header.show_title = false;
  }

  // Action that tries to handle generally canceling something, e.g. when pressing Escape
  private void cancel_action (SimpleAction action, GLib.Variant? parameter) {
    switch (this.state) {
      case UiState.CREATING:
      case UiState.UPDATING:
        edit_contact_cancel ();
        break;
      case UiState.SELECTING:
        cancel_selection_action (null, null);
        break;
      default:
        // Do nothing
        break;
    }
  }

  private void edit_contact_cancel ()
      requires (this.state == UiState.CREATING || this.state == UiState.UPDATING) {

    if (this.state == UiState.CREATING) {
      this.state = UiState.NORMAL;
    } else {
      this.state = UiState.SHOWING;
    }
    this.contact_pane.stop_editing (true);
    focus_contact ();
    this.contacts_list.scroll_to_selected ();

    this.contact_pane_page.title = _("Select a Contact");
    this.right_header.show_title = false;
  }

  private void focus_search (SimpleAction action, GLib.Variant? parameter) {
    this.filter_entry.grab_focus ();
    this.filter_entry.select_region (0, -1);
  }

  public void new_contact (GLib.SimpleAction action, GLib.Variant? parameter) {
    create_contact (new Contact.empty ());
  }

  /** Opens the editor for @contact, which is not saved yet */
  public void create_contact (Contact contact) {
    if (this.state == UiState.UPDATING || this.state == UiState.CREATING)
      return;

    this.selection_model.selected.unselect_all ();
    this.state = UiState.CREATING;

    this.contact_pane_page.title = _("New Contact");
    show_editor_title ();

    this.contact_pane.new_contact (contact);
    this.content_box.show_content = true;
  }

  [GtkCallback]
  private void filter_entry_search_stopped (Gtk.SearchEntry entry) {
    this.filter_entry.delete_text (0, -1);
  }

  private void place_search_and_add () {
    var collapsed = this.content_box.collapsed;
    var can_add = (this.state == UiState.NORMAL || this.state == UiState.SHOWING);

    this.add_button.visible = can_add && !collapsed;
    this.bottom_add_button.visible = can_add;
    this.top_search_bin.visible = !collapsed;
    this.bottom_bar.visible = collapsed;

    unowned var bin = collapsed? this.bottom_search_bin : this.top_search_bin;
    if (this.filter_entry.get_parent () != bin) {
      Gtk.Widget entry = this.filter_entry;
      ((Adw.Bin) entry.get_parent ()).child = null;
      bin.child = entry;
    }
  }

  // Between the two buttons there is no room for it in a narrow window
  private void show_editor_title () {
    this.right_header.show_title = this.state.editing () && !this.content_box.collapsed;
  }

  [GtkCallback]
  private void on_collapsed () {
    show_editor_title ();
    place_search_and_add ();
    // The search has a finger's size, and a toast has its place above it
    if (this.content_box.collapsed) {
      this.add_css_class ("narrow");
      this.toast_overlay.add_css_class ("narrow");
    } else {
      this.remove_css_class ("narrow");
      this.toast_overlay.remove_css_class ("narrow");
    }

    // If we're not showing a contact or in selection mode, we want to show the
    // sidebar on fold
    var show_content = this.state != UiState.NORMAL &&
                       this.state != UiState.SELECTING;
    this.content_box.show_content = show_content;
  }

  [GtkCallback]
  private void on_show_content () {
    if (this.content_box.collapsed &&
        !this.content_box.show_content)
      this.selection_model.selected.unselect_all ();
  }

  public void show_search (string query) {
    this.filter_entry.set_text (query);
  }

  private void cancel_selection_action (SimpleAction? action, GLib.Variant? parameter) {
    this.selection_model.marked.unselect_all ();
    if (this.selection_model.selected.get_selected () != Gtk.INVALID_LIST_POSITION) {
      this.state = UiState.SHOWING;
    } else {
      this.state = UiState.NORMAL;
    }
  }

  public override bool close_request () {
    // Clear the contacts so any changed information is stored
    this.contact_pane.show_contact (null);

    this.settings.window_width = this.default_width;
    this.settings.window_height = this.default_height;
    this.settings.window_maximized = this.maximized;
    this.settings.window_fullscreen = this.fullscreened;

    return base.close_request ();
  }

  public async bool navigation_request () {
    if (!contact_pane.on_edit_mode)
      return true;

    var dialog = new Adw.AlertDialog (_("Discard changes?"),
                                      _("Changes which are not saved will be permanently lost."));
    dialog.add_response ("cancel", _("_Cancel"));
    dialog.add_response ("discard", _("_Discard"));
    dialog.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
    dialog.set_close_response ("cancel");

    string response = yield dialog.choose (this, null);

    if (response == "discard") {
      activate_action ("cancel", null);
      return true;
    } else {
      return false;
    }
  }

  private void on_selection_changed (Gtk.SelectionModel marked,
                                     uint position,
                                     uint n_changed) {
    unowned var selected = get_selected_individual ();

    // Update related actions
    unowned var unlink_action = lookup_action ("unlink-contact");
    ((SimpleAction) unlink_action).set_enabled (selected != null && selected.personas.size > 1);

    if (this.state == UiState.SELECTING) {
      // We really want to treat selection mode specially
      return;
    } else {
      show_contact (selected);
    }
  }

  private void show_contact (Folks.Individual? selected) {
      // This is a page that slides in, or one with another contact. The state
      // brings it in, so that it's known when the page is there.
      var was_shown = this.content_box.show_content;
      this.contact_pane.show_contact (selected);

      // clearing right_header
      this.contact_pane_page.title = _("Select a Contact");
      this.right_header.show_title = false;
      if (selected != null) {
        update_favorite_actions (selected.is_favourite);
      }
      this.state = selected != null ? UiState.SHOWING : UiState.NORMAL;
      if (was_shown)
        focus_contact ();
  }

  private void link_marked_contacts (GLib.SimpleAction action, GLib.Variant? parameter) {
    // Take a copy since we'll unselect everything later and build the list of
    // individuals
    var selection = this.selection_model.marked.get_selection ().copy ();
    var list = bitset_to_individuals (this.selection_model.marked, selection);

    // Go back to normal state as much as possible, and hide the contacts that
    // will be linked together
    this.selection_model.selected.unselect_all ();
    this.selection_model.marked.unselect_all ();
    foreach (var individual in list)
      this.store.manual_filter.add_individual (individual);
    this.contact_pane.show_contact (null);
    this.state = UiState.NORMAL;

    // Perform the operation
    var operation = new LinkOperation (this.store, list);
    this.operations.execute.begin (operation, null, (obj, res) => {
      try {
        this.operations.execute.end (res);
      } catch (GLib.Error e) {
        warning ("Error linking individuals: %s", e.message);
      }
    });

    add_toast_for_operation (operation, "win.undo-operation", _("_Undo"));
  }

  private void delete_marked_contacts (GLib.SimpleAction action, GLib.Variant? parameter) {
    if (this.state != UiState.SELECTING)
      return;

    var selection = this.selection_model.marked.get_selection ().copy ();
    delete_contacts (selection);
  }

  private void delete_contacts (Gtk.Bitset selection) {
    var individuals = bitset_to_individuals (this.store.individuals, selection);

    // Go back to normal state as much as possible, and hide the contacts that
    // will be deleted
    this.selection_model.selected.unselect_all ();
    this.selection_model.marked.unselect_all ();
    foreach (var individual in individuals)
      this.store.manual_filter.add_individual (individual);
    this.contact_pane.show_contact (null);
    this.state = UiState.NORMAL;

    // NOTE: this isn't reversable, so it only happens once the toast is gone
    var op = new DeleteOperation (individuals);
    var cancellable = new Cancellable ();
    cancellable.cancelled.connect ((c) => {
      foreach (var individual in individuals)
        this.store.manual_filter.remove_individual (individual);
    });
    this.operations.hold (op, cancellable);
    this.deletions.add (op);
    show_deletions_toast ();
  }

  // One toast for all contacts that can still be brought back. Several toasts
  // would be shown one after the other, the last one long after its deletion.
  private void show_deletions_toast () {
    // Those of a toast that is just going away can be brought back with this one
    if (this.deletions_src != 0) {
      Source.remove (this.deletions_src);
      this.deletions_src = 0;
    }

    if (this.deletions_toast == null) {
      this.deletions_toast = new Adw.Toast ("");
      this.deletions_toast.button_label = _("_Undo");
      this.deletions_toast.priority = Adw.ToastPriority.HIGH;
      this.deletions_toast.button_clicked.connect (undo_deletions);
      this.deletions_toast.dismissed.connect (() => {
        this.deletions_toast = null;
        this.deletions_src = Timeout.add_once (TOAST_HIDE_TIME, execute_deletions);
      });
    }

    int n_individuals = 0;
    foreach (unowned var op in this.deletions)
      n_individuals += op.individuals.size;
    // With large text a phone has room for one word next to "Undo"
    if (get_width () < Adw.LengthUnit.SP.to_px (300, get_settings ()))
      /* Translators: Contacts were deleted. One short word */
      this.deletions_toast.title = _("Deleted");
    else
      this.deletions_toast.title = DeleteOperation.describe (n_individuals);

    // If it's on the screen already, this gives it its full time again
    this.toast_overlay.add_toast (this.deletions_toast);
  }

  private void undo_deletions () {
    var ops = this.deletions;
    this.deletions = new GenericArray<DeleteOperation> ();
    foreach (unowned var op in ops) {
      this.operations.cancel_operation.begin (op.uuid, (obj, res) => {
        try {
          this.operations.cancel_operation.end (res);
        } catch (GLib.Error e) {
          warning ("Couldn't cancel operation: %s", e.message);
        }
      });
    }
  }

  private void execute_deletions () {
    var ops = this.deletions;
    this.deletions = new GenericArray<DeleteOperation> ();
    this.deletions_src = 0;
    foreach (unowned var op in ops)
      execute_deletion.begin (op);
  }

  private async void execute_deletion (DeleteOperation op) {
    try {
      yield this.operations.execute_held (op.uuid);
    } catch (GLib.Error e) {
      warning ("Error removing individuals: %s", e.message);
    }
    // What could not be deleted is still there, and has to be seen
    foreach (var individual in op.individuals)
      this.store.manual_filter.remove_individual (individual);
  }

  private void contact_pane_contacts_linked_cb (LinkOperation operation) {
    add_toast_for_operation (operation, "win.undo-operation", _("_Undo"));

    this.operations.execute.begin (operation, null, (obj, res) => {
      try {
        this.operations.execute.end (res);
      } catch (GLib.Error e) {
        warning ("Error linking individuals: %s", e.message);
      }
    });
  }

  public void add_toast (owned Adw.Toast toast) {
    this.toast_overlay.add_toast ((owned) toast);
  }

  private Adw.Toast add_toast_for_operation (Operation operation,
                                             string? action_name = null,
                                             string? action_label = null) {
    var toast = new Adw.Toast (operation.description);
    if (action_name != null) {
      toast.set_button_label (action_label);
      toast.action_name = action_name;
      toast.action_target = operation.uuid;
    }
    this.toast_overlay.add_toast (toast);
    return toast;
  }

  private void export_selected_contact (GLib.SimpleAction action, GLib.Variant? parameter) {
    unowned var selected = get_selected_individual ();
    var individuals = new Gee.ArrayList<Individual> ();
    individuals.add(selected);
    export_individuals (individuals);
  }

  private void export_marked_contacts (GLib.SimpleAction action, GLib.Variant? parameter) {
    // Take a copy, since we'll unselect everything later
    var selection = this.selection_model.marked.get_selection ().copy ();

    // Go back to normal state as much as possible
    this.selection_model.selected.unselect_all ();
    this.selection_model.marked.unselect_all ();
    this.state = UiState.NORMAL;

    var individuals = bitset_to_individuals (this.store.individuals, selection);
    export_individuals (individuals);
  }


  public void export_individuals (Gee.List<Individual> individuals) {
    // Open up a file chooser
    var file_dialog = new Gtk.FileDialog ();
    file_dialog.title = _("Export to file");
    file_dialog.accept_label = _("_Export");
    if (individuals.size == 1) {
      file_dialog.set_initial_name (
        "%s.vcf".printf(
          new Contact.for_individual(individuals[0]).fetch_display_name ()
        )
      );
    } else {
      file_dialog.set_initial_name (_("contacts.vcf"));
    }
    file_dialog.modal = true;
    file_dialog.save.begin (this, null, (obj, response) => {
      try {
        var file = file_dialog.save.end (response);

        // Do the actual export
        OutputStream filestream = null;
        try {
          filestream = file.replace (null, false, FileCreateFlags.NONE);
        } catch (Error err) {
          warning ("Couldn't create file: %s", err.message);
          return;
        }

        var op = new Io.VCardExportOperation (individuals, filestream);
        this.operations.execute.begin (op, null, (obj, res) => {
          try {
            this.operations.execute.end (res);
            filestream.close ();
          } catch (Error e) {
            warning ("ERROR: %s", e.message);
          }
        });

        add_toast_for_operation (op);
      } catch (Error error) {
        switch (error.code) {
          case Gtk.DialogError.CANCELLED:
          case Gtk.DialogError.DISMISSED:
            debug ("Dismissed opening file: %s", error.message);
            break;
          case Gtk.DialogError.FAILED:
          default:
            warning ("Could not open file: %s", error.message);
            break;
        }
      }
    });
  }

  // Little helper
  private Gee.LinkedList<Individual> bitset_to_individuals (GLib.ListModel model,
                                                            Gtk.Bitset bitset) {
    var list = new Gee.LinkedList<Individual> ();

    var iter = Gtk.BitsetIter ();
    uint index;
    if (!iter.init_first (bitset, out index))
      return list;

    do {
      list.add ((Individual) model.get_item (index));
    } while (iter.next (out index));

    return list;
  }

  [GtkCallback]
  private void filter_entry_changed (Gtk.Editable editable) {
    unowned var query = this.store.query_filter.query as SimpleQuery;
    query.query_string = this.filter_entry.text;
    update_list_page ();
  }

  private unowned Individual? get_selected_individual () {
    return (Individual?) this.selection_model.selected.get_selected_item ();
  }
}
