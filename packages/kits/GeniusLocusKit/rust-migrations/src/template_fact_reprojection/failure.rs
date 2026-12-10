// The storage-error mapping the re-projection pass and its per-row rewrite share.

use super::TemplateFactReprojectionError;

pub(super) fn failure(e: impl std::fmt::Debug) -> TemplateFactReprojectionError {
    TemplateFactReprojectionError::Storage(format!("{e:?}"))
}
