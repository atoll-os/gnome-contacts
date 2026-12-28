/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * Calls and writes to contacts, with whatever app opens the URI.
 *
 * It adds these actions to the window:
 *
 * - `win.call-contact` and `win.message-contact`, `win.email-contact`: the
 *   target is the id of an individual. If there is more than one number or
 *   address, a dialog asks which one.
 * - `win.open-uri`: the target is the URI itself.
 */
public class Contacts.Reach : Object {

  // For Kind.is_supported (). Empty: not known (any more)
  private static bool[] supported;
  private static AppInfoMonitor? app_monitor;

  public enum Kind {
    CALL,
    MESSAGE,
    EMAIL;

    public unowned string get_scheme () {
      switch (this) {
        case CALL: return "tel";
        case MESSAGE: return "sms";
        default: return "mailto";
      }
    }

    public unowned string get_label () {
      switch (this) {
        case CALL: return _("Call");
        case MESSAGE: return _("Message");
        default: return _("Email");
      }
    }

    public unowned string get_icon_name () {
      switch (this) {
        case CALL: return "call-start-symbolic";
        case MESSAGE: return "chat-message-new-symbolic";
        default: return "mail-send-symbolic";
      }
    }

    public unowned string get_action_name () {
      switch (this) {
        case CALL: return "win.call-contact";
        case MESSAGE: return "win.message-contact";
        default: return "win.email-contact";
      }
    }

    /**
     * Whether there is an app that can do it. Finding out reads files, so the
     * answer is kept until an app comes or goes.
     */
    public bool is_supported () {
      if (app_monitor == null) {
        app_monitor = AppInfoMonitor.get ();
        app_monitor.changed.connect (forget_apps);
      }
      if (supported.length == 0)
        supported = { find_app (CALL), find_app (MESSAGE), find_app (EMAIL) };
      return supported[this];
    }

    private static void forget_apps () {
      supported = {};
    }

    private static bool find_app (Kind kind) {
      // In a sandbox the portal knows the apps, we don't
      if (FileUtils.test ("/.flatpak-info", FileTest.EXISTS))
        return true;
      return AppInfo.get_default_for_uri_scheme (kind.get_scheme ()) != null;
    }

    /** Whether it can be done with this contact */
    public bool is_possible (Individual? individual) {
      return individual != null && Way.list (this, individual).length > 0;
    }
  }

  /** A number or an address a contact can be reached at */
  public class Way {
    public string title;
    public string label;
    public string uri;

    private Way (string title, string label, string uri) {
      this.title = title;
      this.label = label;
      this.uri = uri;
    }

    /** All the ways of this kind to reach the individual, the best one first */
    public static GenericArray<Way> list (Kind kind, Individual individual) {
      var ways = new GenericArray<Way> ();

      if (kind == Kind.EMAIL) {
        var emails = new GenericArray<EmailAddress> ();
        foreach (var field in individual.email_addresses)
          emails.add (new EmailAddress.from_field_details (field));
        emails.sort ((a, b) => a.compare (b));
        foreach (var email in emails) {
          if (!email.is_empty)
            add_unique (ways, new Way (email.raw_address,
                                       email.get_email_address_type ().display_name,
                                       email.get_mailto_uri ()));
        }
        return ways;
      }

      var phones = new GenericArray<Phone> ();
      foreach (var field in individual.phone_numbers)
        phones.add (new Phone.from_field_details (field));
      phones.sort ((a, b) => a.compare (b));
      foreach (var phone in phones) {
        if (!phone.is_empty && phone.has_voice)
          add_unique (ways, new Way (phone.raw_number,
                                     phone.get_phone_type ().display_name,
                                     phone.get_uri (kind.get_scheme ())));
      }
      return ways;
    }

    // Linked contacts often have the same number twice
    private static void add_unique (GenericArray<Way> ways, Way way) {
      foreach (unowned var other in ways) {
        if (other.uri == way.uri)
          return;
      }
      ways.add (way);
    }
  }

  private unowned MainWindow window;

  public Reach (MainWindow window) {
    this.window = window;

    foreach (var kind in new Kind[] { Kind.CALL, Kind.MESSAGE, Kind.EMAIL }) {
      var action = new SimpleAction (kind.get_action_name ().substring (4), VariantType.STRING);
      var action_kind = kind;
      action.activate.connect ((target) => {
        var individual = this.window.store.get_individual (target.get_string ());
        if (individual != null)
          reach (action_kind, individual);
      });
      window.add_action (action);
    }

    var open_action = new SimpleAction ("open-uri", VariantType.STRING);
    open_action.activate.connect ((target) => open_uri (target.get_string ()));
    window.add_action (open_action);
  }

  private void reach (Kind kind, Individual individual) {
    var ways = Way.list (kind, individual);
    if (ways.length == 1)
      open_uri (ways[0].uri);
    else if (ways.length > 1)
      present_choice (kind, individual, ways);
  }

  private void present_choice (Kind kind, Individual individual, GenericArray<Way> ways) {
    var dialog = new Adw.Dialog ();
    dialog.title = kind.get_label ();
    dialog.content_width = 360;

    var group = new Adw.PreferencesGroup ();
    // The name as a description: a long one wraps, in the title it would be cut
    group.description = Markup.escape_text (individual.display_name);
    foreach (var way in ways) {
      var row = new Adw.ActionRow ();
      row.use_markup = false;
      row.title = way.title;
      row.subtitle = way.label;
      row.activatable = true;
      row.add_suffix (new Gtk.Image.from_icon_name (kind.get_icon_name ()));
      var uri = way.uri;
      row.activated.connect (() => {
        dialog.close ();
        open_uri (uri);
      });
      group.add (row);
    }

    var page = new Adw.PreferencesPage ();
    page.add (group);
    var toolbar_view = new Adw.ToolbarView ();
    toolbar_view.add_top_bar (new Adw.HeaderBar ());
    toolbar_view.content = page;
    dialog.child = toolbar_view;
    dialog.present (this.window);
  }

  private void open_uri (string uri) {
    var launcher = new Gtk.UriLauncher (uri);
    launcher.launch.begin (this.window, null, (obj, res) => {
      try {
        launcher.launch.end (res);
      } catch (Error e) {
        if (e is Gtk.DialogError.DISMISSED || e is Gtk.DialogError.CANCELLED)
          return;
        // No URI here: the log is no place for a phone number
        warning ("Couldn't open a “%s” URI: %s", Uri.parse_scheme (uri), e.message);
        this.window.add_toast (new Adw.Toast (_("No app could be opened for this")));
      }
    });
  }
}

/**
 * The buttons to call and write to a contact.
 */
public class Contacts.ReachBar : Gtk.Box {

  private Individual individual;
  private ulong phones_id = 0;
  private ulong emails_id = 0;
  private Gee.HashMap<Reach.Kind, Gtk.Button> buttons = new Gee.HashMap<Reach.Kind, Gtk.Button> ();

  public ReachBar (Individual individual) {
    Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 6, homogeneous: true);
    this.individual = individual;
    add_css_class ("contacts-reach-bar");

    foreach (var kind in new Reach.Kind[] { Reach.Kind.CALL, Reach.Kind.MESSAGE, Reach.Kind.EMAIL }) {
      if (kind.is_supported ())
        add_button (kind);
    }

    this.phones_id = individual.notify["phone-numbers"].connect (() => update ());
    this.emails_id = individual.notify["email-addresses"].connect (() => update ());
    update ();
  }

  public override void dispose () {
    if (this.phones_id != 0) {
      this.individual.disconnect (this.phones_id);
      this.individual.disconnect (this.emails_id);
      this.phones_id = this.emails_id = 0;
    }
    base.dispose ();
  }

  private void add_button (Reach.Kind kind) {
    var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
    content.append (new Gtk.Image.from_icon_name (kind.get_icon_name ()));
    var label = new Gtk.Label (kind.get_label ());
    label.ellipsize = Pango.EllipsizeMode.END;
    label.add_css_class ("caption-heading");
    content.append (label);

    var button = new Gtk.Button ();
    button.child = content;
    button.hexpand = true;
    button.action_target = new Variant.string (this.individual.id);
    button.update_property (Gtk.AccessibleProperty.LABEL, kind.get_label ());
    if (kind == Reach.Kind.CALL)
      button.add_css_class ("suggested-action");
    append (button);
    this.buttons[kind] = button;
  }

  private void update () {
    var any_possible = false;
    foreach (var entry in this.buttons.entries) {
      var possible = entry.key.is_possible (this.individual);
      // A button without an action is one that can be switched off
      entry.value.action_name = possible? entry.key.get_action_name () : null;
      entry.value.sensitive = possible;
      any_possible |= possible;
    }
    this.visible = any_possible;
  }
}
