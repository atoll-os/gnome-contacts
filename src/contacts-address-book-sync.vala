/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * Asks the servers of the online address books for changes.
 *
 * Evolution Data Server does that by itself every now and then, this is for
 * who doesn't want to wait. The changes themselves arrive the usual way.
 */
public class Contacts.AddressBookSync : Object {

  // EDS answers when it has taken the order, not when the changes are there.
  // A spinner that only flashes up looks like something went wrong.
  private const uint MIN_DURATION_MS = 1000;

  // Opening the address book shall not wait for its server, up to 10 seconds
  private const uint32 NO_WAIT = uint32.MAX;

  private E.SourceRegistry registry;

  /** Whether there is an address book that is somewhere else */
  public bool available { get; private set; default = false; }

  public bool running { get; private set; default = false; }

  /** Emitted for every address book that could not be synced */
  public signal void failed (string address_book);

  public AddressBookSync (E.SourceRegistry registry) {
    this.registry = registry;
    registry.source_added.connect (() => update_available ());
    registry.source_removed.connect (() => update_available ());
    registry.source_changed.connect (() => update_available ());
    registry.source_enabled.connect (() => update_available ());
    registry.source_disabled.connect (() => update_available ());
    update_available ();
  }

  private List<E.Source> list_remote_sources () {
    var remote = new List<E.Source> ();
    foreach (var source in this.registry.list_enabled (E.SOURCE_EXTENSION_ADDRESS_BOOK)) {
      unowned var extension = (E.SourceBackend) source.get_extension (E.SOURCE_EXTENSION_ADDRESS_BOOK);
      if (extension.backend_name != null && extension.backend_name != "local")
        remote.append (source);
    }
    return remote;
  }

  private void update_available () {
    var available = list_remote_sources ().length () > 0;
    if (this.available != available)
      this.available = available;
  }

  public async void sync () {
    if (this.running)
      return;

    debug ("Syncing address books");
    this.running = true;
    var pending = 2;
    Timeout.add_once (MIN_DURATION_MS, () => {
      if (--pending == 0)
        sync.callback ();
    });
    foreach (var source in list_remote_sources ()) {
      pending++;
      sync_source.begin (source, (obj, res) => {
        sync_source.end (res);
        if (--pending == 0)
          sync.callback ();
      });
    }
    if (--pending > 0)
      yield;
    this.running = false;
  }

  private async void sync_source (E.Source source) {
    try {
      var client = yield E.BookClient.connect (source, NO_WAIT, null);
      if (client.check_refresh_supported ())
        yield client.refresh (null);
      debug ("Asked address book “%s” to refresh", source.uid);
    } catch (Error e) {
      warning ("Couldn't sync address book “%s”: %s", source.uid, e.message);
      failed (source.display_name);
    }
  }
}
