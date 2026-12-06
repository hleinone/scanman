//! Image tags (`![caption](figure:ID)`) resolved to the image areas they show and to the
//! names of their crops (`p3-fig1.jpg`, numbered per page in the order the text shows them).
//! Only exports resolve them; the text keeps the tags.

use std::collections::BTreeMap;

use comrak::nodes::NodeValue;
use comrak::{Arena, parse_document};
use scanman_core::markdown::figure_id_of_target;

/// An image tag's area: on which page (0-based, in the document's order) and its crop's name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Resolved {
    pub page: usize,
    pub file_name: String,
}

/// The image targets in `text` in order, outside code.
pub fn image_targets(text: &str) -> Vec<String> {
    let arena = Arena::new();
    let root = parse_document(&arena, text, &crate::options());
    root.descendants()
        .filter_map(|n| match &n.data().value {
            NodeValue::Image(link) => Some(link.url.clone()),
            _ => None,
        })
        .collect()
}

/// The areas `text`'s image tags show, by area id. `pages`: each page's area ids, in the
/// document's order. A tag whose area isn't on any page isn't resolved.
pub fn resolve<S: AsRef<str>>(text: &str, pages: &[Vec<S>]) -> BTreeMap<String, Resolved> {
    let mut resolved = BTreeMap::new();
    let mut per_page: BTreeMap<usize, usize> = BTreeMap::new();
    for target in image_targets(text) {
        let Some(id) = figure_id_of_target(&target) else { continue };
        if resolved.contains_key(id) {
            continue;
        }
        let Some(page) = pages.iter().position(|ids| ids.iter().any(|x| x.as_ref() == id)) else { continue };
        let n = per_page.entry(page).or_insert(0);
        *n += 1;
        resolved.insert(id.to_owned(), Resolved { page, file_name: format!("p{}-fig{}.jpg", page + 1, n) });
    }
    resolved
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numbered_per_page_in_the_texts_order() {
        let text = "![Kartta](figure:b2)\n\n`![ei](figure:zz)`\n\nTeksti ![pieni](figure:a1) ja ![b](figure:b2)\n\n![Puuttuu](figure:q9)\n\n![Talo](figure:c3)";
        let pages = vec![vec!["a1", "b2"], vec![], vec!["c3"]];
        let resolved = resolve(text, &pages);
        assert_eq!(resolved.len(), 3);
        assert_eq!(resolved["b2"], Resolved { page: 0, file_name: "p1-fig1.jpg".into() });
        assert_eq!(resolved["a1"], Resolved { page: 0, file_name: "p1-fig2.jpg".into() });
        assert_eq!(resolved["c3"], Resolved { page: 2, file_name: "p3-fig1.jpg".into() });
    }
}
