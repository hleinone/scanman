//! Undo and Redo of the changes the application makes in a set: image areas drawn, moved,
//! fitted or removed, and the whole-document changes (Combine Again, Add to Document, a
//! page's section replaced…), in one history per set, the last one last. ⌘Z in a text editor
//! undoes its typing first; then these.
//!
//! Nothing typed is ever thrown away: an area change puts each text back only if it's still as
//! the change left it, and typing in the document text ends the whole-document steps.

use super::{App, State, areas, document};
use crate::events::{AppResult, Event};
use crate::views::Undoable;

/// How many changes can be undone, per set.
const LIMIT: usize = 20;

/// A change that can be undone, and redone after.
pub(super) enum Step {
    Area(Box<areas::Change>),
    Document(document::Change),
}

impl Step {
    fn name(&self) -> Undoable {
        match self {
            Step::Area(c) => Undoable::Area(c.action),
            Step::Document(c) => Undoable::Document(c.action),
        }
    }
}

#[derive(Default)]
pub(super) struct History {
    undo: Vec<Step>,
    redo: Vec<Step>,
}

impl History {
    /// What Undo and Redo would take back or do again.
    pub(super) fn names(&self) -> (Option<Undoable>, Option<Undoable>) {
        (self.undo.last().map(Step::name), self.redo.last().map(Step::name))
    }

    /// Typing in the document text: the whole-document changes can't be undone or redone
    /// now. True if there were some.
    pub(super) fn typed(&mut self) -> bool {
        let had = self.undo.len() + self.redo.len();
        self.undo.retain(|s| matches!(s, Step::Area(_)));
        self.redo.retain(|s| matches!(s, Step::Area(_)));
        had != self.undo.len() + self.redo.len()
    }
}

impl State {
    /// A new change in set `set`: undone first, and what was undone can't be redone now.
    pub(super) fn record(&mut self, set: &str, step: Step) {
        let history = self.history.entry(set.to_owned()).or_default();
        history.undo.push(step);
        if history.undo.len() > LIMIT {
            history.undo.remove(0);
        }
        history.redo.clear();
    }
}

impl App {
    /// Takes set `set`'s last change back.
    pub fn undo(&self, set: &str) -> AppResult<()> {
        self.step(set, false)
    }

    /// Does the change last undone in set `set` again.
    pub fn redo(&self, set: &str) -> AppResult<()> {
        self.step(set, true)
    }

    fn step(&self, set: &str, forward: bool) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let changed = loop {
            let history = state.history.entry(set.to_owned()).or_default();
            let stack = if forward { &mut history.redo } else { &mut history.undo };
            let Some(step) = stack.pop() else { break None };
            let applied = match &step {
                Step::Area(c) => c.apply(&mut state, set, forward)?.map(|(page, doc)| (Some(page), doc)),
                Step::Document(c) => c.apply(&mut state, set, forward)?.then_some((None, true)),
            };
            // A step that no longer fits what's there is dropped (the next one is tried).
            if let Some(changed) = applied {
                let history = state.history.entry(set.to_owned()).or_default();
                if forward {
                    history.undo.push(step)
                } else {
                    history.redo.push(step)
                }
                break Some(changed);
            }
        };
        drop(state);
        let Some((page, document_changed)) = changed else { return Ok(()) };
        if let Some(page) = page {
            self.emit(Event::Page { set: set.to_owned(), page });
        }
        if document_changed {
            self.emit(Event::Document { set: set.to_owned() });
        }
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }
}
