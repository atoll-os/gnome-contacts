/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

void main (string[] args) {
  Test.init (ref args);
  Test.add_func ("/core/foreign-text/invisible", test_invisible);
  Test.add_func ("/core/foreign-text/lines", test_lines);
  Test.add_func ("/core/foreign-text/long", test_long);
  Test.add_func ("/core/foreign-text/invalid", test_invalid);
  Test.run ();
}

private void test_invisible () {
  assert_cmpstr (Contacts.ForeignText.clean_line ("\u202EAda\u202C \u2066Test\u2069\u200E\u200F\uFEFF\x07"), CompareOperator.EQ, "Ada Test");
  // A joiner is a part of the word, and of the emoji
  assert_cmpstr (Contacts.ForeignText.clean_line ("می\u200Cخواهم 👩\u200D🚀"), CompareOperator.EQ, "می\u200Cخواهم 👩\u200D🚀");
}

private void test_lines () {
  assert_cmpstr (Contacts.ForeignText.clean_line (" Ada\nTest\t"), CompareOperator.EQ, "Ada Test");
  assert_cmpstr (Contacts.ForeignText.clean_text ("Ada\nTest"), CompareOperator.EQ, "Ada\nTest");
  assert_cmpstr (Contacts.ForeignText.clean_line (null), CompareOperator.EQ, "");
}

private void test_long () {
  var text = string.nfill (200000, 'x');
  assert_cmpint (Contacts.ForeignText.clean_line (text).length, CompareOperator.EQ, 1000);
  assert_cmpint (Contacts.ForeignText.clean_text (text).length, CompareOperator.EQ, 100000);
}

private void test_invalid () {
  assert_true (Contacts.ForeignText.clean_line ("Ada \xFF Test").validate ());
}
