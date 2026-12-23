/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * What a finger can do with a row of the contact list: a swipe calls or
 * writes, a long press (or a right click) opens a menu with that and more.
 *
 * A list gives its rows to other contacts whenever it scrolls or jumps, also
 * while a swipe is still settling or a menu is open. Neither may end up with
 * another contact than the one that was touched. So the id of the contact is
 * in the action itself, and every contact gets new actions: changing the
 * target of an action that is under way would change whom it calls.
 */
public class Contacts.RowTouch : Object {

  /** The row, with its gestures */
  public Priel.ContextBin widget { get; private set; }

  private unowned Priel.SwipeBin swipe_bin;
  private Individual? individual = null;

  public RowTouch (Gtk.Widget row) {
    var swipe_bin = new Priel.SwipeBin ();
    swipe_bin.child = row;
    this.swipe_bin = swipe_bin;

    this.widget = new Priel.ContextBin ();
    this.widget.child = swipe_bin;
    // Right before it opens, as a favorite may have changed since
    this.widget.setup_menu.connect (update_menu);
  }

  /** Sets who is touched, or null if the row can't be touched */
  public void set_individual (Individual? individual) {
    // The menu is about the one who was there when it opened
    if (this.individual != individual)
      this.widget.popdown ();

    this.individual = individual;
    update ();
  }

  /** Call this when a phone number or an email address came or went */
  public void update () {
    this.swipe_bin.start_action = create_swipe_action (this.individual, Reach.Kind.CALL,
                                                       Priel.SwipeRole.SUCCESS);
    this.swipe_bin.end_action = create_swipe_action (this.individual, Reach.Kind.MESSAGE,
                                                     Priel.SwipeRole.ACCENT);
    update_menu ();
  }

  private void update_menu () {
    this.widget.menu_model = create_menu (this.individual);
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

  /** The menu for this contact. It is empty without one: then nothing opens. */
  public static Menu create_menu (Individual? individual) {
    var menu = new Menu ();
    if (individual == null)
      return menu;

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
}
