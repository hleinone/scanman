//! When to save typed text: shortly after typing stops, and at the latest after a while of
//! continuous typing, so a crash loses little. The caller supplies the clock, so the rule is
//! testable; the application turns `due` into a timer.

use std::time::Duration;

#[derive(Debug, Clone)]
pub struct Autosave {
    /// Quiet time after the last change before saving.
    pub delay: Duration,
    /// Longest time a change may wait while typing goes on.
    pub max_wait: Duration,
    first_change: Option<Duration>,
    last_change: Option<Duration>,
}

impl Default for Autosave {
    fn default() -> Self {
        Self::new(Duration::from_millis(800), Duration::from_secs(10))
    }
}

impl Autosave {
    pub fn new(delay: Duration, max_wait: Duration) -> Self {
        Self { delay, max_wait, first_change: None, last_change: None }
    }

    /// A change was made at `now` (time since any fixed start).
    pub fn changed(&mut self, now: Duration) {
        self.first_change.get_or_insert(now);
        self.last_change = Some(now);
    }

    pub fn is_dirty(&self) -> bool {
        self.last_change.is_some()
    }

    /// When the next save is due, if anything is unsaved.
    pub fn due_at(&self) -> Option<Duration> {
        let (first, last) = (self.first_change?, self.last_change?);
        Some((last + self.delay).min(first + self.max_wait))
    }

    /// Whether to save now.
    pub fn is_due(&self, now: Duration) -> bool {
        self.due_at().is_some_and(|due| now >= due)
    }

    /// The changes are saved (by the timer, or because the set or page is left).
    pub fn saved(&mut self) {
        self.first_change = None;
        self.last_change = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ms(n: u64) -> Duration {
        Duration::from_millis(n)
    }

    #[test]
    fn saves_shortly_after_typing_stops() {
        let mut a = Autosave::new(ms(800), ms(10_000));
        assert!(!a.is_dirty() && a.due_at().is_none());
        a.changed(ms(0));
        a.changed(ms(500));
        assert!(!a.is_due(ms(1_000)));
        assert!(a.is_due(ms(1_300)));
        a.saved();
        assert!(!a.is_due(ms(5_000)));
    }

    #[test]
    fn long_typing_still_saves_now_and_then() {
        let mut a = Autosave::new(ms(800), ms(10_000));
        for t in (0..=9_900).step_by(300) {
            a.changed(ms(t));
            assert!(!a.is_due(ms(t)), "at {t} ms");
        }
        assert_eq!(a.due_at(), Some(ms(10_000)), "ten seconds after the first unsaved change");
    }
}
