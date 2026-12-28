/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * What a finger can do with a row of the contact list: a swipe to the right
 * writes a message, one to the left deletes the contact, with a toast that can
 * undo it. A long press (or a right click) opens a menu with that and more.
 *
 * No swipe calls. A quick jerk is enough for a swipe, a "tel:" link may dial
 * at once, and a call can't be taken back.
 *
 * A list gives its rows to other contacts whenever it scrolls or jumps, also
 * while a swipe is still settling or a menu is open. Neither may end up with
 * another contact than the one that was touched. So the id of the contact is
 * in the action itself, and every contact gets new actions: changing the
 * target of an action that is under way would change whom it writes to.
 */
public class Contacts.RowTouch : Object {

  /** The row, with its gestures */
  public Priel.ContextBin widget { get; private set; }

  private unowned Priel.SwipeBin swipe_bin;
  private Individual? individual = null;
  private static MenuModel? placeholder;

  public RowTouch (Gtk.Widget row) {
    var swipe_bin = new Priel.SwipeBin ();
    swipe_bin.child = row;
    this.swipe_bin = swipe_bin;

    this.widget = new Priel.ContextBin ();
    this.widget.child = swipe_bin;
    // Only now, for nobody opens the menus of most rows
    this.widget.setup_menu.connect (update_menu);
  }

  /** Sets who is touched, or null if the row can't be touched */
  public void set_individual (Individual? individual) {
    change_individual (individual);
    // Without a menu a long press does nothing
    if (individual == null)
      this.widget.menu_model = null;
    else if (this.widget.menu_model == null)
      this.widget.menu_model = get_placeholder ();
  }

  /**
   * Call this when the row leaves its contact and may get another one. The
   * menu stays, since making and dropping its widgets for every row that
   * scrolls by is what takes the most time.
   */
  public void release () {
    change_individual (null);
  }

  private void change_individual (Individual? individual) {
    if (this.individual == individual)
      return;

    // The menu is about the one who was there when it opened
    this.widget.popdown ();
    this.individual = individual;
    update ();
  }

  /** Call this when a phone number or an email address came or went */
  public void update () {
    this.swipe_bin.start_action = create_swipe_action (this.individual);
    this.swipe_bin.end_action = create_delete_action (this.individual);
  }

  private void update_menu () {
    this.widget.menu_model = create_menu (this.individual);
  }

  // Never seen: the bin wants a menu to react to a long press, and asks for
  // the one of the contact right before it opens
  private static MenuModel get_placeholder () {
    if (placeholder == null) {
      var menu = new Menu ();
      menu.append (_("Select"), "win.select-contact");
      placeholder = menu;
    }
    return placeholder;
  }

  /** The message to this contact, or null if there is no number or no app for it */
  public static Priel.SwipeAction? create_swipe_action (Individual? individual) {
    var kind = Reach.Kind.MESSAGE;
    if (!kind.is_supported () || !kind.is_possible (individual))
      return null;

    var action = new Priel.SwipeAction ();
    action.title = kind.get_label ();
    action.icon_name = kind.get_icon_name ();
    action.role = Priel.SwipeRole.ACCENT;
    action.action_name = kind.get_action_name ();
    action.action_target = new Variant.string (individual.id);
    return action;
  }

  /** Deletes this contact, or null without one */
  public static Priel.SwipeAction? create_delete_action (Individual? individual) {
    if (individual == null)
      return null;

    var action = new Priel.SwipeAction ();
    action.title = _("Delete");
    action.icon_name = "user-trash-symbolic";
    action.role = Priel.SwipeRole.DESTRUCTIVE;
    action.dismisses = true;
    // A quick jerk is not enough: the undo is gone after a few seconds
    action.requires_distance = true;
    action.action_name = "win.delete-contact-of";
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
