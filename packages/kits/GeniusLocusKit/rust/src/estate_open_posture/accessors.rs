// EstateOpenPosture accessors: the pending notice, plaintext and manifest word.

use crate::estate_catalog::EstateManifestEncryption;
use super::ENCRYPTION_PENDING_NOTICE;
use super::EstateOpenPosture;
use super::EstateOpenPostureKind;

impl EstateOpenPosture {
    /// The encryption-pending notice when this open reports one, else `None`.
    pub fn encryption_pending_notice(&self) -> Option<&'static str> {
        if self.encryption_pending { Some(ENCRYPTION_PENDING_NOTICE) } else { None }
    }

    /// Whether the estate opens without a key (the manifest's `encryption`
    /// value the refresh records).
    pub fn is_plaintext(&self) -> bool {
        matches!(self.kind, EstateOpenPostureKind::NewPlaintextDeclared | EstateOpenPostureKind::ExistingPlaintext)
    }

    /// The manifest word for this posture.
    pub fn manifest_encryption(&self) -> EstateManifestEncryption {
        if self.is_plaintext() { EstateManifestEncryption::Plaintext } else { EstateManifestEncryption::Encrypted }
    }
}
