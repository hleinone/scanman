//! The spelling part of a language pack: the language's dictionary, and the spelling helper
//! (`scanman-spell`, GPL-2.0-or-later, a separate program) the first time one is needed. Both
//! are pinned and checked like the pack's other parts.
//!
//! - Finnish is Voikko's dictionary (voikko-fi 2.5), from Scanman's own release
//!   `spell-data-1`.
//! - The other languages are Hunspell dictionaries from wooorm/dictionaries at one commit.
//!   Each comes with its licence file (Estonian's and Basque's have none there; their
//!   licences are named). Not offered because spellbook can't read them: Danish (a word with
//!   a `/` in its `.dic`), Latin (an `.aff` rule with fewer rows than it says) and Turkish (a
//!   flag `0` in its `.aff`).
//! - The helper comes from Scanman's release `spell-helper-1`: for macOS (arm64 and x86_64 in
//!   one) built by `app/scripts/spelling-release.sh`, for Windows (x86-64) by
//!   `app/scripts/spelling-release-windows.sh`. There's no helper for other systems yet:
//!   there, packs have no spelling part.

/// The wooorm/dictionaries commit the Hunspell dictionaries come from (2024-09-09).
pub const WOOORM_COMMIT: &str = "8cfea406b505e4d7df52d5a19bce525df98c54ab";
const WOOORM_URL: &str = "https://raw.githubusercontent.com/wooorm/dictionaries";
/// Scanman's own releases.
const RELEASES_URL: &str = "https://github.com/hleinone/scanman/releases/download";

/// The helper's file name in the spelling folder (as `scanman_text::SPELL_PROGRAM`).
#[cfg(not(windows))]
pub const HELPER_PROGRAM: &str = "scanman-spell";
#[cfg(windows)]
pub const HELPER_PROGRAM: &str = "scanman-spell.exe";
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
    hunspell(
        "eu",
        "GPL-2.0",
        &[
            wooorm("eu", "index.aff", "ba68948c642828c80e5b5fc7ea19876bd38ce6f874f4453c662395adca8fef2a", 2729393),
            wooorm("eu", "index.dic", "2f046ed070c11f9dc6f502577462bdc11a0966be50e0d9750823922a22d9e948", 2303418),
        ],
    ),
    hunspell(
        "ca",
        "(GPL-2.0 OR LGPL-2.1)",
        &[
            wooorm("ca", "index.aff", "bfc7d8412c9450ec63e00d13f2153191a11d04868b14d51cf6c50eace71efdb2", 49922),
            wooorm("ca", "index.dic", "e272aeff4b2d1a92b428a22b52c685292d04936e34dfe7786e27539175cbef2e", 2876608),
            wooorm("ca", "license", "0287b97b6dc8932f58d8d91dc8364aa0be78d6800517875a76624af7cc92782b", 219),
        ],
    ),
    hunspell(
        "hr",
        "(LGPL-2.1 OR SISSL)",
        &[
            wooorm("hr", "index.aff", "230a7f0ca65159ecf8f3eea4afd79f7436415e83129b1d6b2424892074d8194d", 96099),
            wooorm("hr", "index.dic", "fb436f3a758cd4faf9ef4cd5c2e6e2a1e3abe535ee183095a2f59fd18dad0731", 732589),
            wooorm("hr", "license", "4edabc6989973eea67423ff9dedd133b33d032a09d821c70acaa43f49184e96c", 153),
        ],
    ),
    hunspell(
        "cs",
        "GPL-2.0",
        &[
            wooorm("cs", "index.aff", "175e02acb4786042a9c87e3cb6d3746e3a5b3079752118c2d4f0bb2c756ce72b", 112714),
            wooorm("cs", "index.dic", "bbc0a495671c29337279182799e171c173a21ae8968c89dd0fb7c713b40c7832", 3648134),
            wooorm("cs", "license", "1bd9054040365c2c749565d791dc8fb1659a2566996c57b1f85031f6489c4b84", 48038),
        ],
    ),
    hunspell(
        "eo",
        "GPL-2.0",
        &[
            wooorm("eo", "index.aff", "a668bb25baccb39a758692a94325c47195a70fe723fe9875d1b3a3b4545412a5", 16322),
            wooorm("eo", "index.dic", "75b09812254cd6b49c2849ed3b92f1c252117906f5a2ce281d25e1798c437ac1", 382137),
            wooorm("eo", "license", "e6d6a009505e345fe949e1310334fcb0747f28dae2856759de102ab66b722cb4", 18011),
        ],
    ),
    hunspell(
        "hu",
        "(GPL-2.0 OR LGPL-2.1 OR MPL-1.1)",
        &[
            wooorm("hu", "index.aff", "da5cecde3c1afb67990030f1ffe8fb9859983c9305fc207abeb5475f8f002237", 807888),
            wooorm("hu", "index.dic", "3ac7aa0a100cabadddb4ace6c72ea3dcd6a5535aef63c8bf94f14073a71decd5", 3153800),
            wooorm("hu", "license", "28df62764d790d0b4dd322a517f5a468f952ba03b9ea6ff5c18a45d0f2faf2d9", 6919),
        ],
    ),
    hunspell(
        "is",
        "CC-BY-SA-3.0",
        &[
            wooorm("is", "index.aff", "0168050c64a369c55b5aeb61f9dfe484d2aa7512d78bb3fa36779ea24b467c50", 309734),
            wooorm("is", "index.dic", "8447594fd7eb1d6d43725c4ca49b00d3f00c4c4f3ac2f2b6dfe3f56eb211d280", 2454138),
            wooorm("is", "license", "a953a7bd6a7e45caf78dfff9ccce6a9f1e3ea2c2808ad88af28cce3890fad875", 34801),
        ],
    ),
    hunspell(
        "ga",
        "GPL-2.0",
        &[
            wooorm("ga", "index.aff", "1c48edbeb0e4225e612bb92d21f819fec58c9121b236db5ac0bba458982623b7", 20537),
            wooorm("ga", "index.dic", "3ca59ca30da8875020f83697d9f817d44b4efa02d78fe9fb52a2c5a86527349d", 1582329),
            wooorm("ga", "license", "37b50f1f97cae81339300b3d69f412f4ebb952b9f5ff09c66a3bccbd0ad57e36", 19096),
        ],
    ),
    hunspell(
        "lv",
        "LGPL-2.1",
        &[
            wooorm("lv", "index.aff", "a11f646c6905d6c96f3218ada4a6cf84129c9e6169720ac1a17f1707940a2890", 130475),
            wooorm("lv", "index.dic", "bf7d054e28bc5e44df19410f3ed9d5fd8d6a4d8c051676650388c4e8d65c3148", 1844831),
            wooorm("lv", "license", "9bfd51d5240995d95fe159be73bd34369dd9b97efc501118fd675e46c6089bdb", 4887),
        ],
    ),
    hunspell(
        "lt",
        "BSD-3-Clause",
        &[
            wooorm("lt", "index.aff", "79c6f8304490d1c8b27ec93e509b2f635d9bb21d45a2d41c15162b18c8ff897c", 99714),
            wooorm("lt", "index.dic", "a751750b040623cf408cf1a3b6f6336141b55ac9519e54068dbeaa52eb395ccd", 1181184),
            wooorm("lt", "license", "c5c73b4e3743ed2b959c70e886c4acee20d8654002ccdabac0a51af977ee2a17", 1520),
        ],
    ),
    hunspell(
        "ro",
        "(GPL-2.0 OR LGPL-2.1 OR MPL-1.1)",
        &[
            wooorm("ro", "index.aff", "3ee127a667bdec829faee546ae32033e8f10f7c63117f9b572ef03ad9df2b76b", 55040),
            wooorm("ro", "index.dic", "c26a9356f598a0ae89e7be650f6bdd9ba70acce66b41d7ab14c0c68639b6ed33", 2202394),
            wooorm("ro", "license", "854c3b7e6575da37d066d5a09945af336a8ecc62c5e3c1049e97504dc67cbd81", 1633),
        ],
    ),
    hunspell(
        "sk",
        "(GPL-2.0 OR LGPL-2.1 OR MPL-1.1)",
        &[
            wooorm("sk", "index.aff", "a79dc992b849aa2355db38eea9c4722239993639d77bc81c9c1aa79f213e723c", 99298),
            wooorm("sk", "index.dic", "b6cdb6fb512c44881cc91329aea0b179840f5f9a3e6cb024c2ab8547f96f5d94", 3502147),
            wooorm("sk", "license", "04903300e57a64a9967f85cdc65038470165b56bd34843e161f89d1fb9bcc0cd", 822),
        ],
    ),
    hunspell(
        "sl",
        "(GPL-3.0 OR LGPL-2.1)",
        &[
            wooorm("sl", "index.aff", "511043a4f9c64a966599e3d53fa1f4e9a172a87de4a7a0c2cf327098a3a605d1", 15054),
            wooorm("sl", "index.dic", "5bac615dbd301ddbefbdaafdae242a89e46605916d77958df22778e770a95b9e", 3084448),
            wooorm("sl", "license", "80e3fb8a78bf7c3cf1c76679ff1f11d4cb100440c9362553636b02edca005eb8", 2076),
        ],
    ),
    hunspell(
        "vi",
        "GPL-2.0",
        &[
            wooorm("vi", "index.aff", "0d836ebf1d4f1e9964d931fbb76464b24037b71995c73784166a07c43e2a7ae5", 1081),
            wooorm("vi", "index.dic", "9c56725b43e66de33d28aac8e58124e38247c8b2be34a8469b3113169110256c", 39858),
            wooorm("vi", "license", "4765f3b113b57fec3fff1d790128b4dca78069bebb156bf0e241a29cf4fe3984", 456),
        ],
    ),
    hunspell(
        "cy",
        "LGPL-3.0",
        &[
            wooorm("cy", "index.aff", "757c350b84889c4d0711c93760509fe532863079262695c069550f9a9c1c5222", 7489),
            wooorm("cy", "index.dic", "ef8f01db311cf17c617377d22b11f6752b01c65f5457820cc04d877bba6b92ff", 888651),
            wooorm("cy", "license", "a36169950f39f4286fc7f941f48518ffba734b3e95de78356833c7ccd58ea2b2", 1439),
        ],
    ),
];

/// The helper for this system, if there's one: a `.tar.gz` holding `scanman-spell`, its
/// licence and its source notice, unpacked into the spelling folder.
#[cfg(target_os = "macos")]
pub const HELPER: Option<SpellFile> = Some(SpellFile {
    source: Source::Release { tag: "spell-helper-1", file: "scanman-spell-1-macos-universal.tar.gz" },
    sha256: "79818ae8d1eb2e8831cd9c46e494970c05f1da12a85e1b01a1a862ffc2c6d3ba",
    size: 900_615,
    name: "scanman-spell-1-macos-universal.tar.gz",
    unpack: true,
});
#[cfg(all(windows, target_arch = "x86_64"))]
pub const HELPER: Option<SpellFile> = Some(SpellFile {
    source: Source::Release { tag: "spell-helper-1", file: "scanman-spell-1-windows-x64.tar.gz" },
    sha256: "e76191c930488f55d24d36f985d7551e56715439649eb459c69b89d3a6547d03",
    size: 785_470,
    name: "scanman-spell-1-windows-x64.tar.gz",
    unpack: true,
});
#[cfg(not(any(target_os = "macos", all(windows, target_arch = "x86_64"))))]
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
        for tag in ["da", "la", "tr"] {
            assert!(dictionary(tag).is_none(), "spellbook can't read {tag}'s");
        }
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
