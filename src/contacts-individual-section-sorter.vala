/*
 * Copyright (C) 2023 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A subclass of {@link Gtk.Sorter} which puts individuals in sections: the
 * favorites first, then one for each letter of the names, in the order of
 * the {@link IndividualSorter}.
 */
public class Contacts.IndividualSectionSorter : Gtk.Sorter {

  /** The section of names that don't start with a letter */
  public const string NO_LETTER = "#";

  private IndividualSorter sorter;

  public IndividualSectionSorter (IndividualSorter sorter) {
    this.sorter = sorter;
    // The letters are the ones of whatever the names are sorted by
    sorter.changed.connect ((change) => this.changed (change));
  }

  /** The letter an individual is listed under, regardless of being a favorite */
  public string get_letter (Individual individual) {
    return letter_for_name (this.sorter.get_sort_name (individual));
  }

  /**
   * Returns the letter to list a name under. Letters with an accent are listed
   * with their base letter, except in languages that sort them separately.
   */
  public static string letter_for_name (string name) {
    unichar c = name.strip ().get_char ();
    if (!c.isalpha ())
      return NO_LETTER;

    // There are too many of these to have a section for each
    if (c.get_script () == UnicodeScript.HAN)
      return NO_LETTER;

    var full = c.toupper ().to_string ();
    unichar first = full.normalize (-1, NormalizeMode.NFD).get_char ();
    var base_letter = first.to_string ();
    if (base_letter == full || c.get_script () == UnicodeScript.HANGUL)
      return base_letter;

    // "Å" comes after "AA" only if it is a letter of its own
    return (full.collate (base_letter + base_letter) > 0)? full : base_letter;
  }

  private static int compare_letters (string a, string b) {
    if (a == b)
      return 0;
    if (a == NO_LETTER || b == NO_LETTER)
      return (a == NO_LETTER)? -1 : 1;

    int cmp = a.collate (b);
    return (cmp != 0)? cmp : strcmp (a, b);
  }

  public override Gtk.Ordering compare (Object? item1, Object? item2) {
    unowned var a = item1 as Individual;
    if (a == null)
      return Gtk.Ordering.SMALLER;

    unowned var b = item2 as Individual;
    if (b == null)
      return Gtk.Ordering.LARGER;

    // Always prefer favourites over non-favourites.
    if (a.is_favourite != b.is_favourite)
      return a.is_favourite? Gtk.Ordering.SMALLER : Gtk.Ordering.LARGER;
    if (a.is_favourite)
      return Gtk.Ordering.EQUAL;

    return Gtk.Ordering.from_cmpfunc (compare_letters (get_letter (a), get_letter (b)));
  }

  public override Gtk.SorterOrder get_order () {
    return Gtk.SorterOrder.PARTIAL;
  }
}
