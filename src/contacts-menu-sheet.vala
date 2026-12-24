/*
 * Copyright (C) 2026 The Atoll authors
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * The menus of the header bars. In a narrow window they are a sheet at the
 * bottom, with rows that are tall enough for fingers. In a wide one they stay
 * popovers. Without Priel there are no sheets.
 */
namespace Contacts.MenuSheet {

  // There is seldom a keyboard with a narrow window
  private const string[] LEFT_OUT = { "app.shortcuts" };

  /** Opens the menu of @button in a sheet with this title while @view is collapsed */
  public void use_when_collapsed (Gtk.MenuButton button, string title, Adw.NavigationSplitView view) {
#if HAVE_PRIEL
    var model = button.menu_model;

    // GTK calls this before each opening. Without a menu the button leaves it to us.
    button.set_create_popup_func ((button) => {
      if (!view.collapsed) {
        if (button.menu_model == null)
          button.menu_model = model;
        return;
      }

      button.menu_model = null;
      var sheet = new Priel.MenuSheet (copy_model (model));
      sheet.title = title;
      sheet.closed.connect (() => button.popdown ());
      sheet.present (button);
    });
#endif
  }

  /** The same menu without the entries that a sheet has no use for */
  public Menu copy_model (MenuModel model) {
    var copy = new Menu ();

    for (int i = 0; i < model.get_n_items (); i++) {
      string? action = null;
      model.get_item_attribute (i, Menu.ATTRIBUTE_ACTION, "s", out action);
      if (action != null && action in LEFT_OUT)
        continue;

      var item = new MenuItem.from_model (model, i);
      var section = model.get_item_link (i, Menu.LINK_SECTION);
      if (section != null)
        item.set_section (copy_model (section));
      copy.append_item (item);
    }

    return copy;
  }
}
