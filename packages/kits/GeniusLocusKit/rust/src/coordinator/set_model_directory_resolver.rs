//! `EstateCoordinator::set_model_directory_resolver`: Install the model-directory resolver used by
//! every later activation.

use super::*;

impl EstateCoordinator {
    /// Install the model-directory resolver used by every later activation.
    /// The bundling unit calls this once at daemon start; tests inject a
    /// scratch-directory resolver.
    pub fn set_model_directory_resolver(&mut self, resolver: Box<dyn ModelDirectoryResolving>) {
        self.model_directory_resolver = resolver;
    }
}
