//! The spelling part of a language pack: the language's dictionary, and the spelling helper
//! (`scanman-spell`, GPL-2.0-or-later, a separate program) the first time one is needed. Both
//! are pinned and checked like the pack's other parts.
//!
//! - Finnish is Voikko's dictionary (voikko-fi 2.5), from Scanman's own release
//!   `spell-data-1`.
//! - The other languages are Hunspell dictionaries from wooorm/dictionaries at one commit.
//!   Each comes with its licence file (Estonian's has none there; its licence is named).
//!   Danish isn't offered: spellbook can't read its `.dic` (a word with a `/` in it).
//! - The helper is built for macOS (arm64 and x86_64 in one) by
//!   `app/scripts/spelling-release.sh` and comes from Scanman's release `spell-helper-1`.
//!   There's no helper for other systems yet: there, packs have no spelling part.

/// The wooorm/dictionaries commit the Hunspell dictionaries come from (2024-09-09).
pub const WOOORM_COMMIT: &str = "8cfea406b505e4d7df52d5a19bce525df98c54ab";
const WOOORM_URL: &str = "https://raw.githubusercontent.com/wooorm/dictionaries";
/// Scanman's own releases.
const RELEASES_URL: &str = "https://github.com/hleinone/scanman/releases/download";

/// The helper's file name in the spelling folder (as `scanman_text::SPELL_PROGRAM`).
pub const HELPER_PROGRAM: &str = "scanman-spell";
pub const HELPER_LICENCE: &str = "GPL-2.0-or-later";

/// Where a file comes from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Source {
    /// `dictionaries/<folder>/<file>` in wooorm/dictionaries at `WOOORM_COMMIT`.
    Wooorm { folder: &'static str, file: &'static str },
    /// An asset of one of Scanman's releases.
    Release { tag: &'static str, file: &'static str },
}

/// One file to download: kept under `name`, or (`unpack`) a `.tar.gz` whose files go into
/// the folder.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SpellFile {
    pub source: Source,
    pub sha256: &'static str,
    pub size: u64,
    pub name: &'static str,
    pub unpack: bool,
}

impl SpellFile {
    pub fn url(&self) -> String {
        match self.source {
            Source::Wooorm { folder, file } => format!("{WOOORM_URL}/{WOOORM_COMMIT}/dictionaries/{folder}/{file}"),
            Source::Release { tag, file } => format!("{RELEASES_URL}/{tag}/{file}"),
        }
    }
}

/// Which engine reads a dictionary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Engine {
    Voikko,
    Hunspell,
}

/// A language's spelling dictionary: `<spelling folder>/<tag>/`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Dictionary {
    pub tag: &'static str,
    pub engine: Engine,
    /// SPDX licence expression, shown with the download.
    pub licence: &'static str,
    pub files: &'static [SpellFile],
    /// The files that are there once it's downloaded.
    pub present: &'static [&'static str],
}

impl Dictionary {
    pub fn size(&self) -> u64 {
        self.files.iter().map(|f| f.size).sum()
    }
}

const fn wooorm(folder: &'static str, file: &'static str, sha256: &'static str, size: u64) -> SpellFile {
    SpellFile { source: Source::Wooorm { folder, file }, sha256, size, name: file, unpack: false }
}

const HUNSPELL_FILES: &[&str] = &["index.aff", "index.dic"];

const fn hunspell(tag: &'static str, licence: &'static str, files: &'static [SpellFile]) -> Dictionary {
    Dictionary { tag, engine: Engine::Hunspell, licence, files, present: HUNSPELL_FILES }
}

pub const DICTIONARIES: &[Dictionary] = &[
    Dictionary {
        tag: "fi",
        engine: Engine::Voikko,
        licence: "GPL-2.0-or-later",
        files: &[SpellFile {
            source: Source::Release { tag: "spell-data-1", file: "voikko-fi-2.5.tar.gz" },
            sha256: "2a7b729bb2461e0f782f1eeb73f7df134de9496115b107c1179ea4d9ddca8953",
            size: 1_654_374,
            name: "voikko-fi-2.5.tar.gz",
            unpack: true,
        }],
        present: &["5/mor-standard/index.txt", "5/mor-standard/mor.vfst"],
    },
    hunspell(
        "en",
        "(MIT AND BSD)",
        &[
            wooorm("en", "index.aff", "8ae1f19d4840d957728ad90555d5a8dff6cc5c046279c95ff0c00fc0a0136c7b", 3086),
            wooorm("en", "index.dic", "f0b1a234bd178bdd01875b2a392a9647f888b8fe879f79c52aae62c2759b3647", 551762),
            wooorm("en", "license", "2a7e8d8ae9e8facc84818546ae2a8d83aec5e9c80a675ff789acd1c338b53b3d", 15731),
        ],
    ),
    hunspell(
        "sv",
        "LGPL-3.0",
        &[
            wooorm("sv", "index.aff", "ff8ddb979daa9f128e7489ece5edd666ada7af787933221543b7cecb2b3ed478", 18581),
            wooorm("sv", "index.dic", "540ff8d0d9b05aae66dd919625d3a0bd25026d1e157027e6602e5dd11a07b645", 2344199),
            wooorm("sv", "license", "1314b6004bff32053ca25aca5fc419e905d75a6d49f9f9825baf4f02298af6d9", 378),
        ],
    ),
    hunspell(
        "de",
        "(GPL-2.0 OR GPL-3.0)",
        &[
            wooorm("de", "index.aff", "57fdd1b16aac2131003c91e0cf2a488becb970382a402a9ce089307301cb3ef0", 19199),
            wooorm("de", "index.dic", "b5c781a0cf6f285fb6b9b8ab02fbea104b987104a1efdda8a835837e89e3ec77", 1118194),
            wooorm("de", "license", "03abf202c6e207d41f054083cafccbb174a30f6b330ea8dba3aeef0a279cb83e", 760),
        ],
    ),
    hunspell(
        "fr",
        "MPL-2.0",
        &[
            wooorm("fr", "index.aff", "05a735d34c912e4e381ff08ee7c747923ccf5cf9dca81d8467982fa1ca51c2b7", 199870),
            wooorm("fr", "index.dic", "984e933237bc1224a48f42828233be9b03228260ef67aa8e2bdddcd03a26230d", 1229133),
            wooorm("fr", "license", "0c785aebc7aae8aa00b8163e9b3219a8785a9900b71e85475204e48a5651ced4", 2758),
        ],
    ),
    hunspell(
        "es",
        "(GPL-3.0 OR LGPL-3.0 OR MPL-1.1)",
        &[
            wooorm("es", "index.aff", "892039d59db11d747061b81c3a92a52d48ba0e055b5835af1943cbd3c2fba85b", 167135),
            wooorm("es", "index.dic", "907f786a8ceb3456722b20ad91dd4dbe99c5c16e45015ea63155e36f26b06d2c", 706202),
            wooorm("es", "license", "a21581497f07b5e550e438d26890ea2b1704492357de67740613bd589b1c652a", 2596),
        ],
    ),
    hunspell(
        "it",
        "GPL-3.0",
        &[
            wooorm("it", "index.aff", "5770cd3e16d494c045b4a9a4a9fcd7962577e642d0384a7129c020a12cdd2c79", 70020),
            wooorm("it", "index.dic", "b1348fbdb6f441ea9dd7e33b2cfcb96ead39ccd5e48bf894972774cd5aa86abb", 1295754),
            wooorm("it", "license", "e48a7f7b3ec37ebb2c0d625528a7a677818de039bbae43e8f2c1dce6fd2a13e6", 38596),
        ],
    ),
    hunspell(
        "nl",
        "(BSD-3-Clause OR CC-BY-3.0)",
        &[
            wooorm("nl", "index.aff", "b430d9cf5f4170d9e5072397927e1402b34aa877d1f4c8fbc00dab6370d87312", 46732),
            wooorm("nl", "index.dic", "be192fdc36efd39dde0fb9a5a113143e0a906782e81ed68a74a710edced378d0", 2489166),
            wooorm("nl", "license", "fd9e95c360245eab3c388885062820754785faa4123964994cfdecb950b71948", 25817),
        ],
    ),
    hunspell(
        "no",
        "GPL-2.0",
        &[
            wooorm("nb", "index.aff", "515a1e5f32ffa555d253c827830420dc5bb1d9a59ea9f720729acb0874c6a8c3", 17381),
            wooorm("nb", "index.dic", "e97fdf7f441b3c46e1d0761a8ad25fa1883d0977d70ea8cb04751cb1c47fa10e", 5349724),
            wooorm("nb", "license", "583b1f60fd05cd7dec21293ebfb1f9f1d5b50d217521ef4f76287b50f2824770", 284),
        ],
    ),
    hunspell(
        "et",
        "LGPL-2.1",
        &[
            wooorm("et", "index.aff", "f568a1003d9d49d377e87e35a4b712a243b4490ef0647992c85169d46ed948e3", 240016),
            wooorm("et", "index.dic", "237ff31093ec03c7f992919b8e7c9a4d3df90cdef9859edab571ebff42c9f5e8", 4457441),
        ],
    ),
    hunspell(
        "pt",
        "(LGPL-3.0 OR MPL-2.0)",
        &[
            wooorm("pt", "index.aff", "a9f3621b94eb4d6838474bf9982027758e77dcb248815f49409b1a4a477dbd27", 979789),
            wooorm("pt", "index.dic", "32e2edd83541d58613bcc83ef731a79aadf85ed57e977a16c6b5f711a7a36cee", 4477692),
            wooorm("pt", "license", "bb064f3db7ba5f5536da7d079773f692c5f928822e8aebc3d78259ff6cceb9e5", 1461),
        ],
    ),
    hunspell(
        "pl",
        "(GPL-3.0 OR LGPL-3.0 OR MPL-2.0)",
        &[
            wooorm("pl", "index.aff", "de7b54a8fa37562d58b481cf3d87a63e3dcc2d74021f6403eb0e4f5df9ecc225", 268824),
            wooorm("pl", "index.dic", "74b6155391025419967c26913541b55b36d58e80b1028037d4a0b8ddcb18d0b7", 4683579),
            wooorm("pl", "license", "8bb92c291eb431ffe32f7c42a719a0b54acf2851690fe12ca292e248a12a37e6", 2138),
        ],
    ),
];

/// The helper for this system, if there's one: a `.tar.gz` holding `scanman-spell`, its
/// licence and its source notice, unpacked into the spelling folder.
#[cfg(target_os = "macos")]
pub const HELPER: Option<SpellFile> = Some(SpellFile {
    source: Source::Release { tag: "spell-helper-1", file: "scanman-spell-1-macos-universal.tar.gz" },
    sha256: "b58351e0c00f272a65571b84a7223949dac067e18e90a366cbc10a49e4cf2de6",
    size: 1_042_138,
    name: "scanman-spell-1-macos-universal.tar.gz",
    unpack: true,
});
#[cfg(not(target_os = "macos"))]
pub const HELPER: Option<SpellFile> = None;

/// The spelling dictionary for language `tag`, if there's one.
pub fn dictionary(tag: &str) -> Option<&'static Dictionary> {
    DICTIONARIES.iter().find(|d| d.tag == tag)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::languages::LANGUAGES;

    #[test]
    fn every_dictionary_is_for_a_language_once_and_fully_pinned() {
        for d in DICTIONARIES {
            assert!(LANGUAGES.iter().any(|l| l.tag == d.tag), "{}", d.tag);
            assert_eq!(DICTIONARIES.iter().filter(|x| x.tag == d.tag).count(), 1, "{}", d.tag);
            assert!(!d.files.is_empty() && !d.present.is_empty() && !d.licence.is_empty());
            for f in d.files {
                assert_eq!(f.sha256.len(), 64, "{}", f.url());
                assert!(f.sha256.bytes().all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase()));
                assert!(f.size > 0 && f.url().starts_with("https://"));
            }
            if d.engine == Engine::Hunspell {
                assert!(d.present.iter().all(|p| d.files.iter().any(|f| f.name == *p)), "{}", d.tag);
            }
        }
        assert!(dictionary("da").is_none(), "spellbook can't read it");
        assert_eq!(
            dictionary("no").unwrap().files[1].url(),
            format!("{WOOORM_URL}/{WOOORM_COMMIT}/dictionaries/nb/index.dic")
        );
        assert_eq!(
            dictionary("fi").unwrap().files[0].url(),
            "https://github.com/hleinone/scanman/releases/download/spell-data-1/voikko-fi-2.5.tar.gz"
        );
    }
}
