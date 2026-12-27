/*
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A ImportOperation takes an array of serialized contacts (represented by
 * {@link GLib.HashTable}s) which can then be imported using
 * {@link Folks.PersonaStore.add_persona_from_details}.
 */
public class Contacts.ImportOperation : Operation {

  public override bool reversable { get { return false; } }

  private string _description;
  public override string description { owned get { return this._description; } }

  public ListModel to_import { get; construct set; }

  /** Where the contacts go */
  public PersonaStore address_book { get; construct set; }

  /** How many contacts could not be added */
  public uint n_failed { get; private set; default = 0; }

  construct {
    this._description = ngettext ("Imported %u contact",
                                  "Imported %u contacts",
                                  to_import.get_n_items ())
        .printf (to_import.get_n_items ());
  }

  public ImportOperation (PersonaStore address_book, ListModel to_import) {
    Object (address_book: address_book, to_import: to_import);
  }

  public override async void execute () throws GLib.Error {
    debug ("Importing %u contacts to address book '%s'",
           this.to_import.get_n_items (), this.address_book.display_name);

    for (uint i = 0; i < this.to_import.get_n_items (); i++) {
      var contact = (Contact) this.to_import.get_item (i);

      // One that can't be added is no reason to leave out all others
      try {
        var individual = yield contact.apply_changes (this.address_book);
        debug ("Added a contact (%s)", (individual != null)? individual.id : "no new individual");
      } catch (GLib.Error err) {
        message ("Couldn't add a contact: %s", err.message);
        this.n_failed++;
      }
    }

    debug ("Done importing; %u contacts failed", this.n_failed);
  }

  public override async void _undo () throws GLib.Error {
    throw new IOError.NOT_SUPPORTED ("Undoing an import operation is not supported");
  }
}
