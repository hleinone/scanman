//! How long Scanman takes to start, written to `startup.log` in the application's log folder
//! (on Windows `%LOCALAPPDATA%\me.hleinone.Scanman\logs`): when Windows created the process,
//! then each step after it, so a slow first start shows whether the time went before Scanman
//! ran (the virus scanner going through the new program) or in its own start (WebView2 setting
//! up its profile, the library opening).

use std::fmt::Write as _;
use std::io::Write as _;
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// The steps so far, and where they go once the log folder is known.
pub struct Startup {
    began: Instant,
    /// How long the process had been running when `main` began.
    before_main: Option<Duration>,
    created: Option<SystemTime>,
    steps: Mutex<Vec<(&'static str, Duration)>>,
    log: Mutex<Option<std::path::PathBuf>>,
}

impl Startup {
    /// Call first thing in `main`.
    pub fn begin() -> Self {
        let created = process_created();
        let before_main = created.and_then(|c| SystemTime::now().duration_since(c).ok());
        Self { began: Instant::now(), before_main, created, steps: Mutex::default(), log: Mutex::default() }
    }

    /// The log's folder, once Tauri knows it.
    pub fn log_to(&self, folder: std::path::PathBuf) {
        *self.log.lock().unwrap_or_else(|e| e.into_inner()) = Some(folder);
    }

    /// A step reached: written down with the time since `main` began.
    pub fn mark(&self, step: &'static str) {
        let mut steps = self.steps.lock().unwrap_or_else(|e| e.into_inner());
        if steps.iter().any(|(s, _)| *s == step) {
            return;
        }
        steps.push((step, self.began.elapsed()));
    }

    /// The window's content is shown: the start is over, and its times are added to the log.
    pub fn finish(&self) {
        self.mark("content shown");
        let Some(folder) = self.log.lock().unwrap_or_else(|e| e.into_inner()).clone() else { return };
        let steps = self.steps.lock().unwrap_or_else(|e| e.into_inner()).clone();
        let mut text = String::new();
        let created = self.created.map_or_else(|| "unknown".to_owned(), clock);
        _ = writeln!(text, "Started {created} (UTC), Scanman {}", env!("CARGO_PKG_VERSION"));
        if let Some(d) = self.before_main {
            _ = writeln!(text, "  {:>7.2} s  process created to main", d.as_secs_f64());
        }
        let offset = self.before_main.unwrap_or_default();
        for (step, at) in steps {
            _ = writeln!(text, "  {:>7.2} s  {step}", (offset + at).as_secs_f64());
        }
        _ = std::fs::create_dir_all(&folder);
        if let Ok(mut file) = std::fs::OpenOptions::new().create(true).append(true).open(folder.join("startup.log")) {
            _ = writeln!(file, "{text}");
        }
    }
}

/// `2026-12-14 20:31:47.25`, in UTC.
fn clock(time: SystemTime) -> String {
    let since = time.duration_since(UNIX_EPOCH).unwrap_or_default();
    let (days, secs) = (since.as_secs() / 86_400, since.as_secs() % 86_400);
    // Days since 1970 to a date (Howard Hinnant's civil_from_days).
    let z = days as i64 + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year}-{month:02}-{day:02} {:02}:{:02}:{:02}.{:02}",
        secs / 3600,
        secs / 60 % 60,
        secs % 60,
        since.subsec_millis() / 10
    )
}

/// When the system created this process.
#[cfg(windows)]
#[allow(unsafe_code)]
fn process_created() -> Option<SystemTime> {
    use windows::Win32::Foundation::FILETIME;
    use windows::Win32::System::Threading::{GetCurrentProcess, GetProcessTimes};
    let (mut created, mut exited, mut kernel, mut user) =
        (FILETIME::default(), FILETIME::default(), FILETIME::default(), FILETIME::default());
    // SAFETY: the current process's pseudo-handle, and four FILETIMEs to fill.
    unsafe { GetProcessTimes(GetCurrentProcess(), &mut created, &mut exited, &mut kernel, &mut user) }.ok()?;
    // 100 ns ticks since 1601.
    let ticks = (u64::from(created.dwHighDateTime) << 32) | u64::from(created.dwLowDateTime);
    let since_1601 = Duration::from_nanos(ticks.checked_mul(100)?);
    UNIX_EPOCH.checked_add(since_1601.checked_sub(Duration::from_secs(11_644_473_600))?)
}

#[cfg(not(windows))]
fn process_created() -> Option<SystemTime> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_clock_reads_utc() {
        let t = UNIX_EPOCH + Duration::from_millis(1_797_280_307_250);
        assert_eq!(clock(t), "2026-12-14 20:31:47.25");
        assert_eq!(clock(UNIX_EPOCH), "1970-01-01 00:00:00.00");
    }
}
