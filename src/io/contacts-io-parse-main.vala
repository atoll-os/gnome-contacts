/*
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// Reads a file from the standard input, so that whoever starts us decides what
// is read. The output is the number of contacts that are broken and a list of
// all others, as a GVariant in text form.
int main (string[] args) {
  if (args.length != 2) {
    printerr ("Expected exactly 1 argument, but got %d\n", args.length - 1);
    return 1;
  }

  Contacts.Io.Parser parser;
  switch (args[1]) {
    case "vcard":
      parser = new Contacts.Io.VCardParser ();
      break;
    default:
      printerr ("Unknown import type '%s'\n", args[1]);
      return 1;
  }

  Contacts.Contact[]? details_list;
  try {
    details_list = parser.parse (new UnixInputStream (0, false));
  } catch (Contacts.Io.ParseError.TOO_LARGE err) {
    printerr ("%s\n", err.message);
    return Contacts.Io.EXIT_TOO_LARGE;
  } catch (Error err) {
    printerr ("Error while importing: %s\n", err.message);
    return 1;
  }

  // Serialize
  var serialized = new Variant ("(u@aa{sv})",
                                parser.n_broken,
                                Contacts.Io.serialize_to_gvariant (details_list));

  // TODO: Switch to raw bytes (performance). Use variant.print/parse while we're ironing out bugs
#if 0
  var bytes = serialized.get_data_as_bytes ();
  stdout.write (bytes.get_data (), bytes.get_size ());
#endif
  stdout.write (serialized.print (false).data);

  return 0;
}
