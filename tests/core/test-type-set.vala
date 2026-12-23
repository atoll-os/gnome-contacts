/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Contacts;

void main (string[] args) {
  Test.init (ref args);
  Test.add_func ("/core/type-set/labels", test_labels);
  Test.add_func ("/core/type-set/labels-translated", test_labels_translated);
  Test.run ();
}

private Gee.HashMultiMap<string, string> parameters (string[] types) {
  var parameters = new Gee.HashMultiMap<string, string> ();
  foreach (unowned var type in types)
    parameters["type"] = type;
  return parameters;
}

private void assert_labels () {
  uint position;
  var mobile = TypeSet.phone.lookup_by_parameters (parameters ({ "CELL" }), out position);
  assert_nonnull (mobile);
  assert_cmpstr (mobile.name, CompareOperator.EQ, "Mobile");
  assert_true (TypeSet.phone.get_item (position) == mobile);

  var work = TypeSet.phone.lookup_by_parameters (parameters ({ "WORK", "VOICE" }));
  assert_nonnull (work);
  assert_cmpstr (work.name, CompareOperator.EQ, "Work");
  // Two mappings with the same name are one label
  assert_true (TypeSet.phone.lookup_by_parameters (parameters ({ "WORK" })) == work);
}

private void test_labels () {
  assert_labels ();
}

// The labels have to be found in a language that translates them too
private void test_labels_translated () {
  if (!Test.subprocess ()) {
    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
    return;
  }

  Environment.set_variable ("LANGUAGE", "de", true);
  if (Intl.setlocale (LocaleCategory.ALL, "de_DE.UTF-8") == null)
    return;
  Intl.bindtextdomain ("gnome-contacts", Environment.get_variable ("TEST_LOCALEDIR"));
  Intl.bind_textdomain_codeset ("gnome-contacts", "UTF-8");
  assert_cmpstr (dgettext ("gnome-contacts", "Mobile"), CompareOperator.EQ, "Mobil");
  assert_labels ();
}
