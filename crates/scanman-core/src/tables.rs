//! Tables rebuilt from recognized lines' boxes: lines are grouped into rows by height on the
//! page, and a run of rows whose cells line up in the same columns is a table.

use std::collections::BTreeSet;

use crate::geometry::Rect;
use crate::text::{char_len, median};

/// A recognized line as the rules see it.
#[derive(Debug, Clone, PartialEq)]
pub struct Line<'a> {
    pub text: &'a str,
    /// Normalized, origin top-left.
    pub bbox: Rect,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Table {
    /// Cells by row, top first; "" for a blank cell.
    pub rows: Vec<Vec<String>>,
    /// The first row is a header.
    pub has_header: bool,
    /// Indices (into the lines given) of the lines that make up the table.
    pub line_indices: BTreeSet<usize>,
    /// Top of the table (normalized).
    pub top: f64,
}

/// How far apart (as a share of the page width) left edges may be and still be one column.
pub const COLUMN_TOLERANCE: f64 = 0.025;
/// Table cells are short; longer lines side by side are columns of prose, not a table.
pub const MAX_CELL_LENGTH: usize = 60;
pub const MAX_MEDIAN_CELL_LENGTH: usize = 30;

#[derive(Clone)]
struct Cell<'a> {
    index: usize,
    text: &'a str,
    bbox: Rect,
}

#[derive(Clone)]
struct Row<'a> {
    cells: Vec<Cell<'a>>,
    mid: f64,
    top: f64,
}

/// The tables among `lines`.
pub fn tables(lines: &[Line]) -> Vec<Table> {
    if lines.len() < 6 {
        return Vec::new();
    }
    let line_height = median(lines.iter().map(|l| l.bbox.height)).unwrap_or(0.0);

    // Rows, top first.
    let mut order: Vec<usize> = (0..lines.len()).collect();
    order.sort_by(|&a, &b| lines[a].bbox.mid_y().total_cmp(&lines[b].bbox.mid_y()));
    let mut rows: Vec<Row> = Vec::new();
    for index in order {
        let line = &lines[index];
        let cell = Cell { index, text: line.text, bbox: line.bbox };
        match rows.last_mut() {
            Some(last) if (last.mid - line.bbox.mid_y()).abs() <= line_height * 0.6 => {
                last.cells.push(cell);
                let n = last.cells.len() as f64;
                last.mid = (last.mid * (n - 1.0) + line.bbox.mid_y()) / n;
                last.top = last.top.min(line.bbox.min_y());
            }
            _ => rows.push(Row { cells: vec![cell], mid: line.bbox.mid_y(), top: line.bbox.min_y() }),
        }
    }
    for row in &mut rows {
        row.cells.sort_by(|a, b| a.bbox.min_x().total_cmp(&b.bbox.min_x()));
    }

    // Columns: left edges shared by at least three rows of two or more cells.
    let multi: Vec<&Row> = rows.iter().filter(|r| r.cells.len() >= 2).collect();
    let mut xs: Vec<f64> = multi.iter().flat_map(|r| r.cells.iter().map(|c| c.bbox.min_x())).collect();
    xs.sort_by(f64::total_cmp);
    let mut anchors: Vec<(f64, usize)> = Vec::new();
    for x in xs {
        if anchors.last().is_some_and(|&(last, _)| x - last <= COLUMN_TOLERANCE) {
            continue;
        }
        let count =
            multi.iter().filter(|r| r.cells.iter().any(|c| (c.bbox.min_x() - x).abs() <= COLUMN_TOLERANCE)).count();
        anchors.push((x, count));
    }
    let columns: Vec<f64> = anchors.iter().filter(|a| a.1 >= 3).map(|a| a.0).collect();
    if columns.len() < 2 {
        return Vec::new();
    }

    let column_of = |cell: &Cell| columns.iter().position(|x| (x - cell.bbox.min_x()).abs() <= COLUMN_TOLERANCE);
    // A row whose cells each start at a column and end before the next one.
    let fits = |row: &Row| {
        row.cells.iter().all(|cell| match column_of(cell) {
            Some(c) if char_len(cell.text) <= MAX_CELL_LENGTH => {
                c + 1 >= columns.len() || cell.bbox.max_x() < columns[c + 1] + COLUMN_TOLERANCE / 2.0
            }
            _ => false,
        })
    };

    let mut found = Vec::new();
    let mut i = 0;
    while i < rows.len() {
        if rows[i].cells.len() < 2 || !fits(&rows[i]) {
            i += 1;
            continue;
        }
        let mut j = i;
        while j + 1 < rows.len() && fits(&rows[j + 1]) {
            j += 1;
        }
        // A one-cell row at the end is more likely the text after the table.
        while j > i && rows[j].cells.len() < 2 {
            j -= 1;
        }
        let run = &rows[i..=j];
        let cells: Vec<&Cell> = run.iter().flat_map(|r| r.cells.iter()).collect();
        let used: BTreeSet<usize> = cells.iter().filter_map(|c| column_of(c)).collect();
        let median_length = median(cells.iter().map(|c| char_len(c.text))).unwrap_or(0);
        if run.iter().filter(|r| r.cells.len() >= 2).count() >= 3
            && used.len() >= 2
            && median_length <= MAX_MEDIAN_CELL_LENGTH
        {
            let used_columns: Vec<usize> = used.into_iter().collect();
            let grid = run
                .iter()
                .map(|row| {
                    let mut out = vec![String::new(); used_columns.len()];
                    for cell in &row.cells {
                        let Some(k) = column_of(cell).and_then(|c| used_columns.iter().position(|&u| u == c)) else {
                            continue;
                        };
                        if !out[k].is_empty() {
                            out[k].push(' ');
                        }
                        out[k].push_str(cell.text);
                    }
                    out
                })
                .collect();
            // A header stands apart: a clearly bigger gap under it than between the other rows.
            let has_header = run.len() >= 4 && {
                let gaps = run[1..].windows(2).map(|w| w[1].mid - w[0].mid);
                run[1].mid - run[0].mid > 1.5 * median(gaps).unwrap_or(f64::INFINITY)
            };
            found.push(Table {
                rows: grid,
                has_header,
                line_indices: cells.iter().map(|c| c.index).collect(),
                top: run[0].top,
            });
        }
        i = j + 1;
    }
    found
}

/// The table as Markdown pipe-table lines. Without a header, the header row is empty.
pub fn markdown(table: &Table) -> Vec<String> {
    let Some(width) = table.rows.iter().map(Vec::len).max().filter(|&w| w > 0) else { return Vec::new() };
    let line = |cells: &[String]| {
        let cells: Vec<String> =
            (0..width).map(|k| cells.get(k).map(|c| c.replace('|', "\\|")).unwrap_or_default()).collect();
        format!("| {} |", cells.join(" | "))
    };
    let (header, body): (Vec<String>, &[Vec<String>]) = if table.has_header {
        (table.rows[0].clone(), &table.rows[1..])
    } else {
        (vec![String::new(); width], &table.rows[..])
    };
    let mut out = vec![line(&header), format!("|{}", " --- |".repeat(width))];
    out.extend(body.iter().map(|r| line(r)));
    out
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A line at a top and left edge.
    pub(crate) fn line(text: &str, top: f64, x: f64, width: f64) -> (String, Rect) {
        (text.to_owned(), Rect::new(x, top, width, 0.014))
    }

    /// Role | title | name, with a second person under one role, as on a list of members.
    pub(crate) fn members() -> Vec<(String, Rect)> {
        let rows: [(Option<&str>, &str, &str); 5] = [
            (Some("Puheenjohtaja"), "toimitusjohtaja", "Virtanen"),
            (Some("Sihteeri"), "kamreeri", "Koskinen"),
            (Some("Rahastonhoitaja"), "kirjanpitäjä", "Laine"),
            (None, "tilintarkastaja", "Heikkinen"),
            (Some("Jäsen"), "opettaja", "Järvinen"),
        ];
        let mut lines = vec![line("Jäsenluettelo kyläyhdistyksestä", 0.07, 0.19, 0.6)];
        for (i, row) in rows.iter().enumerate() {
            let top = 0.11 + i as f64 * 0.016;
            // Columns' tops differ a little, as on a slightly tilted scan.
            if let Some(role) = row.0 {
                lines.push(line(role, top + 0.003, 0.194, 0.12));
            }
            lines.push(line(row.1, top + 0.001, 0.405, 0.12));
            lines.push(line(row.2, top, 0.62, 0.12));
        }
        lines.push(line("Lähde: arkisto, jossa lista on säilytetty.", 0.3, 0.19, 0.6));
        lines
    }

    fn view(lines: &[(String, Rect)]) -> Vec<Line<'_>> {
        lines.iter().map(|(t, b)| Line { text: t, bbox: *b }).collect()
    }

    #[test]
    fn finds_a_three_column_table_with_blank_cells() {
        let lines = members();
        let found = tables(&view(&lines));
        assert_eq!(found.len(), 1);
        let table = &found[0];
        assert_eq!(table.rows.len(), 5);
        assert_eq!(table.rows[0], ["Puheenjohtaja", "toimitusjohtaja", "Virtanen"]);
        assert_eq!(table.rows[3], ["", "tilintarkastaja", "Heikkinen"]);
        assert!(!table.has_header);
        // The title and the note after it aren't part of it.
        assert!(!table.line_indices.contains(&0));
        assert!(!table.line_indices.contains(&(lines.len() - 1)));
        assert_eq!(
            markdown(table),
            [
                "|  |  |  |",
                "| --- | --- | --- |",
                "| Puheenjohtaja | toimitusjohtaja | Virtanen |",
                "| Sihteeri | kamreeri | Koskinen |",
                "| Rahastonhoitaja | kirjanpitäjä | Laine |",
                "|  | tilintarkastaja | Heikkinen |",
                "| Jäsen | opettaja | Järvinen |",
            ]
        );
    }

    #[test]
    fn two_column_prose_is_not_a_table() {
        let mut prose = Vec::new();
        for i in 0..8 {
            let top = 0.1 + i as f64 * 0.02;
            prose.push(line("Eila souti iltaisin saaren ympäri ja", top, 0.08, 0.4));
            prose.push(line("seuran johtokunta oli jo keväällä merkinnyt kaikki pyydykset", top, 0.52, 0.4));
        }
        assert!(tables(&view(&prose)).is_empty());
        // A letter's name and date on one line isn't a table either.
        let letter = [line("Matti Meikäläinen", 0.05, 0.1, 0.12), line("Kaupunki, 1.1.1990", 0.05, 0.6, 0.12)];
        assert!(tables(&view(&letter)).is_empty());
    }

    #[test]
    fn header_when_the_first_row_stands_apart() {
        let mut lines = vec![line("Tehtävä", 0.1, 0.2, 0.12), line("Nimi", 0.1, 0.5, 0.12)];
        for i in 0..4 {
            let top = 0.14 + i as f64 * 0.016;
            lines.push(line(&format!("tehtävä {i}"), top, 0.2, 0.12));
            lines.push(line(&format!("nimi {i}"), top, 0.5, 0.12));
        }
        let found = tables(&view(&lines));
        let table = found.first().expect("a table");
        assert!(table.has_header);
        assert_eq!(markdown(table)[..2], ["| Tehtävä | Nimi |", "| --- | --- |"]);
    }

    #[test]
    fn pipes_in_cells_are_escaped() {
        let table = Table {
            rows: vec![vec!["a|b".into(), "c".into()]],
            has_header: false,
            line_indices: BTreeSet::new(),
            top: 0.0,
        };
        assert_eq!(markdown(&table)[2], "| a\\|b | c |");
    }
}
