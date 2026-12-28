/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * The pictures of contacts, ready to be drawn.
 *
 * Reading one takes a process of its own, which is too much for every row of
 * a list that scrolls by. So the last ones are kept, as small as they are
 * shown: photos of a few megapixels would soon fill the memory.
 */
public class Contacts.AvatarCache : Object {

  public const size_t DEFAULT_MAX_BYTES = 16 * 1024 * 1024;

  private class Entry {
    // Held on to, as the key may be its address
    public LoadableIcon icon;
    public Gdk.Texture texture;
    public size_t bytes;
    public string stamp;
    public uint64 last_used;
  }

  private const uint MAX_READING = 3;

  private class Waiting {
    public SourceFunc callback;

    public Waiting (owned SourceFunc callback) {
      this.callback = (owned) callback;
    }
  }

  private static AvatarCache? instance = null;

  /** How much is kept, in bytes of pixels */
  public size_t max_bytes { get; construct; }

  /** How much is there now */
  public size_t bytes { get; private set; default = 0; }

  private HashTable<string, Entry> entries = new HashTable<string, Entry> (str_hash, str_equal);
  private uint64 clock = 0;
  private uint n_reading = 0;
  private Queue<Waiting> waiting = new Queue<Waiting> ();

  public AvatarCache (size_t max_bytes = DEFAULT_MAX_BYTES) {
    Object (max_bytes: max_bytes);
  }

  public static unowned AvatarCache get_default () {
    if (instance == null)
      instance = new AvatarCache ();
    return instance;
  }

  /** The picture for a square of this many pixels, or null if it is not there */
  public Gdk.Texture? look_up (LoadableIcon icon, int pixels) {
    string? stamp;
    var key = get_key (icon, pixels, out stamp);
    if (key == null)
      return null;

    unowned var entry = this.entries[key];
    if (entry == null)
      return null;
    // The same file, but not the same picture
    if (entry.stamp != stamp) {
      remove (key);
      return null;
    }
    entry.last_used = ++this.clock;
    return entry.texture;
  }

  /**
   * Reads the picture, for a square of this many pixels.
   *
   * Only a few are read at a time. A list that is flung asks for many that are
   * out of sight a moment later: those are cancelled before their turn. One
   * that is being read is read to the end, or a slow phone would start it
   * again and again.
   */
  public async Gdk.Texture load (LoadableIcon icon, int pixels, Cancellable cancellable) throws Error {
    while (this.n_reading >= MAX_READING) {
      this.waiting.push_tail (new Waiting (load.callback));
      yield;
    }
    this.n_reading++;
    try {
      cancellable.set_error_if_cancelled ();
      return look_up (icon, pixels) ?? yield read (icon, pixels);
    } finally {
      this.n_reading--;
      var next = this.waiting.pop_head ();
      if (next != null)
        Idle.add ((owned) next.callback);
    }
  }

  private async Gdk.Texture read (LoadableIcon icon, int pixels) throws Error {
    // From before reading: if the file changes meanwhile, it is read again
    string? stamp;
    var key = get_key (icon, pixels, out stamp);

    var stream = yield icon.load_async (pixels, null);
    var loader = new Gly.Loader.for_stream (stream);
    var image = yield loader.load_async (null);
    var request = new Gly.FrameRequest ();
    request.set_scale (pixels, pixels);
    var frame = yield image.get_specific_frame_async (request, null);

    // Most loaders don't care about the size that was asked for
    var texture = GlyGtk4.frame_get_texture (frame);
    if (int.min (texture.width, texture.height) > pixels)
      texture = yield shrink (texture, pixels);

    if (key != null)
      add (key, stamp, icon, texture);
    return texture;
  }

  private void add (string key, string stamp, LoadableIcon icon, Gdk.Texture texture) {
    remove (key);

    var entry = new Entry ();
    entry.icon = icon;
    entry.texture = texture;
    entry.bytes = (size_t) texture.width * texture.height * 4;
    entry.stamp = stamp;
    entry.last_used = ++this.clock;
    if (entry.bytes > this.max_bytes)
      return;

    while (this.bytes + entry.bytes > this.max_bytes)
      remove_oldest ();
    this.bytes += entry.bytes;
    this.entries[key] = (owned) entry;
  }

  private void remove (string key) {
    unowned var entry = this.entries[key];
    if (entry == null)
      return;
    this.bytes -= entry.bytes;
    this.entries.remove (key);
  }

  private void remove_oldest () {
    string? oldest = null;
    var last_used = uint64.MAX;
    foreach (unowned var key in this.entries.get_keys_as_array ()) {
      if (this.entries[key].last_used < last_used) {
        last_used = this.entries[key].last_used;
        oldest = key;
      }
    }
    return_if_fail (oldest != null);
    remove (oldest);
  }

  // Most address books keep pictures in files, which may change under the same
  // name. Any other icon never changes: a new picture is a new icon.
  private static string? get_key (LoadableIcon icon, int pixels, out string? stamp) {
    stamp = "";
    unowned var file_icon = icon as FileIcon;
    if (file_icon == null)
      return "%d %p".printf (pixels, icon);

    stamp = null;
    var path = file_icon.file.get_path ();
    if (path == null)
      return null;

    Posix.Stat info;
    if (Posix.stat (path, out info) != 0)
      return null;
    stamp = "%s.%ld %s %s".printf (((int64) info.st_mtim.tv_sec).to_string (), info.st_mtim.tv_nsec,
                                   ((int64) info.st_size).to_string (), ((uint64) info.st_ino).to_string ());
    return "%d %s".printf (pixels, path);
  }

  // The square in the middle, which is what an avatar shows
  private static async Gdk.Texture shrink (Gdk.Texture texture, int pixels) {
    Gdk.Texture? result = null;
    new Thread<bool> ("shrink-avatar", () => {
      var full = new Cairo.ImageSurface (Cairo.Format.ARGB32, texture.width, texture.height);
      texture.download ((uchar[]) full.get_data (), full.get_stride ());
      full.mark_dirty ();

      var small = new Cairo.ImageSurface (Cairo.Format.ARGB32, pixels, pixels);
      var context = new Cairo.Context (small);
      var scale = (double) pixels / int.min (texture.width, texture.height);
      context.scale (scale, scale);
      context.set_source_surface (full, (pixels / scale - texture.width) / 2, (pixels / scale - texture.height) / 2);
      context.get_source ().set_filter (Cairo.Filter.GOOD);
      context.get_source ().set_extend (Cairo.Extend.PAD);
      context.paint ();
      small.flush ();

      unowned var data = (uint8[]) small.get_data ();
      data.length = small.get_stride () * pixels;
      result = new Gdk.MemoryTexture (pixels, pixels, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED,
                                      new Bytes (data), small.get_stride ());
      Idle.add (shrink.callback);
      return true;
    });
    yield;
    return result;
  }
}
