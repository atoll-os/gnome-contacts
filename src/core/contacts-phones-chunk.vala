/*
 * Copyright (C) 2022 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A {@link Chunk} that represents the phone numbers of a contact (similar to
 * {@link Folks.PhoneDetails}. Each element is a {@link Phone}.
 */
public class Contacts.PhonesChunk : BinChunk {

  public override string property_name { get { return "phone-numbers"; } }

  public override string display_name { get { return _("Phone numbers"); } }

  public override string? icon_name { get { return "phone-symbolic"; } }

  construct {
    if (persona != null) {
      assert (persona is PhoneDetails);
      unowned var phone_details = (PhoneDetails) persona;

      foreach (var phone_field in phone_details.phone_numbers) {
        var phone = new Phone.from_field_details (phone_field);
        add_child (phone);
      }
    }

    finish_initialization ();
  }

  protected override BinChunkChild create_empty_child () {
    return new Phone ();
  }

  public override async void save_to_persona () throws GLib.Error
      requires (this.persona is PhoneDetails) {
    var afds = (Gee.Set<PhoneFieldDetails>) get_abstract_field_details ();
    yield ((PhoneDetails) this.persona).change_phone_numbers (afds);
    update_original_elements();
  }
}

public class Contacts.Phone : BinChunkChild {

  /**
   * The "raw" phone number as inputted by a user or from a contact. It may or
   * may not be an actual valid phone number, but never has characters in it
   * that nobody can see, see {@link clean_number}.
   */
  public string raw_number {
    get { return this._raw_number; }
    set { change_string_prop ("raw-number", ref this._raw_number, clean_number (value)); }
  }
  private string _raw_number = "";

  public override bool is_empty {
    get { return this.raw_number.strip () == ""; }
  }

  public override string icon_name {
    get { return "phone-symbolic"; }
  }

  public Phone () {
    this.parameters = new Gee.HashMultiMap<string, string> ();
    this.parameters["type"] = "CELL";
  }

  public Phone.from_field_details (PhoneFieldDetails phone_field) {
    this.raw_number = phone_field.value;
    this.parameters = phone_field.parameters;
  }

  /** Whether somebody can answer at this number, unlike at a fax or a pager */
  public bool has_voice {
    get {
      foreach (var type in this.parameters["type"]) {
        switch (type.up ()) {
          case "FAX":
          case "PAGER":
          case "X-EVOLUTION-TELEX":
          case "X-EVOLUTION-TTYTDD":
            return false;
        }
      }
      return true;
    }
  }

  /**
   * Returns the URI that calls ("tel") or writes to ("sms") this number,
   * without the spaces and signs that are only there for reading.
   */
  public string get_uri (string scheme) {
    var number = new StringBuilder ();
    unichar c;
    for (int i = 0; this.raw_number.get_next_char (ref i, out c);) {
      if (!c.isspace () && "-.()/".index_of_char (c) < 0)
        number.append_unichar (c);
    }
    return "%s:%s".printf (scheme, GLib.Uri.escape_string (number.str, "+", false));
  }

  /**
   * Takes out what cannot be seen in a phone number, and makes its spaces and
   * hyphens plain ones.
   *
   * Numbers that are copied from a messenger or a web page can carry marks for
   * the direction of the text around them. In front of the "+" such a mark
   * hides it from everything that looks at the first character, and the number
   * can't be called.
   */
  public static string clean_number (string number) {
    var clean = new StringBuilder.sized (number.length);
    unichar c;
    for (int i = 0; number.get_next_char (ref i, out c);) {
      switch (c.type ()) {
        case UnicodeType.FORMAT:
        case UnicodeType.CONTROL:
          break;
        case UnicodeType.SPACE_SEPARATOR:
          clean.append_c (' ');
          break;
        case UnicodeType.DASH_PUNCTUATION:
          clean.append_c ('-');
          break;
        default:
          clean.append_unichar (c);
          break;
      }
    }
    return clean.str;
  }

  protected override int compare_internal (BinChunkChild other)
      requires (other is Phone) {
    unowned var other_phone = (Phone) other;
    var nr_cmp = strcmp (this.raw_number, other_phone.raw_number);
    if (nr_cmp != 0)
      return nr_cmp;
    return dummy_compare_parameters (other);
  }

  /**
   * Returns the TypeDescriptor that describes the type of phone number
   * (for example mobile, work, fax, ...)
   */
  public TypeDescriptor get_phone_type () {
    return TypeSet.phone.lookup_by_parameters (this.parameters);
  }

  public override AbstractFieldDetails? create_afd () {
    if (this.is_empty)
      return null;

    return new PhoneFieldDetails (this.raw_number, this.parameters);
  }

  public override BinChunkChild copy () {
    var phone = new Phone ();
    phone.raw_number = this.raw_number;
    copy_parameters (phone);
    return phone;
  }

  protected override Variant? to_gvariant_internal () {
    return new Variant ("(sv)", this.raw_number, parameters_to_gvariant ());
  }

  public override void apply_gvariant (Variant variant)
      requires (variant.get_type ().equal (new VariantType ("(sv)"))) {

    string phone_nr;
    Variant params_variant;
    variant.get ("(sv)", out phone_nr, out params_variant);

    this.raw_number = phone_nr;
    apply_gvariant_parameters (params_variant);
  }
}
