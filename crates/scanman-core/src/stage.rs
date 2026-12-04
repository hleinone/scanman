//! The two stages of working on a set: Pages (scan, check and read the pages, improve them
//! with AI) and Finishing (the combined document: structure, spelling, export).

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SetStage {
    Pages,
    Finishing,
}

impl SetStage {
    /// The stage a set opens in: the last one used, if it can be; else Finishing once
    /// combined, Pages before.
    pub fn initial(saved: Option<SetStage>, combined: bool) -> SetStage {
        match saved {
            Some(SetStage::Pages) => SetStage::Pages,
            Some(SetStage::Finishing) if combined => SetStage::Finishing,
            _ if combined => SetStage::Finishing,
            _ => SetStage::Pages,
        }
    }

    /// Entering Finishing for a set not combined yet combines it first (after asking).
    pub fn needs_combining(target: SetStage, combined: bool) -> bool {
        target == SetStage::Finishing && !combined
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use SetStage::*;

    #[test]
    fn the_stage_a_set_opens_in() {
        assert_eq!(SetStage::initial(None, false), Pages);
        assert_eq!(SetStage::initial(None, true), Finishing);
        assert_eq!(SetStage::initial(Some(Pages), true), Pages, "the last stage used");
        assert_eq!(SetStage::initial(Some(Finishing), true), Finishing);
        assert_eq!(SetStage::initial(Some(Finishing), false), Pages, "not combined (any more)");
    }

    #[test]
    fn only_entering_finishing_uncombined_combines() {
        assert!(SetStage::needs_combining(Finishing, false));
        assert!(!SetStage::needs_combining(Finishing, true));
        assert!(!SetStage::needs_combining(Pages, false));
        assert!(!SetStage::needs_combining(Pages, true));
    }
}
