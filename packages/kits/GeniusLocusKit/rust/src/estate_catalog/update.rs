// EstateCatalog registry updates: register, relocate, rename, activate, remove.

use std::path::Path;

use super::EstateBackend;
use super::EstateCatalog;
use super::EstateCatalogError;
use super::EstateRecord;
use super::EstateRecordKind;
use super::EstateSelector;

impl EstateCatalog {
    // MARK: Update and delete

    /// Register a new estate at a directory of the caller's choosing and save.
    /// The new record is appended; the active estate is unchanged. A
    /// PostgreSQL estate names its connection string here; its directory
    /// still holds the manifest and the process marker.
    pub fn register(&mut self, name: &str, directory: &Path, backend: EstateBackend) -> Result<(), EstateCatalogError> {
        if !Self::is_valid_name(name) {
            return Err(EstateCatalogError::InvalidName(name.to_string()));
        }
        if self.record_named(name).is_some() {
            return Err(EstateCatalogError::DuplicateName(name.to_string()));
        }
        self.records.push(EstateRecord::with(name, directory, EstateRecordKind::Registered, backend));
        self.save()
    }

    /// Register from the same `<value>` shape `--db` takes: a bare name lands
    /// at `<default location>/<name>/`, a pathname at `path/name/`.
    pub fn register_value(&mut self, value: &str) -> Result<(), EstateCatalogError> {
        let selector = EstateSelector::parse(value)?;
        let directory = selector.directory().unwrap_or_else(|| self.directory_for_bare_name(&selector.name));
        self.register(&selector.name, &directory, EstateBackend::Sqlite)
    }

    /// Change the default database location. When implemented it moves each
    /// `<estatename>/[estate files]` under the old location to
    /// `<new_location>/<estatename>/`, rewrites the affected records and the
    /// recorded default location, and removes the old `databases` directory.
    ///
    /// Not available in this version: refuses without touching anything. The
    /// command that exposes it must run over stdio only and must refuse when
    /// any mootx01 server is running; those gates are the command's.
    pub fn move_default(&mut self, _new_location: &Path) -> Result<(), EstateCatalogError> {
        Err(EstateCatalogError::NotAvailableInThisVersion { operation: "moveDefault".to_string() })
    }

    /// Change where a registered estate's directory is and save. Records
    /// only; the caller is responsible for the estate's files having moved.
    /// The backend is unchanged.
    pub fn relocate(&mut self, name: &str, directory: &Path) -> Result<(), EstateCatalogError> {
        let index = self.index_of(name)?;
        let backend = self.records[index].backend.clone();
        self.records[index] = EstateRecord::with(name, directory, EstateRecordKind::Registered, backend);
        self.save()
    }

    /// Rename a registered estate and save. Its directory does not change. A
    /// mounted estate stays mounted under its new name, in the same place in
    /// the mounted list.
    pub fn rename(&mut self, name: &str, new_name: &str) -> Result<(), EstateCatalogError> {
        if !Self::is_valid_name(new_name) {
            return Err(EstateCatalogError::InvalidName(new_name.to_string()));
        }
        let index = self.index_of(name)?;
        if new_name != name && self.record_named(new_name).is_some() {
            return Err(EstateCatalogError::DuplicateName(new_name.to_string()));
        }
        let old = &self.records[index];
        self.records[index] = EstateRecord::with(new_name, old.directory.clone(), EstateRecordKind::Registered, old.backend.clone());
        for mounted in self.mounted_names.iter_mut().filter(|m| m.as_str() == name) {
            *mounted = new_name.to_string();
        }
        self.save()
    }

    /// Make a registered estate the active one, moving it to index zero, and
    /// save. The stored mounted list is unchanged: the new default is mounted
    /// because it is first, and the old default stays mounted only if the
    /// list names it.
    pub fn activate(&mut self, name: &str) -> Result<(), EstateCatalogError> {
        let index = self.index_of(name)?;
        let record = self.records.remove(index);
        self.records.insert(0, record);
        self.save()
    }

    /// Remove a registered estate from the catalog and save. Never touches the
    /// estate's files. The active estate cannot be removed. A removed estate
    /// leaves the mounted list too.
    pub fn remove(&mut self, name: &str) -> Result<(), EstateCatalogError> {
        let index = self.index_of(name)?;
        if index == 0 {
            return Err(EstateCatalogError::CannotRemoveActive(name.to_string()));
        }
        self.records.remove(index);
        self.mounted_names.retain(|m| m != name);
        self.save()
    }

    fn index_of(&self, name: &str) -> Result<usize, EstateCatalogError> {
        self.records
            .iter()
            .position(|r| r.name == name)
            .ok_or_else(|| EstateCatalogError::UnknownName(name.to_string()))
    }
}
