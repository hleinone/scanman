//! The document's date: as exact as it is known. Stored as an ISO-style string that keeps the
//! precision ("1987-03-14", "2022-07", "2001") and typed as "14.3.1987" (or, in English,
//! "Mar 14, 1987"). Shown in the UI's language by the UI, not here.

use jiff::civil::Date;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum DocumentDate {
    #[default]
    None,
    Day {
        year: i16,
        month: i8,
        day: i8,
    },
    Month {
        year: i16,
        month: i8,
    },
    Year(i16),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Precision {
    Day,
    Month,
    Year,
    None,
}

fn ints<'a>(parts: impl IntoIterator<Item = &'a str>) -> Option<Vec<i64>> {
    parts
        .into_iter()
        .map(|p| if !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()) { p.parse().ok() } else { None })
        .collect()
}

/// The months in the UI's languages, for dates typed with a month's name ("Mar 14, 1987",
/// "14. März 1987", "14 mars 1987"), also without their accents ("fevrier").
const MONTHS: [&[&str]; 12] = [
    &["january", "januar", "enero", "janvier", "januari"],
    &["february", "februar", "febrero", "février", "fevrier", "februari"],
    &["march", "märz", "maerz", "marzo", "mars"],
    &["april", "abril", "avril"],
    &["may", "mai", "mayo", "maj"],
    &["june", "juni", "junio", "juin"],
    &["july", "juli", "julio", "juillet"],
    &["august", "agosto", "août", "aout", "augusti"],
    &["september", "septiembre", "setiembre", "septembre"],
    &["october", "oktober", "octubre", "octobre"],
    &["november", "noviembre", "novembre"],
    &["december", "dezember", "diciembre", "décembre", "decembre"],
];

/// The month a word names: a name or its first three letters or more, when they name only one
/// month ("jui" could be juin or juillet).
fn month_named(word: &str) -> Option<i64> {
    let word = word.to_lowercase();
    (word.chars().count() >= 3).then_some(())?;
    let mut months = MONTHS.iter().enumerate().filter(|(_, names)| names.iter().any(|n| n.starts_with(&word)));
    let (month, _) = months.next()?;
    months.next().is_none().then_some(month as i64 + 1)
}

impl DocumentDate {
    /// Reads a stored date: "1987-03-14", "2022-07" or "2001". Anything else is no date.
    pub fn from_stored(stored: &str) -> Self {
        let s = stored.trim();
        let dashed: Vec<&str> = s.split('-').collect();
        if dashed[0].len() != 4 {
            return Self::None;
        }
        match (dashed.len(), ints(dashed.iter().copied())) {
            (1, Some(n)) => Self::valid(n[0], None, None),
            (2, Some(n)) => Self::valid(n[0], Some(n[1]), None),
            (3, Some(n)) => Self::valid(n[0], Some(n[1]), Some(n[2])),
            _ => Self::None,
        }
    }

    /// Reads a date as it's written, typed or quoted from a document: "14.3.1987", "7.2022",
    /// "7/2022", "2001" (and the stored forms), or with a month's name in a UI language:
    /// "Mar 14, 1987", "14 March 1987", "March 1987", "14 mars 1987". Anything else is no date.
    pub fn from_typed(typed: &str) -> Self {
        let s = typed.trim();
        if let Some(date) = Self::from_named(s) {
            return date;
        }
        let dotted: Vec<&str> = s.split('.').collect();
        let slashed: Vec<&str> = s.split('/').collect();
        // Any year when it's whole: the UI writes early ones short ("14.3.50").
        if dotted.len() == 3 && (1..=4).contains(&dotted[2].len()) && dotted[..2].iter().all(|p| p.len() <= 2) {
            return ints(dotted).map_or(Self::None, |n| Self::valid(n[2], Some(n[1]), Some(n[0])));
        }
        if dotted.len() == 2 && dotted[1].len() == 4 {
            return ints(dotted).map_or(Self::None, |n| Self::valid(n[1], Some(n[0]), None));
        }
        if slashed.len() == 2 && slashed[1].len() == 4 {
            return ints(slashed).map_or(Self::None, |n| Self::valid(n[1], Some(n[0]), None));
        }
        Self::from_stored(s)
    }

    /// A date with a month's name; None when no word is a month's.
    fn from_named(s: &str) -> Option<Self> {
        // Spanish writes "14 de marzo de 1987".
        let words: Vec<&str> =
            s.split([' ', ',', '.']).filter(|w| !w.is_empty() && !w.eq_ignore_ascii_case("de")).collect();
        let at = words.iter().position(|w| w.chars().all(char::is_alphabetic) && month_named(w).is_some())?;
        let month = month_named(words[at])?;
        let numbers: Vec<&str> = words.iter().enumerate().filter(|(i, _)| *i != at).map(|(_, w)| *w).collect();
        let date = match ints(numbers.iter().copied()) {
            // A year alone has at least three digits ("March 14" is no year).
            Some(n) if n.len() == 1 && numbers[0].len() >= 3 => Self::valid(n[0], Some(month), None),
            // The day first, then the year, as the UI writes even early years ("Mar 14, 50").
            Some(n) if n.len() == 2 && numbers[0].len() <= 2 => Self::valid(n[1], Some(month), Some(n[0])),
            _ => Self::None,
        };
        Some(date)
    }

    /// The year field's value as typed, when it's a whole year (1–9999).
    pub fn typed_year(text: &str) -> Option<i16> {
        let n = ints([text.trim()])?[0];
        (1..=9999).contains(&n).then_some(n as i16)
    }

    /// The date if it's a real one (a month 1–12, a day that month has), else none.
    fn valid(year: i64, month: Option<i64>, day: Option<i64>) -> Self {
        if !(1..=9999).contains(&year) {
            return Self::None;
        }
        let year = year as i16;
        match (month, day) {
            (None, _) => Self::Year(year),
            (Some(m), None) if (1..=12).contains(&m) => Self::Month { year, month: m as i8 },
            (Some(m), Some(d)) if (1..=12).contains(&m) && (1..=31).contains(&d) => {
                match Date::new(year, m as i8, d as i8) {
                    Ok(_) => Self::Day { year, month: m as i8, day: d as i8 },
                    Err(_) => Self::None,
                }
            }
            _ => Self::None,
        }
    }

    /// The stored form: "1987-03-14", "2022-07", "2001", "".
    pub fn stored(&self) -> String {
        match *self {
            Self::None => String::new(),
            Self::Day { year, month, day } => format!("{year:04}-{month:02}-{day:02}"),
            Self::Month { year, month } => format!("{year:04}-{month:02}"),
            Self::Year(year) => format!("{year:04}"),
        }
    }

    /// As typed in the day field: "14.3.1987", "7.2022", "2001".
    pub fn typed(&self) -> String {
        match *self {
            Self::None => String::new(),
            Self::Day { year, month, day } => format!("{day}.{month}.{year}"),
            Self::Month { year, month } => format!("{month}.{year}"),
            Self::Year(year) => year.to_string(),
        }
    }

    pub fn precision(&self) -> Precision {
        match self {
            Self::Day { .. } => Precision::Day,
            Self::Month { .. } => Precision::Month,
            Self::Year(_) => Precision::Year,
            Self::None => Precision::None,
        }
    }

    pub fn year(&self) -> Option<i16> {
        match *self {
            Self::Day { year, .. } | Self::Month { year, .. } | Self::Year(year) => Some(year),
            Self::None => None,
        }
    }

    pub fn month(&self) -> Option<i8> {
        match *self {
            Self::Day { month, .. } | Self::Month { month, .. } => Some(month),
            _ => None,
        }
    }

    /// The same date made as exact as `precision`, keeping what's known; what isn't comes from
    /// `today` (a day picked from only a year starts on its 1 January).
    pub fn with_precision(&self, precision: Precision, today: Date) -> Self {
        let year = self.year().unwrap_or(today.year());
        match precision {
            Precision::None => Self::None,
            Precision::Year => Self::Year(year),
            Precision::Month => {
                let month = self.month().unwrap_or(if self.year().is_none() { today.month() } else { 1 });
                Self::Month { year, month }
            }
            Precision::Day => match *self {
                Self::Day { .. } => *self,
                Self::Month { year, month } => Self::Day { year, month, day: 1 },
                Self::Year(year) => Self::Day { year, month: 1, day: 1 },
                Self::None => Self::Day { year: today.year(), month: today.month(), day: today.day() },
            },
        }
    }

    /// The exact date, for a date picker.
    pub fn as_date(&self) -> Option<Date> {
        match *self {
            Self::Day { year, month, day } => Date::new(year, month, day).ok(),
            _ => None,
        }
    }

    pub fn from_date(date: Date) -> Self {
        Self::Day { year: date.year(), month: date.month(), day: date.day() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use jiff::civil::date;

    #[test]
    fn stored_forms_keep_the_precision() {
        assert_eq!(DocumentDate::from_stored("1987-03-14"), DocumentDate::Day { year: 1987, month: 3, day: 14 });
        assert_eq!(DocumentDate::from_stored("2022-07"), DocumentDate::Month { year: 2022, month: 7 });
        assert_eq!(DocumentDate::from_stored("2001"), DocumentDate::Year(2001));
        assert_eq!(DocumentDate::from_stored(""), DocumentDate::None);
        assert_eq!(DocumentDate::from_stored("  "), DocumentDate::None);
        for stored in ["1987-03-14", "2022-07", "2001", "0950-03"] {
            assert_eq!(DocumentDate::from_stored(stored).stored(), stored);
        }
    }

    #[test]
    fn other_text_is_no_stored_date() {
        for text in ["14.3.1987", "7/2022", "2022-13", "31.2.2000", "kesällä 1950", "1950-luku", "noin 1950", "12.3."]
        {
            assert_eq!(DocumentDate::from_stored(text), DocumentDate::None, "{text}");
        }
    }

    #[test]
    fn typed_dates_are_read() {
        assert_eq!(DocumentDate::from_typed("14.3.1987").stored(), "1987-03-14");
        assert_eq!(DocumentDate::from_typed("05.01.1950").stored(), "1950-01-05");
        assert_eq!(DocumentDate::from_typed("7/2022").stored(), "2022-07");
        assert_eq!(DocumentDate::from_typed("7.2022").stored(), "2022-07");
        assert_eq!(DocumentDate::from_typed(" 1950 ").stored(), "1950");
        assert_eq!(DocumentDate::from_typed("1987-03-14").stored(), "1987-03-14");
        let day = DocumentDate::Day { year: 1987, month: 3, day: 14 };
        assert_eq!(day.typed(), "14.3.1987");
        assert_eq!(DocumentDate::from_typed(&day.typed()), day);
        for text in ["31.2.2000", "13/2022", "2022-13", "kesällä 1950", "1950-luku", "noin 1950", "12.3.", "29.2.1900"]
        {
            assert_eq!(DocumentDate::from_typed(text), DocumentDate::None, "{text}");
        }
        assert_eq!(DocumentDate::from_typed("29.2.2000").stored(), "2000-02-29");
    }

    #[test]
    fn dates_with_english_month_names() {
        for text in ["Mar 14, 1987", "March 14 1987", "14 March 1987", "14 mar. 1987", "SEPT 14, 1987"] {
            let month = if text.to_lowercase().starts_with("sept") { "09" } else { "03" };
            assert_eq!(DocumentDate::from_typed(text).stored(), format!("1987-{month}-14"), "{text}");
        }
        assert_eq!(DocumentDate::from_typed("June 1950").stored(), "1950-06");
        assert_eq!(DocumentDate::from_typed("Jan 5, 0950").stored(), "0950-01-05");
        assert_eq!(DocumentDate::from_typed("Mar 14, 50").stored(), "0050-03-14");
        assert_eq!(DocumentDate::from_typed("14.3.50").stored(), "0050-03-14");
        for text in ["Feb 30, 2000", "Mar 1987 14", "Ma 14, 1987", "Jui 1950", "March", "March 14"] {
            assert_eq!(DocumentDate::from_typed(text), DocumentDate::None, "{text}");
        }
    }

    #[test]
    fn dates_with_month_names_in_the_ui_languages() {
        // As the UI shows a day in German, Spanish, French and Swedish, and as people write it.
        for (text, stored) in [
            ("14. März 1987", "1987-03-14"),
            ("14 ene 1987", "1987-01-14"),
            ("14 de agosto de 1987", "1987-08-14"),
            ("14 sept 1987", "1987-09-14"),
            ("14 févr. 1987", "1987-02-14"),
            ("14 août 1987", "1987-08-14"),
            ("14 juil. 1987", "1987-07-14"),
            ("14 juin 1987", "1987-06-14"),
            ("14 déc. 1987", "1987-12-14"),
            ("14 maj 1987", "1987-05-14"),
            ("14 okt. 1987", "1987-10-14"),
            ("Juni 1950", "1950-06"),
            ("diciembre 1950", "1950-12"),
        ] {
            assert_eq!(DocumentDate::from_typed(text).stored(), stored, "{text}");
        }
    }

    #[test]
    fn typed_year() {
        assert_eq!(DocumentDate::typed_year("1950"), Some(1950));
        assert_eq!(DocumentDate::typed_year(" 19 "), Some(19));
        assert_eq!(DocumentDate::typed_year("19x"), None);
        assert_eq!(DocumentDate::typed_year("0"), None);
        assert_eq!(DocumentDate::typed_year("10000"), None);
    }

    #[test]
    fn changing_precision_keeps_what_is_known() {
        let today = date(2026, 6, 15);
        let day = DocumentDate::Day { year: 1987, month: 3, day: 14 };
        assert_eq!(day.with_precision(Precision::Month, today), DocumentDate::Month { year: 1987, month: 3 });
        assert_eq!(day.with_precision(Precision::Year, today), DocumentDate::Year(1987));
        assert_eq!(day.with_precision(Precision::None, today), DocumentDate::None);
        let year = DocumentDate::Year(1950);
        assert_eq!(year.with_precision(Precision::Month, today), DocumentDate::Month { year: 1950, month: 1 });
        assert_eq!(year.with_precision(Precision::Day, today), DocumentDate::Day { year: 1950, month: 1, day: 1 });
        let month = DocumentDate::Month { year: 1950, month: 7 };
        assert_eq!(month.with_precision(Precision::Day, today), DocumentDate::Day { year: 1950, month: 7, day: 1 });
        // From nothing: today.
        assert_eq!(
            DocumentDate::None.with_precision(Precision::Day, today),
            DocumentDate::Day { year: 2026, month: 6, day: 15 }
        );
        assert_eq!(DocumentDate::None.with_precision(Precision::Year, today), DocumentDate::Year(2026));
    }

    #[test]
    fn the_pickers_date_is_the_same_day() {
        let day = DocumentDate::Day { year: 1950, month: 1, day: 1 };
        assert_eq!(DocumentDate::from_date(day.as_date().unwrap()), day);
        assert_eq!(DocumentDate::Year(1950).as_date(), None);
    }
}
