/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// Files that come from somebody else can have anything in them

void main (string[] args) {
  Test.init (ref args);
  Test.add_func ("/io/vcard/foreign/no-end", test_no_end);
  Test.add_func ("/io/vcard/foreign/no-contact", test_no_contact);
  Test.add_func ("/io/vcard/foreign/invisible", test_invisible);
  Test.add_func ("/io/vcard/foreign/odd-values", test_odd_values);
  Test.add_func ("/io/vcard/foreign/encodings", test_encodings);
  Test.add_func ("/io/vcard/foreign/version-4", test_version_4);
  Test.add_func ("/io/vcard/foreign/too-many", test_too_many);
  Test.add_func ("/io/vcard/foreign/large", test_large);
  Test.run ();
}

private Contacts.Contact[] parse (uint8[] data, uint n_broken = 0) {
  var parser = new Contacts.Io.VCardParser ();
  Contacts.Contact[] contacts = {};
  try {
    contacts = parser.parse (new MemoryInputStream.from_bytes (new Bytes (data)));
  } catch (Error err) {
    error ("Error while importing: %s", err.message);
  }
  assert_cmpuint (parser.n_broken, CompareOperator.EQ, n_broken);
  // It has to get from one process to the other
  var variant = Contacts.Io.serialize_to_gvariant (contacts);
  try {
    Variant.parse (new VariantType ("aa{sv}"), variant.print (false));
  } catch (Error err) {
    error ("Error in the output: %s", err.message);
  }
  return contacts;
}

private string? get_number (Contacts.Contact contact) {
  var phones = contact.get_most_relevant_chunk ("phone-numbers") as Contacts.PhonesChunk;
  for (uint i = 0; phones != null && i < phones.get_n_items (); i++) {
    var phone = (Contacts.Phone) phones.get_item (i);
    if (!phone.is_empty)
      return phone.raw_number;
  }
  return null;
}

private void test_no_end () {
  // This one never came to an end
  var contacts = parse ("X\nBEGIN:VCARD\nFN:Ada Test\nTEL:030 901820\n".data, 1);
  assert_cmpint (contacts.length, CompareOperator.EQ, 0);
  assert_cmpint (parse ("BEGIN:VCARD".data, 1).length, CompareOperator.EQ, 0);

  // It doesn't take the next one with it
  contacts = parse ("BEGIN:VCARD\nFN:Ada\nBEGIN:VCARD\nFN:Bert\nEND:VCARD\nBEGIN:VCARD\nFN:Cle".data, 2);
  assert_cmpint (contacts.length, CompareOperator.EQ, 1);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Bert");
}

private void test_no_contact () {
  assert_cmpint (parse ({}).length, CompareOperator.EQ, 0);
  assert_cmpint (parse ("END:VCARD\nHello\n".data).length, CompareOperator.EQ, 0);
  uint8[] random = new uint8[100000];
  var rand = new Rand.with_seed (1);
  for (int i = 0; i < random.length; i++)
    random[i] = (uint8) rand.int_range (0, 256);
  assert_cmpint (parse (random).length, CompareOperator.EQ, 0);
}

private void test_invisible () {
  var contacts = parse ("BEGIN:VCARD\nFN:\u202EAda\u202C\nTEL:\u202A+49 30\u00A0901820\u202C\nEND:VCARD\n".data);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Ada");
  assert_cmpstr (get_number (contacts[0]), CompareOperator.EQ, "+49 30 901820");

  // Nothing is left of this one
  contacts = parse ("BEGIN:VCARD\nFN:Ada\nTEL:\u202A\u202C\nEND:VCARD\n".data);
  assert_null (get_number (contacts[0]));
}

private void test_odd_values () {
  var contacts = parse ("""BEGIN:VCARD
FN
N
TEL
EMAIL:
ORG
TITLE:
NICKNAME
NOTE
URL
ADR:;;
BDAY:99999999
BDAY:never
BDAY
;;;:::
END:VCARD
""".data);
  assert_cmpint (contacts.length, CompareOperator.EQ, 1);
  assert_null (contacts[0].get_most_relevant_chunk ("birthday"));

  // Nothing may be left out just because it isn't written as it should be
  contacts = parse ("BEGIN:VCARD\nFN:Ada; Test\nEND:VCARD\n".data);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Ada; Test");
}

private void test_encodings () {
  // Latin 1, without saying so
  var contacts = parse ("BEGIN:VCARD\nFN:J\xF6rg\nEND:VCARD\n".data);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Jörg");
  // One byte is wrong, and it isn't Windows either
  contacts = parse ("BEGIN:VCARD\nFN:J\x81rg\nEND:VCARD\n".data);
  assert_true (contacts[0].display_name.validate ());
  // Wrong only after it is decoded
  contacts = parse ("BEGIN:VCARD\nVERSION:2.1\nFN;ENCODING=QUOTED-PRINTABLE:J=FFrg\nEND:VCARD\n".data);
  assert_true (contacts[0].display_name.validate ());
  // As phones write it
  contacts = parse ("BEGIN:VCARD\r\nVERSION:2.1\r\nFN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:J=C3=B6rg\r\nEND:VCARD\r\n".data);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Jörg");
  // With a mark at the start, and in UTF-16
  contacts = parse ("\uFEFFBEGIN:VCARD\nFN:Jörg\nEND:VCARD\n".data);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Jörg");
  var wide = new ByteArray ();
  unowned var text = "\uFEFFBEGIN:VCARD\nFN:Jörg\nEND:VCARD\n";
  unichar c;
  int i = 0;
  while (text.get_next_char (ref i, out c))
    wide.append ({ (uint8) (c & 0xFF), (uint8) (c >> 8) });
  contacts = parse (wide.data);
  assert_cmpint (contacts.length, CompareOperator.EQ, 1);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Jörg");
}

private void test_version_4 () {
  var contacts = parse ("begin:vcard\nversion:4.0\nn:Test;Ada;;;\ntel;value=uri:tel:+49-30-901820\nend:vcard\n".data);
  assert_cmpint (contacts.length, CompareOperator.EQ, 1);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Ada Test");
  // The name is saved, too
  assert_nonnull (contacts[0].get_most_relevant_chunk ("full-name"));
  assert_cmpstr (get_number (contacts[0]), CompareOperator.EQ, "+49-30-901820");
}

private void test_too_many () {
  var text = new StringBuilder ();
  for (uint i = 0; i < Contacts.Io.MAX_CONTACTS; i++)
    text.append ("BEGIN:VCARD\nFN:Ada\nEND:VCARD\n");
  assert_cmpint (parse (text.str.data).length, CompareOperator.EQ, (int) Contacts.Io.MAX_CONTACTS);

  text.append ("BEGIN:VCARD\nFN:Ada\nEND:VCARD\n");
  try {
    new Contacts.Io.VCardParser ().parse (new MemoryInputStream.from_bytes (new Bytes (text.str.data)));
    assert_not_reached ();
  } catch (Error err) {
    assert_true (err is Contacts.Io.ParseError.TOO_LARGE);
  }
}

private void test_large () {
  // A picture has many lines, and is no reason to leave out its contact
  var text = new StringBuilder ("BEGIN:VCARD\nFN:Ada\nPHOTO;ENCODING=b;TYPE=JPEG:QUJD\n");
  for (uint i = 0; i < 50000; i++)
    text.append (" QUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJDQUJD\n");
  text.append ("END:VCARD\n");
  // 100000 numbers are one
  text.append ("BEGIN:VCARD\nFN:Bert\n");
  for (uint i = 0; i < 100000; i++)
    text.append_printf ("TEL:030 %u\n", i);
  text.append ("END:VCARD\n");
  var contacts = parse (text.str.data, 1);
  assert_cmpint (contacts.length, CompareOperator.EQ, 1);
  assert_cmpstr (contacts[0].display_name, CompareOperator.EQ, "Ada");
}
