//! Undo and Redo of the changes the application makes in a set: image areas drawn, moved,
//! fitted or removed, Claude's text put in a page, and page breaks set, in one history per set, the last one last. ⌘Z in
//! a text editor undoes its typing first; then these.
//!
//! Nothing typed is ever thrown away: an area change puts each text back only if it's still as
//! the change left it.

use uuid::Uuid;

use super::{App, State, areas, document};
use crate::events::{AppResult, Event};
use crate::views::Undoable;

/// How many changes can be undone, per set.
const LIMIT: usize = 20;

/// A change that can be undone, and redone after.
pub(super) enum Step {
    Area(Box<areas::Change>),
    Breaks(document::BreakChange),
}

impl Step {
    fn name(&self) -> Undoable {
        match self {
            Step::Area(c) => c.action,
            Step::Breaks(c) => Undoable::Breaks(c.action),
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

    /// Page `page`'s image, or its area on the image, changed: its area changes can be neither
    /// undone nor redone, as their areas were placed for what was there before.
    pub(super) fn forget_area_steps(&mut self, set: &str, page: Uuid) {
        if let Some(history) = self.history.get_mut(set) {
            let other = |s: &Step| !matches!(s, Step::Area(c) if c.page() == page);
            history.undo.retain(other);
            history.redo.retain(other);
        }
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
                Step::Breaks(c) => c.apply(&mut state, set, forward)?.then_some((None, true)),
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
