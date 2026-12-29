/*
undo.js

Copyright 2026 Nihon Design Center.
This software is licensed under the MIT License. See LICENSE for details.
*/

/// The changes made to a text, to be taken back and made again.
///
/// A change is { start, removed, inserted, before, after }, the last two the
/// selections. Characters typed one after another are taken back together; a
/// newline, a composition, a deletion or a move of the caret begins another
export class UndoStack {
  constructor() {
    this.clear()
  }

  clear() {
    this.undos = []
    this.redos = []
    this.isOpen = false
  }

  get canUndo() { return this.undos.length > 0 }
  get canRedo() { return this.redos.length > 0 }

  /// Ends the run of typing
  close() { this.isOpen = false }

  /// `kind` is 'type' or 'delete' where the change goes on from one like it
  push(change, kind = null) {
    this.redos = []
    const last = this.undos.at(-1)
    if (this.isOpen && last?.kind === kind && kind) {
      if (kind === 'type' && !change.removed && change.start === last.start + last.inserted.length) {
        last.inserted += change.inserted
        last.after = change.after
        return
      }
      if (kind === 'delete' && !change.inserted && !last.inserted) {
        if (change.start + change.removed.length === last.start) {
          last.removed = change.removed + last.removed
          last.start = change.start
          last.after = change.after
          return
        }
        if (change.start === last.start) {
          last.removed += change.removed
          last.after = change.after
          return
        }
      }
    }
    this.undos.push({ ...change, kind })
    this.isOpen = kind !== null
  }

  /// The change to take back, as the replacement that does it
  undo() {
    const change = this.undos.pop()
    if (!change) return null
    this.redos.push(change)
    this.isOpen = false
    return { start: change.start, end: change.start + change.inserted.length, text: change.removed, selection: change.before }
  }

  redo() {
    const change = this.redos.pop()
    if (!change) return null
    this.undos.push(change)
    this.isOpen = false
    return { start: change.start, end: change.start + change.removed.length, text: change.inserted, selection: change.after }
  }
}
