/*
 * Copyright (C) 2023 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

[GtkTemplate (ui = "/org/gnome/Contacts/ui/contacts-import-dialog.ui")]
public class Contacts.ImportDialog : Adw.Dialog {

  // Thousands of rows at once would take long, and nobody reads them
  private const uint MAX_ROWS = 100;

  [GtkChild]
  private unowned Gtk.Button cancel_button;

  [GtkChild]
  private unowned Gtk.Button add_button;

  [GtkChild]
  private unowned Adw.PreferencesPage page;

  /** Emitted when all contacts were added */
  public signal void imported (Operation operation);

  public ListModel files { get; construct set; }
  private GLib.ListStore parsed_results;
  private Gtk.FlattenListModel parsed_list;

  public Store contacts_store { get; construct set; }

  /** Where the contacts go, or null for the primary address book */
  public PersonaStore? address_book { get; set; default = null; }

  // The names of all contacts that are there already
  private Gee.Set<string> known_names;
  private Gee.Map<string, string> known_emails;

  private Cancellable cancellable = new Cancellable ();

  construct {
    this.parsed_results = new GLib.ListStore (typeof(ListModel));
    this.parsed_list = new Gtk.FlattenListModel (this.parsed_results);


    this.closed.connect (() => this.cancellable.cancel ());
    handle_files.begin ();
  }

  static construct {
    install_action ("import", null, (Gtk.WidgetActionActivateFunc) action_import);
  }

  public ImportDialog (Store contacts_store,
                       ListModel files) {
    Object (contacts_store: contacts_store, files: files);
  }

  // One after the other, each takes a process of its own
  private async void handle_files () {
    action_set_enabled ("import", false);
    this.page.description = _("Processing contacts...");
    var waiting = new Adw.PreferencesGroup ();
    waiting.add (new Adw.Spinner ());
    this.page.add (waiting);

    // The app may have been started for these files
    yield this.contacts_store.wait_until_loaded ();
    this.known_names = this.contacts_store.get_names ();
    this.known_emails = this.contacts_store.get_names_for_email ();
    this.page.remove (waiting);
    if (this.cancellable.is_cancelled ())
      return;

    var n_files = this.files.get_n_items ();
    for (uint i = 0; i < n_files; i++) {
      yield handle_file ((File) this.files.get_item (i), n_files > 1);
      if (this.cancellable.is_cancelled ())
        return;
    }

    uint n_contacts = this.parsed_list.get_n_items ();
    if (n_contacts == 0) {
      this.page.description = "";
      show_only_close ();
      return;
    }

    action_set_enabled ("import", true);
    this.title = ngettext ("Add Contact", "Add Contacts", n_contacts);
    this.page.description =
        ngettext ("%u contact will be added",
                  "%u contacts will be added",
                  n_contacts).printf (n_contacts);
  }

  private void show_only_close () {
    action_set_enabled ("import", false);
    this.add_button.visible = false;
    this.cancel_button.label = _("_Close");
  }

  private async void handle_file (File file, bool show_header) {
    // Show a section per file in the dialog
    var group = new Adw.PreferencesGroup ();
    this.page.add (group);

    // Show a loading spinner while busy
    var spinner = new Adw.Spinner ();
    group.add (spinner);

    // Get the file's display name
    var file_name = "";
    try {
      var file_info = yield file.query_info_async (FileAttribute.STANDARD_DISPLAY_NAME,
                                                   FileQueryInfoFlags.NONE,
                                                   Priority.DEFAULT,
                                                   this.cancellable);
      file_name = ForeignText.clean_line (file_info.get_display_name ());
    } catch (GLib.Error err) {
      debug ("Couldn't get the name of a file: %s", err.message);
      group.remove (spinner);
      add_error (group, _("An error occurred reading the selected file"));
      return;
    }

    if (show_header)
      group.title = Markup.escape_text (file_name);

    // Now, parse the data
    var parse_op = new Io.ParseOperation (file, this.cancellable);
    try {
      yield parse_op.execute ();
    } catch (GLib.Error err) {
      debug ("Couldn't parse file: %s", err.message);
      group.remove (spinner);
      if (err is Io.ParseError.TOO_LARGE)
        add_error (group, _("The file “%s” is too large").printf (file_name));
      else
        add_error (group, _("An error occurred reading the file '%s'").printf (file_name));
      return;
    }
    group.remove (spinner);

    var parsed = parse_op.parsed;
    uint n_parsed = parsed.get_n_items ();
    if (n_parsed == 0) {
      if (parse_op.n_broken > 0)
        add_error (group, _("The file “%s” is damaged").printf (file_name));
      else
        add_error (group, _("The imported file does not seem to contain any contacts"));
      return;
    }

    this.parsed_results.append (parsed);
    if (parse_op.n_broken > 0) {
      group.description = ngettext ("%u contact in the file is damaged and will be left out",
                                    "%u contacts in the file are damaged and will be left out",
                                    parse_op.n_broken).printf (parse_op.n_broken);
    } else if (show_header) {
      group.description = ngettext ("Found %u contact",
                                    "Found %u contacts",
                                    n_parsed).printf (n_parsed);
    }

    if (n_parsed == 1 && !show_header)
      add_contact_details (group, (Contact) parsed.get_item (0));
    else
      add_contact_rows (group, parsed, 0);
  }

  // What is in the file is text and no markup, also when it looks like it
  private Adw.ActionRow create_row (string title, string subtitle) {
    var row = new Adw.ActionRow ();
    row.use_markup = false;
    row.title = title;
    row.subtitle = subtitle;
    return row;
  }

  private bool is_known (Contact contact) {
    return contact.display_name.casefold () in this.known_names;
  }

  // Whoever knows somebody's email address can write a contact that shows up
  // as a part of theirs, with another number. So say it before it is added.
  private string? describe_merge (EmailAddress email) {
    var name = this.known_emails[email.raw_address.casefold ()];
    if (name == null)
      return null;
    return _("Will be shown together with “%s”, who has the same email address").printf (name);
  }

  private string? find_merge (Contact contact) {
    unowned var chunk = contact.get_most_relevant_chunk ("email-addresses") as EmailAddressesChunk;
    for (uint i = 0; chunk != null && i < chunk.get_n_items (); i++) {
      var merge = describe_merge ((EmailAddress) chunk.get_item (i));
      if (merge != null)
        return merge;
    }
    return null;
  }

  private string[] get_numbers (Contact contact) {
    string[] numbers = {};
    unowned var chunk = contact.get_most_relevant_chunk ("phone-numbers") as PhonesChunk;
    for (uint i = 0; chunk != null && i < chunk.get_n_items (); i++) {
      var phone = (Phone) chunk.get_item (i);
      if (!phone.is_empty)
        numbers += phone.raw_number;
    }
    return numbers;
  }

  // Everything that will be saved of a single contact
  private void add_contact_details (Adw.PreferencesGroup group, Contact contact) {
    // Adding never changes a contact that is there, but it may be the same one
    group.add (create_row (contact.display_name,
                           is_known (contact) ? _("You already have a contact with this name. It stays as it is.") : ""));

    var others = new GenericArray<string> ();
    for (uint i = 0; i < contact.get_n_items (); i++) {
      var chunk = (Chunk) contact.get_item (i);
      if (chunk.is_empty)
        continue;

      if (chunk is PhonesChunk || chunk is EmailAddressesChunk) {
        uint n_rows = 0;
        unowned var values = (BinChunk) chunk;
        for (uint j = 0; j < values.get_n_items (); j++) {
          var child = (BinChunkChild) values.get_item (j);
          if (child.is_empty)
            continue;
          if (n_rows == MAX_ROWS) {
            others.add (chunk.display_name);
            break;
          }
          if (child is Phone)
            group.add (create_row (((Phone) child).raw_number, ((Phone) child).get_phone_type ().display_name));
          else
            group.add (create_row (((EmailAddress) child).raw_address,
                                   describe_merge ((EmailAddress) child) ?? _("Email")));
          n_rows++;
        }
      } else if (!(chunk is FullNameChunk) && !(chunk is StructuredNameChunk)) {
        others.add (chunk.display_name);
      }
    }

    if (others.length > 0)
      group.add (create_row (_("More in the file"), string.joinv (", ", others.data)));
  }

  // A row per contact, starting with the one at position
  private void add_contact_rows (Adw.PreferencesGroup group, ListModel contacts, uint position) {
    uint n_contacts = contacts.get_n_items ();
    uint end = uint.min (position + MAX_ROWS, n_contacts);
    for (uint i = position; i < end; i++) {
      var contact = (Contact) contacts.get_item (i);
      var numbers = get_numbers (contact);
      var subtitle = (numbers.length > 0) ? numbers[0] : "";
      if (is_known (contact))
        subtitle = _("You already have a contact with this name");
      subtitle = find_merge (contact) ?? subtitle;
      group.add (create_row (contact.display_name, subtitle));
    }

    if (end < n_contacts) {
      var more = new Adw.ButtonRow ();
      more.title = _("_Show More");
      more.use_underline = true;
      more.activated.connect (() => {
        group.remove (more);
        add_contact_rows (group, contacts, end);
      });
      group.add (more);
    }
  }

  private void add_error (Adw.PreferencesGroup group, string error) {
    var label = new Gtk.Label (error);
    label.wrap = true;
    label.wrap_mode = Pango.WrapMode.WORD_CHAR;
    label.justify = Gtk.Justification.CENTER;
    label.margin_bottom = 12;
    label.add_css_class ("error");
    group.add (label);
    group.update_state (Gtk.AccessibleState.INVALID, Gtk.AccessibleInvalidState.TRUE);
    group.update_relation (Gtk.AccessibleRelation.ERROR_MESSAGE, label, null);
    group.announce (error, Gtk.AccessibleAnnouncementPriority.MEDIUM);
  }

  private void action_import (string action_name, Variant? param) {
    import.begin ();
  }

  private async void import () {
    // Once is enough, and somebody who leaves now would not know what was added
    action_set_enabled ("import", false);
    this.cancel_button.sensitive = false;
    this.can_close = false;
    this.page.description = _("Adding contacts…");

    uint n_contacts = this.parsed_list.get_n_items ();
    uint n_failed = n_contacts;
    // There may be none, see the preferences
    var address_book = this.address_book ?? this.contacts_store.aggregator.primary_store;
    if (address_book != null) {
      var import_op = new ImportOperation (address_book, this.parsed_list);
      try {
        yield import_op.execute ();
        n_failed = import_op.n_failed;
      } catch (GLib.Error err) {
        warning ("Couldn't import contacts: %s", err.message);
      }
      if (n_failed == 0)
        imported (import_op);
    }

    this.can_close = true;
    if (n_failed == 0) {
      close ();
      return;
    }

    // Trying again would add the others twice
    this.cancel_button.sensitive = true;
    show_only_close ();
    this.page.description =
        ngettext ("%u contact could not be added",
                  "%u contacts could not be added",
                  n_failed).printf (n_failed);
    announce (this.page.description, Gtk.AccessibleAnnouncementPriority.HIGH);
  }
}
