/*
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A DeleteOperation permanently deletes contacts. Note that this is an
 * irreversible operation, so to prevent accidents, hold it back with
 * {@link OperationList.hold} as long as somebody can still change their mind.
 */
public class Contacts.DeleteOperation : Operation {

  public Gee.List<Individual> individuals { get; private set; }

  public override bool reversable { get { return false; } }

  private string _description;
  public override string description { owned get { return this._description; } }

  public DeleteOperation (Gee.List<Individual> individuals) {
    this.individuals = individuals;
    this._description = describe (individuals.size);
  }

  /** What is told about the deletion of so many contacts */
  public static string describe (int n_individuals) {
    return ngettext ("Deleting %d contact",
                     "Deleting %d contacts", n_individuals)
           .printf (n_individuals);
  }

  /**
   * Delete individuals
   */
  public override async void execute () throws GLib.Error {
    foreach (var indiv in this.individuals) {
      debug ("Removing individual '%s'", indiv.display_name);

      foreach (var persona in indiv.personas) {
        // TODO: make sure it is actually removed
        yield persona.store.remove_persona (persona);
      }
    }
  }

  protected override async void _undo () throws GLib.Error {
    // No need to do anything, since reversable is true
  }
}
