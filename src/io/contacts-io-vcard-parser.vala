/*
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A {@link Contacts.Io.Parser} that specifically deals with parsing VCard
 */
public class Contacts.Io.VCardParser : Contacts.Io.Parser {

  public VCardParser () {
  }

  // More lines than any contact has, without those that only go on with the
  // one before, as those of a picture do
  private const uint MAX_LINES = 2000;

  public override Contact[] parse (InputStream input) throws GLib.Error {
    // Read the whole input into a string.
    // We can probably do better, but that takes a bit of extra work
    var memory_stream = new MemoryOutputStream.resizable ();
    memory_stream.splice (input, 0, null);
    // "\0".data would be empty
    memory_stream.write ({ 0 });
    memory_stream.close ();
    unowned var data = memory_stream.get_data ();
    unowned var input_str = (string) data;

    // Some address books write UTF-16
    string? converted = null;
    if (memory_stream.get_data_size () > 2 && ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF))) {
      converted = convert ((string) data, (ssize_t) memory_stream.get_data_size () - 1, "UTF-8", "UTF-16");
      input_str = converted;
    }
    if (input_str.has_prefix ("\xEF\xBB\xBF"))
      input_str = input_str.offset (3);

    var result = new GenericArray<Contact> ();
    this.n_broken = 0;

    // Go through the lines. A contact that has no end is broken, and must not
    // take the next one with it.
    char* begin = null;
    uint n_lines = 0;
    char* line = (char*) input_str;
    while (*line != 0) {
      // Outside of a contact, spaces at the start of a line have no meaning
      if (begin == null) {
        while (*line == ' ' || *line == '\t')
          line++;
      }

      if (((string) line).ascii_ncasecmp ("BEGIN:VCARD", 11) == 0) {
        if (begin != null)
          this.n_broken++;
        begin = line;
        n_lines = 0;
      } else if (begin != null && ((string) line).ascii_ncasecmp ("END:VCARD", 9) == 0) {
        size_t length = (size_t) (line - begin) + "END:VCARD".length;
        var contact = (n_lines <= MAX_LINES) ? parse_vcard (((string) begin).ndup (length)) : null;
        begin = null;
        if (contact == null)
          this.n_broken++;
        else if (result.length == MAX_CONTACTS)
          throw new ParseError.TOO_LARGE ("More than %u contacts", MAX_CONTACTS);
        else
          result.add (contact);
      } else if (*line != ' ' && *line != '\t') {
        n_lines++;
      }

      while (*line != 0 && *line != '\n' && *line != '\r')
        line++;
      while (*line == '\n' || *line == '\r')
        line++;
    }
    if (begin != null)
      this.n_broken++;

    return result.steal ();
  }

  // Parses the text from BEGIN:VCARD to END:VCARD
  private Contact? parse_vcard (string text) {
    // Old files are often in the encoding of Windows, and don't say so
    string vcard_str = text;
    if (!text.validate ()) {
      try {
        vcard_str = convert (text, text.length, "UTF-8", "WINDOWS-1252");
      } catch (ConvertError err) {
        vcard_str = text.make_valid ();
      }
    }

    var vcard = new E.VCard.from_string (vcard_str);
    unowned var vcard_attrs = vcard.get_attributes ();
    debug ("Got %u attributes in this vcard", vcard_attrs.length ());

    var contact = new Contact.empty ();
    // For the structure of this switch-case, see RFC 6350
    foreach (unowned E.VCardAttribute attr in vcard_attrs) {
      switch (attr.get_name ().up ()) {
        // Identification Properties
        case E.EVC_FN:
          handle_fn (contact, attr);
          break;
        case E.EVC_N:
          handle_n (contact, attr);
          break;
        case E.EVC_NICKNAME:
          handle_nickname (contact, attr);
          break;
/* FIXME
        case E.EVC_PHOTO:
          handle_photo (contact, attr);
          break;
*/
        case E.EVC_BDAY:
          handle_bday (contact, attr);
          break;
        // Delivery Addressing Properties
        case E.EVC_ADR:
          handle_adr (contact, attr);
          break;
        // Communications Properties
        case E.EVC_TEL:
          handle_tel (contact, attr);
          break;
        case E.EVC_EMAIL:
          handle_email (contact, attr);
          break;
        // Organizational Properties
        case E.EVC_TITLE:
          handle_title (contact, attr);
          break;
        case E.EVC_ORG:
          handle_org (contact, attr);
          break;
        // Explanatory Properties
        case E.EVC_NOTE:
          handle_note (contact, attr);
          break;
        case E.EVC_URL:
          handle_url (contact, attr);
          break;

        default:
          debug ("Unknown property name '%s'", attr.get_name ());
          break;
      }
    }

    // Without a full name there may still be the parts of one
    var fn_chunk = (FullNameChunk?) contact.get_most_relevant_chunk ("full-name", true);
    var sn_chunk = (StructuredNameChunk?) contact.get_most_relevant_chunk ("structured-name");
    if (fn_chunk != null && fn_chunk.is_empty && sn_chunk != null)
      fn_chunk.full_name = sn_chunk.structured_name.to_string ();

    return contact;
  }

  // The value of an attribute that has only one. Many apps write a semicolon in
  // it as it is, and it doesn't end there.
  private string get_text (E.VCardAttribute attr) {
    var text = new StringBuilder ();
    foreach (unowned string value in attr.get_values ()) {
      if (text.len > 0)
        text.append_c (';');
      text.append (value);
    }
    return text.str;
  }

  // Handles the "FN" (Full Name) attribute
  private void handle_fn (Contact contact, E.VCardAttribute attr) {
    var full_name = ForeignText.clean_line (get_text (attr));
    debug ("Got FN '%s'", full_name);

    // Note that the full-name chunk is a bit special since it's usually
    // added as a chunk, even for empty contacts
    var chunk = contact.get_most_relevant_chunk ("full-name", true) ??
                contact.create_chunk ("full-name", null);
    unowned var fn_chunk = (FullNameChunk) chunk;
    fn_chunk.full_name = full_name;
  }

  // Handles the "N" (structured Name) attribute
  private void handle_n (Contact contact, E.VCardAttribute attr) {
    unowned var values = attr.get_values ();

    // From the VCard spec:
    // The structured property value corresponds, in sequence, to the Family
    // Names (also known as surnames), Given Names, Additional Names, Honorific
    // Prefixes, and Honorific Suffixes.
    var sn_chunk = (StructuredNameChunk) contact.create_chunk ("structured-name", null);
    sn_chunk.structured_name.family_name = ForeignText.clean_line (values.nth_data (0));
    sn_chunk.structured_name.given_name = ForeignText.clean_line (values.nth_data (1));
    sn_chunk.structured_name.additional_names = ForeignText.clean_line (values.nth_data (2));
    sn_chunk.structured_name.prefixes = ForeignText.clean_line (values.nth_data (3));
    sn_chunk.structured_name.suffixes = ForeignText.clean_line (values.nth_data (4));
  }

  private void handle_nickname (Contact contact, E.VCardAttribute attr) {
    var nickname = ForeignText.clean_line (attr.get_value ());
    debug ("Got nickname '%s'", nickname);

    var nick_chunk = (NicknameChunk) contact.create_chunk ("nickname", null);
    nick_chunk.nickname = nickname;
  }

  // Handles the "BDAY" (birthday) attribute
  private void handle_bday (Contact contact, E.VCardAttribute attr) {
    var bday = attr.get_value ();
    if (bday == null)
      return;
    var e_date = E.ContactDate.from_string (bday);
    // Not every number is a date, and some birthdays have no year
    DateTime? datetime = new DateTime.utc ((int) e_date.year,
                                     (int) e_date.month,
                                     (int) e_date.day,
                                     0, 0, 0.0);
    if (datetime == null)
      return;

    var bd_chunk = (BirthdayChunk) contact.create_chunk ("birthday", null);
    bd_chunk.birthday = datetime;
  }

  private void handle_email (Contact contact, E.VCardAttribute attr) {
    var email = ForeignText.clean_line (attr.get_value ());
    if (email == "")
      return;

    var child = add_chunk_child_for_property (contact, "email-addresses");
    ((EmailAddress) child).raw_address = email;
    add_params (child, attr);
  }

  private void handle_tel (Contact contact, E.VCardAttribute attr) {
    var phone_nr = Phone.clean_number (ForeignText.clean_line (attr.get_value ())).strip ();
    // A number can be a URI since version 4.0
    if (phone_nr.ascii_ncasecmp ("tel:", 4) == 0)
      phone_nr = phone_nr.substring (4);
    if (phone_nr == "")
      return;

    var child = add_chunk_child_for_property (contact, "phone-numbers");
    ((Phone) child).raw_number = phone_nr;
    add_params (child, attr);
  }

  // Handles the ADR (postal address) attributes
  private void handle_adr (Contact contact, E.VCardAttribute attr) {
    unowned var values = attr.get_values ();

    var child = add_chunk_child_for_property (contact, "postal-addresses");
    unowned var address = ((Address) child).address;

    // From the VCard spec:
    // ADR-value = ADR-component-pobox ";" ADR-component-ext ";"
    //             ADR-component-street ";" ADR-component-locality ";"
    //             ADR-component-region ";" ADR-component-code ";"
    //             ADR-component-country
    address.po_box = ForeignText.clean_line (values.nth_data (0));
    address.extension = ForeignText.clean_line (values.nth_data (1));
    address.street = ForeignText.clean_line (values.nth_data (2));
    address.locality = ForeignText.clean_line (values.nth_data (3));
    address.region = ForeignText.clean_line (values.nth_data (4));
    address.postal_code = ForeignText.clean_line (values.nth_data (5));
    address.country = ForeignText.clean_line (values.nth_data (6));

    add_params (child, attr);
  }

  private void handle_url (Contact contact, E.VCardAttribute attr) {
    var url = ForeignText.clean_line (attr.get_value ());
    if (url == "")
      return;

    var child = add_chunk_child_for_property (contact, "urls");
    ((Contacts.Url) child).raw_url = url;
    add_params (child, attr);
  }

  private void handle_title (Contact contact, E.VCardAttribute attr) {
    var title = ForeignText.clean_line (attr.get_value ());
    if (title == "")
      return;

    // NOTE: we have handle this specially, since properties like
    // TITLE, ORG etc can occur multiple times but there's no way to link them
    // to each other. Just add a OrgRole once and ignore the others for now
    var chunk = (BinChunk) contact.get_most_relevant_chunk ("roles", true);
    if (chunk != null) {
      var orgrole = (Contacts.OrgRole) chunk.get_item (0);
      if (orgrole.role.title == "")
        orgrole.role.title = title;
      return;
    }

    var child = add_chunk_child_for_property (contact, "roles");
    ((Contacts.OrgRole) child).role.title = title;
    add_params (child, attr);
  }

  private void handle_org (Contact contact, E.VCardAttribute attr) {
    unowned var values = attr.get_values ();
    var org = ForeignText.clean_line (values.nth_data (0));
    if (org == "")
      return;

    // NOTE: we have handle this specially, since properties like
    // TITLE, ORG etc can occur multiple times but there's no way to link them
    // to each other. Just add a OrgRole once and ignore the others for now
    var chunk = (BinChunk) contact.get_most_relevant_chunk ("roles", true);
    if (chunk != null) {
      var orgrole = (Contacts.OrgRole) chunk.get_item (0);
      if (orgrole.role.organisation_name == "")
        orgrole.role.organisation_name = org;
      return;
    }

    var child = add_chunk_child_for_property (contact, "roles");
    ((Contacts.OrgRole) child).role.organisation_name = org;
    add_params (child, attr);
  }

  private void handle_note (Contact contact, E.VCardAttribute attr) {
    var note = ForeignText.clean_text (get_text (attr));
    if (note.strip () == "")
      return;

    var child = add_chunk_child_for_property (contact, "notes");
    ((Contacts.Note) child).text = note;
    add_params (child, attr);
  }

  // Helper method for inserting aggregated properties
  private BinChunkChild add_chunk_child_for_property (Contact contact,
                                                      string property_name) {
    var chunk = (BinChunk) contact.get_most_relevant_chunk (property_name, true);
    if (chunk == null)
      chunk = (BinChunk) contact.create_chunk (property_name, null);

    // BinChunk guarantees there will always be an empty child, so return the
    // first one we can find
    for (uint i = 0; i < chunk.get_n_items (); i++) {
      var child = (BinChunkChild) chunk.get_item (i);
      if (child.is_empty)
        return child;
    }

    return_val_if_reached (null);
  }

  // Helper method to get VCard parameters into a BinChunkChild
  // Will take care of setting the correct "type"
  private void add_params (BinChunkChild chunk_child, E.VCardAttribute attr) {
    foreach (unowned E.VCardAttributeParam param in attr.get_params ()) {
      string param_name = ForeignText.clean_line (param.get_name ()).down ();
      foreach (unowned string value in param.get_values ()) {
        var param_value = ForeignText.clean_line (value);
        if (param_name == "type")
          chunk_child.add_parameter (param_name, param_value.down ());
        else
          chunk_child.add_parameter (param_name, param_value);
      }
    }
  }
}
