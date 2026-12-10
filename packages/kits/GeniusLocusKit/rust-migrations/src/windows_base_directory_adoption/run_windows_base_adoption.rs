// The adoption run: moves every child of the legacy base into the configuration directory.

use std::fs;
use std::path::Path;

use super::children::children;
use super::WindowsBaseAdoptionOutcome;

/// Move every child of `legacy_base` into `configuration_directory`.
///
/// Idempotent: an adopted machine (or any non-Windows host, whose caller
/// passes a path that does not exist) returns `NothingToMove`; a run
/// interrupted between renames resumes on the next call.
///
/// Errors are the file-system error of the directory creation or the rename
/// that failed. Children renamed before the failure stay renamed; the rest
/// are still at the old base, so the next run resumes.
pub fn run_windows_base_adoption(
    legacy_base: &Path,
    configuration_directory: &Path,
) -> Result<WindowsBaseAdoptionOutcome, std::io::Error> {
    let entries = match children(legacy_base) {
        Some(entries) if !entries.is_empty() => entries,
        _ => return Ok(WindowsBaseAdoptionOutcome::NothingToMove),
    };

    // Collision check over the whole set before the first rename: a refusal
    // must leave the machine exactly as it found it, so a half-moved base is
    // never the price of discovering the conflict.
    for name in &entries {
        let destination = configuration_directory.join(name);
        if destination.exists() {
            return Ok(WindowsBaseAdoptionOutcome::Refused {
                legacy: legacy_base.join(name),
                current: destination,
            });
        }
    }

    fs::create_dir_all(configuration_directory)?;
    let mut moved = Vec::with_capacity(entries.len());
    for name in entries {
        fs::rename(legacy_base.join(&name), configuration_directory.join(&name))?;
        moved.push(name);
    }
    // Best effort: the old base is meaningless once empty. A base still
    // holding something (a file created between the listing and here) is left
    // alone, and the next run adopts it.
    let _ = fs::remove_dir(legacy_base);
    Ok(WindowsBaseAdoptionOutcome::Moved { entries: moved })
}
