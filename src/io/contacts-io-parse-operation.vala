/*
 * Copyright (C) 2021 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

/**
 * A ParseOperation launches a subprocess which asynchronously
 * parses the given input into a set of {@link GLib.HashTable}s,
 * which can then be imported using a
 * {@link Contacts.Io.ImportOperation}
 */
public class Contacts.Io.ParseOperation : Operation {

  // In seconds. The largest file takes a few on a phone.
  private const uint TIMEOUT = 60;

  /** Another program than the installed one that reads the file, for tests */
  public static string? parser_path = null;

  private File input_file;

  private Cancellable? cancellable;

  public override bool reversable { get { return false; } }

  private string _description;
  public override string description { owned get { return this._description; } }

  /** The parsed output, a list of Contact objects */
  private GLib.ListStore _parsed = new GLib.ListStore (typeof(Contact));
  public GLib.ListModel parsed { get { return this._parsed; } }

  /** How many contacts in the file are broken and not in the output */
  public uint n_broken { get; private set; default = 0; }

  public ParseOperation (File file, Cancellable? cancellable = null) {
    this._description = _("Importing contacts from '%s'").printf (file.get_uri ());

    this.input_file = file;
    this.cancellable = cancellable;
  }

  public override async void execute () throws GLib.Error {
    var input = yield read_input ();

    var launcher = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE);
    // Make sure we're not accidentally propagating the G_MESSAGES_DEBUG variable
    launcher.set_environ ({});

    debug ("Spawning parse subprocess");
    var subprocess = launcher.spawnv ({
        parser_path ?? Config.LIBEXECDIR + "/gnome-contacts/gnome-contacts-parser",
        "vcard"
    });

    // Nobody knows what is in the file, so don't wait for it forever
    uint timeout_id = 0;
    timeout_id = Timeout.add_seconds_once (TIMEOUT, () => {
      timeout_id = 0;
      subprocess.force_exit ();
    });

    Bytes? output = null;
    try {
      yield subprocess.communicate_async (input, this.cancellable, out output, null);
    } catch (Error err) {
      subprocess.force_exit ();
      if (err is IOError.CANCELLED)
        throw err;
      throw new ParseError.FAILED ("The parser stopped: %s", err.message);
    } finally {
      if (timeout_id != 0)
        Source.remove (timeout_id);
    }

    debug ("Import subprocess finished");
    if (!subprocess.get_if_exited ())
      throw new ParseError.FAILED ("The parser was killed");
    if (subprocess.get_exit_status () == EXIT_TOO_LARGE)
      throw new ParseError.TOO_LARGE ("Too many contacts");
    if (subprocess.get_exit_status () != 0)
      throw new ParseError.FAILED ("The parser exited with status %d", subprocess.get_exit_status ());

    // Parse into a GLib.Variant, for which the text needs an end
    var serialized = new StringBuilder.sized (output.get_size () + 1);
    serialized.append_len ((string) output.get_data (), (ssize_t) output.get_size ());
    var variant = Variant.parse (new VariantType ("(uaa{sv})"), serialized.str);

    this.n_broken = variant.get_child_value (0).get_uint32 ();
    // Now parse each into a Contact
    var parsed_contacts = Contacts.Io.deserialize_gvariant (variant.get_child_value (1));
    foreach (unowned var parsed_contact in parsed_contacts) {
      if (parsed_contact.get_n_items () == 0) {
        warning ("Imported contact has zero fields, ignoring");
        continue;
      }

      this._parsed.append (parsed_contact);
    }
  }

  // Reads the file here and not in the parser, which only knows local ones.
  // The size that a file claims to have isn't always true, so count.
  private async Bytes read_input () throws GLib.Error {
    var info = yield this.input_file.query_info_async (FileAttribute.STANDARD_TYPE,
                                                       FileQueryInfoFlags.NONE,
                                                       Priority.DEFAULT,
                                                       this.cancellable);
    // A pipe or a device may never come to an end
    var file_type = info.get_file_type ();
    if (file_type == FileType.SPECIAL || file_type == FileType.DIRECTORY)
      throw new ParseError.FAILED ("Not a regular file");

    var stream = yield this.input_file.read_async (Priority.DEFAULT, this.cancellable);
    var input = new ByteArray ();
    while (true) {
      var bytes = yield stream.read_bytes_async (64 * 1024, Priority.DEFAULT, this.cancellable);
      if (bytes.get_size () == 0)
        break;
      if (input.len + bytes.get_size () > MAX_FILE_SIZE)
        throw new ParseError.TOO_LARGE ("The file is too large");
      input.append (bytes.get_data ());
    }
    return ByteArray.free_to_bytes ((owned) input);
  }

  public override async void _undo () throws GLib.Error {
    throw new IOError.NOT_SUPPORTED ("Undoing a parsing operation is not supported");
  }
}
