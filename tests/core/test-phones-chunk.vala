/*
 * Copyright (C) 2022 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

void main (string[] args) {
  Test.init (ref args);
  Test.add_func ("/core/phones-chunk/property-name-chunk", test_property_name);
  Test.add_func ("/core/phones-chunk/get-is-empty", test_is_empty);
  Test.add_func ("/core/phones-chunk/serialize-basic", test_serialize_basic);
  Test.add_func ("/core/phones-chunk/invisible-characters", test_invisible_characters);
  Test.add_func ("/core/phones-chunk/uri", test_uri);
  Test.add_func ("/core/phones-chunk/has-voice", test_has_voice);
  Test.add_func ("/core/phones-chunk/contact-with-details", test_contact_with_details);
  Test.run ();
}

// Make sure that "phones" maps to a PhonesChunk
private void test_property_name () {
  var contact = new Contacts.Contact.empty ();

  var chunk = contact.create_chunk ("phone-numbers", null);
  assert_nonnull (chunk);
  assert_true (chunk is Contacts.PhonesChunk);
  assert_true (chunk.property_name == "phone-numbers");
}

private void test_is_empty () {
  var contact = new Contacts.Contact.empty ();
  var chunk = (Contacts.PhonesChunk) contact.create_chunk ("phone-numbers", null);
  assert_nonnull (chunk);
  var phone = (Contacts.Phone) chunk.get_item (0);

  // Even though there is an element, it's empty, so the phones chunk should
  // count as empty too
  assert_true (phone.is_empty);
  assert_true (chunk.is_empty);

  phone.raw_number = "+321245678";
  assert_false (phone.is_empty);
  assert_false (chunk.is_empty);

  phone.raw_number = "";
  assert_true (phone.is_empty);
  assert_true (chunk.is_empty);
}

private void test_serialize_basic () {
  var contact = new Contacts.Contact.empty ();
  var chunk = (Contacts.PhonesChunk) contact.create_chunk ("phone-numbers", null);

  // If the phones are empty, serialization should give a null result
  var serialized = chunk.to_gvariant ();
  assert_null (serialized);

  // If a phone is added, we should have a variant. We don't need to inspect
  // the variant, we just need to know it properly deserializes
  var phone = (Contacts.Phone) chunk.get_item (0);
  phone.raw_number = "+321234567";
  serialized = chunk.to_gvariant ();
  assert_nonnull (serialized);

  var contact2 = new Contacts.Contact.empty ();
  var chunk2 = (Contacts.PhonesChunk) contact2.create_chunk ("phone-numbers", null);
  chunk2.apply_gvariant (serialized);
  assert_nonnull (chunk.get_item (0));
  assert_true (((Contacts.Phone) chunk.get_item (0)).raw_number == "+321234567");
}

// Numbers copied from elsewhere can have characters in them that nobody sees
private void test_invisible_characters () {
  var contact = new Contacts.Contact.empty ();
  var chunk = (Contacts.PhonesChunk) contact.create_chunk ("phone-numbers", null);
  var phone = (Contacts.Phone) chunk.get_item (0);

  // U+202A and U+202C, as messengers put them around a number
  phone.raw_number = "\u202a+49 123 456\u202c";
  assert_cmpstr (phone.raw_number, CompareOperator.EQ, "+49 123 456");
  // U+200E, U+200F, U+2060, U+FEFF, and a tab
  phone.raw_number = "\u200e\u200f+49\u2060123\ufeff\t456";
  assert_cmpstr (phone.raw_number, CompareOperator.EQ, "+49123456");
  // U+00A0 and U+2011: a space and a hyphen that don't break a line
  phone.raw_number = "030\u00a0123\u2011456";
  assert_cmpstr (phone.raw_number, CompareOperator.EQ, "030 123-456");
  // Nothing but invisible characters is no number
  phone.raw_number = "\u202a";
  assert_true (phone.is_empty);

  // The same for a number that is in the address book already
  var stored = new Folks.PhoneFieldDetails ("\u202a+49 123\u202c", null);
  phone = new Contacts.Phone.from_field_details (stored);
  assert_cmpstr (phone.raw_number, CompareOperator.EQ, "+49 123");
}

private void test_uri () {
  var phone = new Contacts.Phone ();
  phone.raw_number = "\u202a+49 (30) 123-456/7\u202c";
  assert_cmpstr (phone.get_uri ("tel"), CompareOperator.EQ, "tel:+49301234567");
  assert_cmpstr (phone.get_uri ("sms"), CompareOperator.EQ, "sms:+49301234567");
  // A service code is one number, not a number and a fragment
  phone.raw_number = "*100#";
  assert_cmpstr (phone.get_uri ("tel"), CompareOperator.EQ, "tel:%2A100%23");
}

private void test_has_voice () {
  var parameters = new Gee.HashMultiMap<string, string> ();
  parameters["type"] = "WORK";
  var phone = new Contacts.Phone.from_field_details (new Folks.PhoneFieldDetails ("123", parameters));
  assert_true (phone.has_voice);
  parameters["type"] = "fax";
  phone = new Contacts.Phone.from_field_details (new Folks.PhoneFieldDetails ("123", parameters));
  assert_false (phone.has_voice);
}

// What Calls sends to save a number that nobody has yet
private void test_contact_with_details () {
  Variant details;
  try {
    details = Variant.parse (new VariantType ("a(ss)"),
      "[('phone-numbers', '\u2066+491555001\u2069'), ('unknown', 'x'), ('phone-numbers', '+491555002')]");
  } catch (Error e) {
    error (e.message);
  }

  var contact = new Contacts.Contact.with_details (details);
  unowned var chunk = contact.get_most_relevant_chunk ("phone-numbers");
  assert_nonnull (chunk);
  assert_nonnull (contact.get_most_relevant_chunk ("full-name", true));
  assert_null (contact.get_most_relevant_chunk ("unknown", true));

  string[] numbers = {};
  var phones = (Contacts.PhonesChunk) chunk;
  for (uint i = 0; i < phones.get_n_items (); i++) {
    var phone = (Contacts.Phone) phones.get_item (i);
    if (!phone.is_empty)
      numbers += phone.raw_number;
  }
  assert_cmpstr (string.joinv (" ", numbers), CompareOperator.EQ, "+491555001 +491555002");

  // It is not saved yet
  assert_true (chunk.dirty);
}
