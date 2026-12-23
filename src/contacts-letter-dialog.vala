/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * Shows the sections of a list, to jump to one of them.
 */
public class Contacts.LetterDialog : Adw.Dialog {

  public signal void chosen (uint position);

  private Adw.WrapBox box;

  construct {
    this.title = _("Jump to");
    this.content_width = 360;

    this.box = new Adw.WrapBox ();
    this.box.child_spacing = 6;
    this.box.line_spacing = 6;
    this.box.margin_start = this.box.margin_end = 12;
    this.box.margin_top = 6;
    this.box.margin_bottom = 18;

    var scrolled_window = new Gtk.ScrolledWindow ();
    scrolled_window.hscrollbar_policy = Gtk.PolicyType.NEVER;
    scrolled_window.propagate_natural_height = true;
    scrolled_window.child = this.box;

    var toolbar_view = new Adw.ToolbarView ();
    toolbar_view.add_top_bar (new Adw.HeaderBar ());
    toolbar_view.content = scrolled_window;
    this.child = toolbar_view;
  }

  public void add_section (string label, uint position) {
    var button = new Gtk.Button.with_label (label);
    button.add_css_class ("contacts-letter-button");
    button.clicked.connect (() => {
      close ();
      chosen (position);
    });
    this.box.append (button);
  }
}
