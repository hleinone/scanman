//! The fonts the PDFs are set in, built into the application: Libertinus Serif (SIL Open
//! Font License 1.1) and DejaVu Sans Mono (Bitstream Vera licence), copied from Typst's
//! assets. Their licences are in the `fonts` folder.

macro_rules! font {
    ($file:literal) => {
        include_bytes!(concat!("../fonts/", $file)).as_slice()
    };
}

/// Libertinus Serif Regular: the text, and the scan PDF's invisible text.
pub const SERIF: &[u8] = font!("LibertinusSerif-Regular.otf");

/// Every font, for Typst.
pub const ALL: [&[u8]; 8] = [
    SERIF,
    font!("LibertinusSerif-Bold.otf"),
    font!("LibertinusSerif-Italic.otf"),
    font!("LibertinusSerif-BoldItalic.otf"),
    font!("DejaVuSansMono.ttf"),
    font!("DejaVuSansMono-Bold.ttf"),
    font!("DejaVuSansMono-Oblique.ttf"),
    font!("DejaVuSansMono-BoldOblique.ttf"),
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_font_is_a_font() {
        for data in ALL {
            assert!(ttf_parser::Face::parse(data, 0).is_ok());
        }
    }
}
