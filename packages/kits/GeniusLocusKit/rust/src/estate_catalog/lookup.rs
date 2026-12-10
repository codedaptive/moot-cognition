// EstateCatalog record lookup by name, directory or `--db` value.

use std::path::Path;

use super::EstateCatalog;
use super::EstateCatalogError;
use super::EstateRecord;
use super::EstateRecordKind;
use super::EstateSelector;
use super::canonical_directory::canonical;
use super::canonical_directory::same_directory;

impl EstateCatalog {
    /// The record with this name, if registered.
    pub fn record_named(&self, name: &str) -> Option<&EstateRecord> {
        self.records.iter().find(|r| r.name == name)
    }

    /// The registered record whose directory is `directory`, compared by
    /// canonical path (`canonical`, `same_directory`): each path is normalised,
    /// its longest existing prefix canonicalised (symbolic links resolved, the
    /// on-disk case) and the absent rest compared as typed, or with ASCII case
    /// folded where that prefix's directory looks names up case-insensitively. So a
    /// registered estate reached through a linked volume or by another letter
    /// case resolves to its record even when its directory does not exist.
    /// Transient records are never matched. None when no registered record
    /// lives there.
    pub fn record_at_directory(&self, directory: &Path) -> Option<&EstateRecord> {
        let wanted = canonical(directory);
        self.records
            .iter()
            .find(|r| r.kind == EstateRecordKind::Registered && same_directory(&canonical(&r.directory), &wanted))
    }

    /// The registered record a `--db <value>` names, or None when the value
    /// names none: a bare name is looked up by name; a pathname by the
    /// canonical path of `path/name/`. Fails only for a value that is not a
    /// valid selector. Selects nothing and attaches nothing: this is the
    /// question "is that a registered estate?", which `open_selecting` asks
    /// before any transient attach and a guard may ask on its own.
    pub fn registered_record_selecting(&self, value: &str) -> Result<Option<&EstateRecord>, EstateCatalogError> {
        let selector = EstateSelector::parse(value)?;
        Ok(match selector.directory() {
            Some(directory) => self.record_at_directory(&directory),
            None => self.record_named(&selector.name),
        })
    }
}
