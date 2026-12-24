/*
 * Copyright (C) 2022 Niels De Graef <nielsdegraef@gmail.com>
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * A list of {@link Contacts.Operation}s.
 */
public class Contacts.OperationList : Object {

  // A helper class to add extra (private) API to operations
  private class OpEntry {
    public Operation operation;
    public Cancellable? cancellable;
    public bool started;
    // Whether it was executed and there was no error
    public bool finished;
    // Whether it was executed, also if there was an error
    public bool over;

    public OpEntry (Operation operation, Cancellable? cancellable = null) {
      this.operation = operation;
      this.cancellable = cancellable;
      this.started = false;
      this.finished = false;
      this.over = false;
    }

    public bool is_cancelled () {
      return (this.cancellable != null) && this.cancellable.is_cancelled ();
    }
  }

  private GenericArray<OpEntry?> operations = new GenericArray<OpEntry?> ();

  public OperationList () {
  }

  /** Asynchronously executes the given operation */
  public async void execute (Operation operation,
                             Cancellable? cancellable) throws GLib.Error {
    // Create a new OpEntry to keep track and add it
    var entry = new OpEntry (operation, cancellable);
    this.operations.add (entry);

    // Let the main loop take control again, our callback should be scheduled
    // at this point.
    Idle.add (execute.callback);
    yield;

    yield execute_operation_now (entry);
  }

  /**
   * Adds an operation that waits for {@link execute_held}, so that there is
   * time to cancel it. Flushing the list executes it as well.
   */
  public void hold (Operation operation, Cancellable cancellable) {
    this.operations.add (new OpEntry (operation, cancellable));
  }

  /** Executes an operation that was added with {@link hold} */
  public async void execute_held (string uuid) throws GLib.Error {
    var entry = find_by_uuid (uuid);
    if (entry != null)
      yield execute_operation_now (entry);
  }

  /** Cancel the operation with the given UUID */
  public async void cancel_operation (string uuid) throws GLib.Error {
    debug ("Cancelling operation '%s'", uuid);

    unowned var entry = find_by_uuid (uuid);
    if (entry == null || entry.finished) { // FIXME: throw some error
      warning ("Can't cancel operation with uuid '%s': not found", uuid);
      return;
    }

    if (entry.finished) { // FIXME: throw some error
      warning ("Can't cancel operation '%s': already finished",
               entry.operation.description);
      return;
    }

    if (entry.is_cancelled ())
      return; // no-op

    entry.cancellable.cancel ();
  }

  /**
   * Undo the operation with the given UUID
   */
  public async void undo_operation (string uuid) throws GLib.Error {
    debug ("Undoing operation '%s'", uuid);

    unowned var entry = find_by_uuid (uuid);
    if (entry == null) { // FIXME: throw some error
      warning ("Can't undo operation with uuid '%s': not found", uuid);
      return;
    }

    if (!entry.operation.reversable || !entry.finished || entry.is_cancelled ()) {
      warning ("Can't undo operation with uuid '%s'", uuid);
      return;
    }

    yield entry.operation.undo ();
  }

  /**
   * Returns whether there are operations that are still unfinished
   */
  public bool has_pending_operations () {
    return (find_next_todo () != null);
  }

  /**
   * Flushes the current list of operaions. This will execute any operation
   * that was still scheduled for execution.
   */
  public async void flush () throws GLib.Error {
    if (!has_pending_operations ())
      return;

    debug ("Flushing %u operations", this.operations.length);

    GLib.Error? error = null;
    var entry = find_next_todo ();
    while (entry != null) {
      debug ("Flushing operation '%s'", entry.operation.description);
      try {
        yield execute_operation_now (entry);
      } catch (GLib.Error e) {
        // The others still have to be executed
        error = error ?? e;
      }
      entry = find_next_todo ();
    }

    this.operations.remove_range (0, this.operations.length);
    if (error != null)
      throw error;
  }

  private unowned OpEntry? find_next_todo () {
    for (uint i = 0; i < operations.length; i++) {
      unowned var entry = operations[i];
      if (!entry.over && !entry.is_cancelled ())
        return entry;
    }

    return null;
  }

  private unowned OpEntry? find_by_uuid (string uuid) {
    for (uint i = 0; i < operations.length; i++) {
      if (operations[i].operation.uuid == uuid)
        return operations[i];
    }

    return null;
  }

  private async void execute_operation_now (OpEntry entry) throws GLib.Error {
    // Somebody else had it executed in the meantime, and may still be at it
    if (entry.started) {
      while (!entry.over) {
        Timeout.add (20, execute_operation_now.callback);
        yield;
      }
      return;
    }

    // Check if it might've been cancelled in the meantime
    if (entry.is_cancelled ()) {
      throw new IOError.CANCELLED ("Operation '%s' was cancelled",
                                   entry.operation.description);
    }

    debug ("Starting execution of operation '%s' (%s)",
           entry.operation.description, entry.operation.uuid);
    entry.started = true;
    try {
      yield entry.operation.execute ();
      entry.finished = true;
    } finally {
      entry.over = true;
    }
    debug ("Finished operation '%s' (%s)",
           entry.operation.description, entry.operation.uuid);
  }
}
