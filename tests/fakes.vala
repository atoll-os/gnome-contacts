/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

using Folks;

// Invented contacts, without an address book
namespace Contacts.Fakes {

  public const string[] NO_PROPERTIES = {};

  // An individual wants to know how much its personas' store is trusted
  public class FakePersonaStore : PersonaStore {
    private Gee.Map<string, Persona> _personas = new Gee.HashMap<string, Persona> ();

    public override string type_id { get { return "fake"; } }
    public override bool is_prepared { get { return true; } }
    public override bool is_quiescent { get { return true; } }
    public override MaybeBool can_add_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_alias_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_group_personas { get { return MaybeBool.FALSE; } }
    public override MaybeBool can_remove_personas { get { return MaybeBool.FALSE; } }
    public override string[] always_writeable_properties { get { return NO_PROPERTIES; } }
    public override Gee.Map<string, Persona> personas {
      get { return this._personas; }
    }

    public FakePersonaStore () {
      Object (id: "fake", display_name: "Fake");
    }

    public override async void prepare () throws GLib.Error {
    }

    public override async Persona? add_persona_from_details (HashTable<string, Value?> details)
        throws PersonaStoreError {
      return null;
    }

    public override async void remove_persona (Persona persona) throws PersonaStoreError {
      n_removed++;
    }
  }

  public uint n_personas = 0;
  public uint n_removed = 0;

  public class FakePersona : Persona, PhoneDetails, NameDetails, AvatarDetails {
    private Gee.Set<PhoneFieldDetails> _phone_numbers = new Gee.HashSet<PhoneFieldDetails> ();
    private string name;

    [CCode (notify = false)]
    public string full_name { get { return this.name; } set { } }
    [CCode (notify = false)]
    public string nickname { get { return ""; } set { } }
    [CCode (notify = false)]
    public StructuredName? structured_name { get { return null; } set { } }

    public override string[] linkable_properties { get { return NO_PROPERTIES; } }
    public override string[] writeable_properties { get { return NO_PROPERTIES; } }

    [CCode (notify = false)]
    public Gee.Set<PhoneFieldDetails> phone_numbers {
      get { return this._phone_numbers; }
      set { }
    }

    [CCode (notify = false)]
    public LoadableIcon? avatar { get { return this.icon; } set { } }
    private LoadableIcon? icon;

    public FakePersona (PersonaStore store, string? number, string name, LoadableIcon? icon) {
      var id = (++n_personas).to_string ();
      Object (store: store, uid: "fake:fake:" + id, iid: "fake:" + id, display_id: id, is_user: false);
      this.name = name;
      this.icon = icon;
      if (number != null)
        this._phone_numbers.add (new PhoneFieldDetails (number));
    }
  }

  private PersonaStore? store = null;

  public Individual create_individual (string? number, string name = "", LoadableIcon? icon = null) {
    if (store == null)
      store = new FakePersonaStore ();
    var personas = new Gee.HashSet<Persona> ();
    personas.add (new FakePersona (store, number, name, icon));
    return new Individual (personas);
  }

  // Under Xvfb GDK sometimes warns about its own frame clock, which is no
  // failure of ours. Test.log_set_fatal_handler () comes too late for that.
  public LogWriterOutput write_log (LogLevelFlags level, LogField[] fields) {
    foreach (unowned var field in fields) {
      if (field.key == "MESSAGE" &&
          ((string) field.value).has_prefix ("gdk_frame_timings_submitted()"))
        return LogWriterOutput.HANDLED;
    }
    return Log.writer_default (level, fields);
  }

  public void wait (uint ms) {
    var done = false;
    Timeout.add_once (ms, () => { done = true; });
    while (!done)
      MainContext.default ().iteration (true);
  }

  public T? find_child<T> (Gtk.Widget widget) {
    for (unowned var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
      T? found = (child is T)? (T) child : find_child<T> (child);
      if (found != null)
        return found;
    }
    return null;
  }
}
