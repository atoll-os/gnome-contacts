/*
 * Copyright (C) 2018 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

void main (string[] args) {
  Test.init (ref args);
  Test.add_func ("/utils/get_first", Contacts.UtilsTests.get_first);
  Test.add_func ("/section-sorter/letters", Contacts.SectionSorterTests.letters);
  Test.run ();
}

namespace Contacts.UtilsTests {
  private void get_first () {
    Gee.Collection<Object> empty = Gee.Collection.empty ();
    assert_true (Utils.get_first (empty) == null);
  }
}

namespace Contacts.SectionSorterTests {
  private void assert_letter (string name, string letter) {
    assert_cmpstr (IndividualSectionSorter.letter_for_name (name), CompareOperator.EQ, letter);
  }

  private void letters () {
    assert_letter ("Anton", "A");
    assert_letter ("anton", "A");
    assert_letter ("  Birte", "B");
    assert_letter ("112", "#");
    assert_letter ("+49 123", "#");
    assert_letter ("", "#");
    assert_letter ("Анна", "А");
    assert_letter ("한나", "\u1112");
    assert_letter ("漢字", "#");

    // The same letter is another one's or its own, depending on the language
    if (Intl.setlocale (LocaleCategory.ALL, "de_DE.UTF-8") != null)
      assert_letter ("Ärztlicher Dienst", "A");
    if (Intl.setlocale (LocaleCategory.ALL, "sv_SE.UTF-8") != null)
      assert_letter ("Älg", "Ä");
    Intl.setlocale (LocaleCategory.ALL, "C.UTF-8");
  }
}
