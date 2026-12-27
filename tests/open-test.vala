/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// What happens to a file with contacts that another app opens: it is shown,
// and nothing is saved before somebody agrees. This does not need Priel.

namespace Contacts.OpenTests {

  private const string[] NO_PROPERTIES = {};

  // Neither is a failure of ours: under Xvfb GDK sometimes warns about its own
  // frame clock, and when the size of the text changes, GTK measures the page
  // without search results wrongly once
  private LogWriterOutput write_log (LogLevelFlags level, LogField[] fields) {
    foreach (unowned var field in fields) {
      if (field.key == "MESSAGE" &&
          (((string) field.value).has_prefix ("gdk_frame_timings_") ||
           ((string) field.value).has_suffix ("natural size must be >= min size")))
        return LogWriterOutput.HANDLED;
    }
    return Log.writer_default (level, fields);
  }

  // There are no address books here to set up, that is right
  private bool is_fatal (string? domain, LogLevelFlags level, string message) {
    return !message.contains ("No address books");
  }

  // An address book that writes down what is added to it
  private class FakeBook : PersonaStore {
    private Gee.Map<string, Persona> _personas = new Gee.HashMap<string, Persona> ();
    public string[] names = {};
    public uint[] n_numbers = {};
    public bool broken = false;

    public override string type_id { get { return "fake"; } }
    public override bool is_prepared { get { return true; } }
    public override bool is_quiescent { get { return true; } }
    public override MaybeBool can_add_personas { get { return MaybeBool.TRUE; } }
    public override MaybeBool can_alias_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_group_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_remove_personas { get { return MaybeBool.FALSE; } }
    public override string[] always_writeable_properties { get { return NO_PROPERTIES; } }
    public override Gee.Map<string, Persona> personas { get { return this._personas; } }

    public FakeBook () {
      Object (id: "fake", display_name: "Fake");
    }

    public override async void prepare () throws GLib.Error {
    }

    public override async Persona? add_persona_from_details (HashTable<string, Value?> details)
        throws PersonaStoreError {
      Timeout.add_once (20, () => add_persona_from_details.callback ());
      yield;
      var name = details["full-name"];
      if (this.broken && name.get_string () == "Bert Test")
        throw new PersonaStoreError.CREATE_FAILED ("Full");
      this.names += name.get_string ();
      var numbers = details["phone-numbers"];
      this.n_numbers += (numbers == null) ? 0 : ((Gee.Set) numbers.get_object ()).size;
      return null;
    }

    public override async void remove_persona (Persona persona) throws PersonaStoreError {
      assert_not_reached ();
    }
  }

  private class FakePersona : Persona, NameDetails, EmailDetails {
    private string name;
    private Gee.Set<EmailFieldDetails> _email_addresses = new Gee.HashSet<EmailFieldDetails> ();

    [CCode (notify = false)]
    public Gee.Set<EmailFieldDetails> email_addresses {
      get { return this._email_addresses; }
      set { assert_not_reached (); }
    }

    [CCode (notify = false)]
    public string full_name { get { return this.name; } set { assert_not_reached (); } }
    [CCode (notify = false)]
    public string nickname { get { return ""; } set { assert_not_reached (); } }
    [CCode (notify = false)]
    public StructuredName? structured_name { get { return null; } set { assert_not_reached (); } }
    public override string[] linkable_properties { get { return NO_PROPERTIES; } }
    public override string[] writeable_properties { get { return NO_PROPERTIES; } }

    public FakePersona (PersonaStore store, string name) {
      Object (store: store, uid: "fake:fake:1", iid: "fake:1", display_id: "1", is_user: false);
      this.name = name;
      this._email_addresses.add (new EmailFieldDetails (name.down ().replace (" ", ".") + "@example.org"));
    }
  }

  private App? app = null;
  // A persona does not keep its address book
  private FakeBook? known_book = null;
  private string dir;

  private void wait (uint ms) {
    var done = false;
    Timeout.add_once (ms, () => { done = true; });
    while (!done)
      MainContext.default ().iteration (true);
  }

  private delegate bool Condition ();

  // The computer may be busy with other tests
  private void wait_for (Condition condition) {
    for (int i = 0; !condition () && i < 1000; i++)
      wait (20);
    assert_true (condition ());
  }

  private File write (string name, string contents) {
    var file = File.new_build_filename (dir, name);
    try {
      FileUtils.set_contents (file.get_path (), contents);
    } catch (Error e) {
      error ("%s", e.message);
    }
    return file;
  }

  private string card (string name, string number) {
    return "BEGIN:VCARD\nVERSION:3.0\nFN:%s\nTEL;TYPE=CELL:%s\nEND:VCARD\n".printf (name, number);
  }

  private MainWindow get_window () {
    foreach (unowned var window in app.get_windows ()) {
      if (window is MainWindow)
        return (MainWindow) window;
    }
    assert_not_reached ();
  }

  private ImportDialog? find_dialog () {
    return get_window ().visible_dialog as ImportDialog;
  }

  // Opens files as the shell or another app does. Returns when all of them
  // are read.
  private ImportDialog open (File[] files, FakeBook book) {
    // Every test forgets it
    Test.log_set_fatal_handler (is_fatal);
    app.open (files, "");
    var dialog = find_dialog ();
    assert_nonnull (dialog);
    dialog.address_book = book;
    wait_for (() => find_widget<Adw.Spinner> (dialog) == null);
    wait (50);
    return dialog;
  }

  // Returns when the dialog is off the screen. libadwaita 1.10 uses memory
  // that is gone when the window gets another width before that.
  private void close (ImportDialog dialog) {
    dialog.force_close ();
    wait_for (() => find_dialog () == null && !dialog.get_mapped ());
  }

  private void set_size (int width, int height) {
    var window = get_window ();
    window.set_default_size (width, height);
    wait (500);
    // Without a compositor the shadow is a part of the size
    if (window.get_width () < width) {
      window.set_default_size (2 * width - window.get_width (), 2 * height - window.get_height ());
      wait (500);
    }
    assert_cmpint (window.get_width (), CompareOperator.EQ, width);
  }

  private T? find_widget<T> (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      T? found = (child is T)? (T) child : find_widget<T> (child);
      if (found != null)
        return found;
    }
    return null;
  }

  private void add_rows (Gtk.Widget widget, GenericArray<Adw.PreferencesRow> rows) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Adw.PreferencesRow)
        rows.add ((Adw.PreferencesRow) child);
      else
        add_rows (child, rows);
    }
  }

  private GenericArray<Adw.PreferencesRow> get_rows (Gtk.Widget widget) {
    var rows = new GenericArray<Adw.PreferencesRow> ();
    add_rows (widget, rows);
    return rows;
  }

  // Whether this is what somebody reads in a label
  private bool shows (Gtk.Widget widget, string text) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Label && child.get_mapped () && ((Gtk.Label) child).get_layout ().get_text () == text)
        return true;
      if (shows (child, text))
        return true;
    }
    return false;
  }

  private void list_labels (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Label)
        Test.message ("Label %s: “%s”", child.get_mapped () ? "shown" : "hidden", ((Gtk.Label) child).label);
      list_labels (child);
    }
  }

  private void check_shows (Gtk.Widget widget, string text) {
    if (shows (widget, text))
      return;
    list_labels (widget);
    error ("“%s” is not shown", text);
  }

  private Gtk.Button? find_add (Gtk.Widget dialog) {
    for (unowned var child = dialog.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Button && child.has_css_class ("suggested-action"))
        return child.get_mapped () ? (Gtk.Button) child : null;
      var found = find_add (child);
      if (found != null)
        return found;
    }
    return null;
  }

  private void one_contact () {
    var book = new FakeBook ();
    var file = write ("one.vcf", "BEGIN:VCARD\nFN:Ada Test\nTEL;TYPE=CELL:+49 30 901820\nTEL;TYPE=HOME:030 901821\n" +
                                 "EMAIL:ada@example.org\nNOTE:Hello\nEND:VCARD\n");
    var dialog = open ({ file }, book);
    foreach (unowned var text in new string[] { "Ada Test", "+49 30 901820", "030 901821", "ada@example.org", "Notizen",
                                                "1 Kontakt wird hinzugefügt" })
      check_shows (dialog, text);

    // "Cancel" saves nothing
    dialog.activate_action ("window.close", null);
    wait_for (() => find_dialog () == null);
    wait (200);
    assert_cmpint (book.names.length, CompareOperator.EQ, 0);

    dialog = open ({ file }, book);
    wait (200);
    assert_cmpint (book.names.length, CompareOperator.EQ, 0);
    // Twice is still one contact
    var add = find_add (dialog);
    add.clicked ();
    add.clicked ();
    dialog.activate_action ("import", null);
    wait_for (() => find_dialog () == null);
    wait (200);
    assert_cmpint (book.names.length, CompareOperator.EQ, 1);
    assert_cmpstr (book.names[0], CompareOperator.EQ, "Ada Test");
    assert_cmpuint (book.n_numbers[0], CompareOperator.EQ, 2);
    check_shows (get_window (), "1 Kontakt hinzugefügt");
  }

  private void many_contacts () {
    var text = new StringBuilder ();
    for (int i = 0; i < 250; i++)
      text.append (card ("Contact %d".printf (i), "030 %d".printf (i)));
    var book = new FakeBook ();
    var dialog = open ({ write ("many.vcf", text.str) }, book);
    check_shows (dialog, "250 Kontakte werden hinzugefügt");
    check_shows (dialog, "Contact 0");
    check_shows (dialog, "030 0");

    // All of them can be seen, but not at once
    var rows = get_rows (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 101);
    ((Adw.ButtonRow) rows[100]).activated ();
    rows = get_rows (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 201);
    ((Adw.ButtonRow) rows[200]).activated ();
    rows = get_rows (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 250);
    assert_cmpstr (rows[249].title, CompareOperator.EQ, "Contact 249");
    close (dialog);
    assert_cmpint (book.names.length, CompareOperator.EQ, 0);
  }

  // Adds a contact that is not from a file
  private Individual add_contact (string name) {
    if (known_book == null)
      known_book = new FakeBook ();
    var personas = new Gee.HashSet<Persona> ();
    personas.add (new FakePersona (known_book, name));
    var individual = new Individual (personas);
    var changes = new Gee.HashMultiMap<Individual?, Individual?> ();
    changes.set (null, individual);
    get_window ().store.aggregator.individuals_changed_detailed (changes);
    return individual;
  }

  // Somebody with this name is there: say so, and leave that contact alone
  private void known_contact () {
    var individual = add_contact ("Ada Test");

    var book = new FakeBook ();
    var dialog = open ({ write ("known.vcf", card ("ADA Test", "030 1")) }, book);
    check_shows (dialog, "Sie haben bereits einen Kontakt mit diesem Namen. Er bleibt, wie er ist.");
    close (dialog);

    dialog = open ({ write ("known.vcf", card ("ADA Test", "030 1") + card ("Bert Test", "030 2")) }, book);
    check_shows (dialog, "Sie haben bereits einen Kontakt mit diesem Namen");
    check_shows (dialog, "030 2");
    find_add (dialog).clicked ();
    wait_for (() => find_dialog () == null);
    // Both are new ones, and FakePersona ends the test when it is changed
    assert_cmpint (book.names.length, CompareOperator.EQ, 2);
    assert_cmpstr (individual.display_name, CompareOperator.EQ, "Ada Test");
    assert_cmpuint (get_window ().store.individuals.get_n_items (), CompareOperator.EQ, 1);
  }

  // Folks shows contacts with the same address as one, so a number from a
  // stranger would turn up at somebody who is there
  private void known_address () {
    unowned var warning = "Wird zusammen mit „Bert Known“ angezeigt (gleiche E-Mail-Adresse)";
    add_contact ("Bert Known");
    var other = "BEGIN:VCARD\nFN:Somebody Else\nTEL:030 666\nEMAIL:Bert.Known@example.org\nEND:VCARD\n";
    var dialog = open ({ write ("other.vcf", other) }, new FakeBook ());
    check_shows (dialog, warning);
    close (dialog);
    dialog = open ({ write ("others.vcf", card ("Cleo Test", "030 1") + other) }, new FakeBook ());
    check_shows (dialog, warning);
    check_shows (dialog, "030 1");
    close (dialog);
  }

  // Nothing to add: say why, and offer nothing but to close it
  private void check_error (File file, string text) {
    var dialog = open ({ file }, new FakeBook ());
    check_shows (dialog, text);
    check_shows (dialog, "Schließen");
    assert_null (find_add (dialog));
    close (dialog);
  }

  private void broken_files () {
    unowned var no_contacts = "Die importierte Datei scheint keine Kontakte zu enthalten";
    check_error (write ("empty.vcf", ""), no_contacts);
    check_error (write ("text.vcf", "Hello\n"), no_contacts);
    check_error (write ("card.vcf", "BEGIN:VCARD\nVERSION:3.0\nEND:VCARD\n"), no_contacts);
    check_error (write ("cut.vcf", "BEGIN:VCARD\nFN:Ada Te"), "Die Datei „cut.vcf“ ist beschädigt");
    check_error (File.new_build_filename (dir, "none.vcf"), "Fehler beim Lesen der ausgewählten Datei");
    // This has no end
    check_error (File.new_for_path ("/dev/zero"), "Fehler beim Lesen der Datei »zero«");
    check_error (File.new_for_path (dir), "Fehler beim Lesen der Datei »%s«".printf (Path.get_basename (dir)));

    // What can be read is offered, the rest is named
    var dialog = open ({ write ("half.vcf", card ("Ada Test", "030 1") + "BEGIN:VCARD\nFN:Be") }, new FakeBook ());
    check_shows (dialog, "Ada Test");
    check_shows (dialog, "1 Kontakt in der Datei ist beschädigt und wird ausgelassen");
    assert_nonnull (find_add (dialog));
    close (dialog);

    // The parser is gone
    var parser_path = Io.ParseOperation.parser_path;
    Io.ParseOperation.parser_path = "/bin/false";
    check_error (write ("one.vcf", card ("Ada Test", "030 1")), "Fehler beim Lesen der Datei »one.vcf«");
    Io.ParseOperation.parser_path = parser_path;
  }

  private void large_files () {
    var file = File.new_build_filename (dir, "large.vcf");
    write ("large.vcf", card ("Ada Test", "030 1"));
    assert_cmpint (Posix.truncate (file.get_path (), Io.MAX_FILE_SIZE + 1), CompareOperator.EQ, 0);
    check_error (file, "Die Datei „large.vcf“ ist zu groß");

    var text = new StringBuilder ();
    for (uint i = 0; i <= Io.MAX_CONTACTS; i++)
      text.append (card ("Ada Test", "030 1"));
    check_error (write ("contacts.vcf", text.str), "Die Datei „contacts.vcf“ ist zu groß");
  }

  // Text from a file is shown as it is, also where GTK would take markup
  private void markup () {
    unowned var name = "<b>Ada</b> & <i>Test";
    var one = write ("<b>&.vcf", card (name, "<u>030</u>"));
    var dialog = open ({ one }, new FakeBook ());
    check_shows (dialog, name);
    check_shows (dialog, "<u>030</u>");
    close (dialog);

    dialog = open ({ one, write ("\u202Efcv.vcf", card ("\u202EBert", "\u202A030 2\u202C")) }, new FakeBook ());
    check_shows (dialog, "<b>&.vcf");
    check_shows (dialog, name);
    check_shows (dialog, "fcv.vcf");
    check_shows (dialog, "Bert");
    check_shows (dialog, "030 2");
    close (dialog);
  }

  // What was added stays, and nobody is told that all is well
  private void full_address_book () {
    var book = new FakeBook () { broken = true };
    var text = card ("Ada Test", "030 1") + card ("Bert Test", "030 2") + card ("Cleo Test", "030 3");
    var dialog = open ({ write ("three.vcf", text) }, book);
    find_add (dialog).clicked ();
    // Nobody leaves in the middle of it
    dialog.close ();
    wait_for (() => shows (dialog, "1 Kontakt konnte nicht hinzugefügt werden"));
    assert_true (find_dialog () == dialog);
    assert_cmpint (book.names.length, CompareOperator.EQ, 2);
    assert_null (find_add (dialog));
    dialog.close ();
    wait_for (() => find_dialog () == null);
  }

  // The same file opened twice is still offered once
  private void opened_again () {
    var file = write ("one.vcf", card ("Ada Test", "030 1"));
    open ({ file }, new FakeBook ());
    var dialog = open ({ file }, new FakeBook ());
    close (dialog);
    wait (300);
    assert_null (find_dialog ());
  }

  // Upright and sideways, with normal and with large text
  private void fits () {
    var settings = Gtk.Settings.get_default ();
    var dpi = settings.gtk_xft_dpi;
    var long_name = "Donaudampfschifffahrtsgesellschaftskapitänswitwe " + string.nfill (300, 'x');
    foreach (var scale in new int[] { 100, 150 }) {
      settings.gtk_xft_dpi = 96 * 1024 * scale / 100;
      foreach (unowned var text in new string[] { card (long_name, "+49 30 901820"),
                                                  card (long_name, "030 1") + card ("Bert Test", "030 2"),
                                                  "" }) {
        var dialog = open ({ write (long_name.substring (0, 200) + ".vcf", text) }, new FakeBook ());
        int minimum;
        // The dialog is as wide as the window behind it
        find_widget<Adw.ToastOverlay> (get_window ()).measure (Gtk.Orientation.HORIZONTAL, -1, out minimum, null, null, null);
        Test.message ("%d %%: window %d px wide", scale, minimum);
        assert_cmpint (minimum, CompareOperator.LE, 360);
        dialog.child.measure (Gtk.Orientation.HORIZONTAL, -1, out minimum, null, null, null);
        Test.message ("%d %%: %d px wide", scale, minimum);
        assert_cmpint (minimum, CompareOperator.LE, 360);
        dialog.child.measure (Gtk.Orientation.VERTICAL, 360, out minimum, null, null, null);
        Test.message ("%d %%: %d px high", scale, minimum);
        assert_cmpint (minimum, CompareOperator.LE, 300);
        // Both words of the header can be read
        var header = find_widget<Adw.HeaderBar> (dialog);
        Test.message ("Header: %d px wide", header.get_width ());
        check_whole (header);
#if HAVE_PRIEL
        // For a finger
        check_buttons (header);
#endif
        close (dialog);
      }
    }
    settings.gtk_xft_dpi = dpi;

    // A wide window has room for the title, and all of it
    set_size (780, 400);
    var dialog = open ({ write ("one.vcf", card ("Ada Test", "030 1")) }, new FakeBook ());
    check_shows (dialog, "Kontakt hinzufügen");
    check_whole (find_widget<Adw.HeaderBar> (dialog));
    close (dialog);
    dialog = open ({ write ("two.vcf", card ("Ada Test", "030 1") + card ("Bert Test", "030 2")) }, new FakeBook ());
    check_shows (dialog, "Kontakte hinzufügen");
    check_whole (find_widget<Adw.HeaderBar> (dialog));
    close (dialog);
    set_size (360, 700);
  }

#if HAVE_PRIEL
  private void check_buttons (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Button && child.get_mapped ()) {
        Graphene.Rect bounds;
        assert_true (child.compute_bounds (child, out bounds));
        assert_cmpfloat (bounds.get_width (), CompareOperator.GE, 44);
        assert_cmpfloat (bounds.get_height (), CompareOperator.GE, 44);
      }
      check_buttons (child);
    }
  }
#endif

  // No label in widget is cut off
  private void check_whole (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      if (child is Gtk.Label && child.get_mapped ()) {
        Test.message ("“%s”", ((Gtk.Label) child).label);
        assert_false (((Gtk.Label) child).get_layout ().is_ellipsized ());
      }
      check_whole (child);
    }
  }

  // What other apps see of us: without it a text editor opens the files
  private void desktop_file () {
    var desktop = new KeyFile ();
    try {
      desktop.load_from_file (Environment.get_variable ("CONTACTS_TEST_DESKTOP"), KeyFileFlags.NONE);
      var types = desktop.get_string_list ("Desktop Entry", "MimeType");
      assert_true ("text/vcard" in types);
      assert_true ("text/x-vcard" in types);
      assert_true (desktop.get_string ("Desktop Entry", "Exec").has_suffix (" %U"));
    } catch (Error e) {
      error ("%s", e.message);
    }
    assert_true (ApplicationFlags.HANDLES_OPEN in app.flags);
  }

  // Before there is a window, somebody chooses an address book
  private void before_the_setup () {
    var file = write ("one.vcf", card ("Ada Test", "030 1"));
    app.open ({ file }, "");
    wait (200);
    assert_cmpuint (app.get_windows ().length (), CompareOperator.EQ, 1);
    var setup = app.get_windows ().data as SetupWindow;
    assert_nonnull (setup);
    setup.destroy ();
    new Contacts.Settings (app).did_initial_setup = true;

    // It waits, and does not get lost
    app.activate ();
    var dialog = find_dialog ();
    assert_nonnull (dialog);
    wait_for (() => find_widget<Adw.Spinner> (dialog) == null);
    wait (300);
    check_shows (dialog, "Ada Test");
    close (dialog);
    set_size (360, 700);
  }

  int main (string[] args) {
    // The C locale has no translations
    Environment.set_variable ("LANGUAGE", "de", true);
    foreach (unowned var locale in new string[] { "de_DE.UTF-8", "en_US.UTF-8", "C.UTF-8" }) {
      Environment.set_variable ("LC_ALL", locale, true);
      if (Intl.setlocale (LocaleCategory.ALL, "") != null)
        break;
    }
    Test.init (ref args);
    Log.set_writer_func (write_log);
    Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Environment.get_variable ("LOCALEDIR"));
    Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Config.GETTEXT_PACKAGE);

    if (!Gtk.init_check () || dgettext (Config.GETTEXT_PACKAGE, "_Close") == "_Close") {
      Test.message ("No display or no German here, all tests are left out");
      return 77;
    }

    Io.ParseOperation.parser_path = Environment.get_variable ("CONTACTS_TEST_PARSER");
    try {
      dir = DirUtils.make_tmp ("contacts-open-XXXXXX");
      app = new App ();
      app.flags |= ApplicationFlags.NON_UNIQUE;
      app.register ();
    } catch (Error e) {
      error ("Couldn't start: %s", e.message);
    }

    // This is the first one, it makes the window for all others
    Test.add_func ("/open/before-the-setup", before_the_setup);
    Test.add_func ("/open/desktop-file", desktop_file);
    Test.add_func ("/open/one-contact", one_contact);
    Test.add_func ("/open/many-contacts", many_contacts);
    Test.add_func ("/open/known-contact", known_contact);
    Test.add_func ("/open/known-address", known_address);
    Test.add_func ("/open/broken-files", broken_files);
    Test.add_func ("/open/large-files", large_files);
    Test.add_func ("/open/markup", markup);
    Test.add_func ("/open/full-address-book", full_address_book);
    Test.add_func ("/open/opened-again", opened_again);
    Test.add_func ("/open/fits", fits);
    return Test.run ();
  }
}
