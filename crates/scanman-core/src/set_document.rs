//! A set's combined document (Finishing): combining its pages, and keeping the document text
//! in step with pages added, removed or moved after combining. The Swift version's
//! `DocumentSet+Document`.

use std::collections::{HashMap, HashSet};

use uuid::Uuid;

use crate::document_text::{self, CombinedDocument};
use crate::line_joining::{self, HyphenPreference};
use crate::set::DocumentSet;

impl DocumentSet {
    /// The pages' texts combined into one, as Combine does: line by line with a marker line
    /// before each page after the first, then the lines joined into paragraphs (`preference`:
    /// the spelling of words broken over two lines).
    pub fn combined_pages(&self, preference: &mut dyn HyphenPreference) -> CombinedDocument {
        let texts: Vec<String> = self.pages().iter().map(|p| p.text()).collect();
        CombinedDocument {
            text: line_joining::join_with(&document_text::line_by_line(&texts), preference),
            page_ids: self.pages().iter().map(|p| p.id).collect(),
        }
    }

    /// Pages added after combining: not in the document text yet.
    pub fn pages_not_in_document(&self) -> Vec<Uuid> {
        let Some(doc) = self.document() else { return Vec::new() };
        let inside: HashSet<Uuid> = doc.page_ids.iter().copied().collect();
        self.pages().iter().map(|p| p.id).filter(|id| !inside.contains(id)).collect()
    }

    /// Pages removed after combining whose sections are still in the document text.
    pub fn removed_pages_in_document(&self) -> Vec<Uuid> {
        let Some(doc) = self.document() else { return Vec::new() };
        let present: HashSet<Uuid> = self.pages().iter().map(|p| p.id).collect();
        doc.page_ids.iter().copied().filter(|id| !present.contains(id)).collect()
    }

    /// The pages were moved since combining: their sections are in another order.
    pub fn page_order_changed(&self) -> bool {
        let Some(doc) = self.document() else { return false };
        let present: HashSet<Uuid> = self.pages().iter().map(|p| p.id).collect();
        let inside: HashSet<Uuid> = doc.page_ids.iter().copied().collect();
        let in_document: Vec<Uuid> = doc.page_ids.iter().copied().filter(|id| present.contains(id)).collect();
        let in_list: Vec<Uuid> = self.pages().iter().map(|p| p.id).filter(|id| inside.contains(id)).collect();
        in_document != in_list
    }

    /// The document with the new pages' texts (each joined) added after the page before
    /// each, with markers; `None` when there are none.
    pub fn adding_new_pages(&self, preference: &mut dyn HyphenPreference) -> Option<CombinedDocument> {
        let doc = self.document()?;
        let new: Vec<(Uuid, String)> = self
            .pages_not_in_document()
            .into_iter()
            .filter_map(|id| self.page(id).map(|p| (id, line_joining::join_with(&p.text(), preference))))
            .collect();
        if new.is_empty() {
            return None;
        }
        let order: Vec<Uuid> = self.pages().iter().map(|p| p.id).collect();
        let (text, page_ids) = document_text::adding_pages(&new, &doc.text, &doc.page_ids, &order);
        Some(CombinedDocument { text, page_ids })
    }

    /// The document without the removed pages' sections; `None` when there are none.
    pub fn removing_removed_pages(&self) -> Option<CombinedDocument> {
        let doc = self.document()?;
        let removed: HashSet<Uuid> = self.removed_pages_in_document().into_iter().collect();
        if removed.is_empty() {
            return None;
        }
        let (text, page_ids) = document_text::removing_pages(&removed, &doc.text, &doc.page_ids);
        Some(CombinedDocument { text, page_ids })
    }

    /// The document's sections in the pages' order; `None` when it already is.
    pub fn reordering_to_page_order(&self) -> Option<CombinedDocument> {
        let doc = self.document()?;
        if !self.page_order_changed() {
            return None;
        }
        let order: Vec<Uuid> = self.pages().iter().map(|p| p.id).collect();
        let (text, page_ids) = document_text::reordering_pages(&doc.text, &doc.page_ids, &order);
        Some(CombinedDocument { text, page_ids })
    }

    /// Each page's section of the document text, by page (none before combining).
    pub fn document_sections(&self) -> HashMap<Uuid, String> {
        self.document().map(|d| document_text::page_sections(&d.text, &d.page_ids)).unwrap_or_default()
    }

    /// The document with page `id`'s section replaced by `text`; `None` when the page has no
    /// marker in it (not in the document, or its marker was deleted).
    pub fn replacing_section(&self, id: Uuid, text: &str) -> Option<CombinedDocument> {
        let doc = self.document()?;
        let number = doc.page_ids.iter().position(|p| *p == id)? + 1;
        let text = document_text::replacing_page_section(number, &doc.text, text)?;
        Some(CombinedDocument { text, page_ids: doc.page_ids.clone() })
    }
}

#[cfg(test)]
mod tests {
    use crate::line_joining::NoPreference;
    use crate::set::Transfer;
    use crate::set::tests::Fixture;

    fn set_with_pages(f: &Fixture, texts: &[&str]) -> (crate::DocumentSet, Vec<uuid::Uuid>) {
        let mut set = f.open("Kirjeet");
        let ids: Vec<_> = texts
            .iter()
            .enumerate()
            .map(|(i, text)| {
                let id = set.add_page(&f.scan(&format!("sivu{i}.png")), Transfer::Copy).unwrap();
                set.set_edited_text(id, Some((*text).to_owned())).unwrap();
                id
            })
            .collect();
        (set, ids)
    }

    #[test]
    fn combining_joins_lines_and_marks_each_page() {
        let f = Fixture::new();
        let (set, ids) = set_with_pages(&f, &["Hyvä Liisa,\n\nkiitos kirjees-\ntä ja ter-", "veisistä.\n\nAino"]);
        let doc = set.combined_pages(&mut NoPreference);
        assert_eq!(doc.page_ids, ids);
        let shown = doc.text.replace(crate::document_text::MARKER_PREFIX, "#");
        assert_eq!(shown, "Hyvä Liisa,\n\nkiitos kirjeestä ja terveisistä.\n\n#2\n\nAino");
    }

    #[test]
    fn pages_added_removed_and_moved_after_combining() {
        let f = Fixture::new();
        let (mut set, ids) = set_with_pages(&f, &["# Yksi\n\nEnsimmäinen sivu.", "# Kaksi\n\nToinen sivu."]);
        set.set_document(Some(set.combined_pages(&mut NoPreference))).unwrap();
        assert!(set.pages_not_in_document().is_empty() && !set.page_order_changed());
        assert_eq!(set.adding_new_pages(&mut NoPreference), None);

        let third = set.add_page(&f.scan("sivu3.png"), Transfer::Copy).unwrap();
        set.set_edited_text(third, Some("# Kolme\n\nKolmas\nsivu.".into())).unwrap();
        assert_eq!(set.pages_not_in_document(), vec![third]);
        let added = set.adding_new_pages(&mut NoPreference).unwrap();
        assert_eq!(added.page_ids, vec![ids[0], ids[1], third]);
        assert!(added.text.ends_with("Kolmas sivu.\n"), "{:?}", added.text);
        set.set_document(Some(added)).unwrap();

        set.move_pages(&[2].into(), 0).unwrap();
        assert!(set.page_order_changed());
        let reordered = set.reordering_to_page_order().unwrap();
        assert_eq!(reordered.page_ids, vec![third, ids[0], ids[1]]);
        assert!(reordered.text.starts_with("# Kolme"), "{:?}", reordered.text);
        set.set_document(Some(reordered)).unwrap();
        assert!(!set.page_order_changed());

        set.remove_page(ids[1]).unwrap();
        assert_eq!(set.removed_pages_in_document(), vec![ids[1]]);
        let removed = set.removing_removed_pages().unwrap();
        assert!(!removed.text.contains("Toinen"), "{:?}", removed.text);
        set.set_document(Some(removed)).unwrap();
        assert!(set.removed_pages_in_document().is_empty());

        let sections = set.document_sections();
        assert_eq!(sections[&ids[0]], "# Yksi\n\nEnsimmäinen sivu.");
        let replaced = set.replacing_section(ids[0], "Ensimmäinen sivu, korjattu.").unwrap();
        assert!(replaced.text.contains("korjattu") && replaced.text.starts_with("# Kolme"));
    }
}
