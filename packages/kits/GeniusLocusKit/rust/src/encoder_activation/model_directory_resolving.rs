//! The model-directory resolver seam: where a model's files are on this
//! device.

use std::path::PathBuf;

/// Resolves the on-disk directory holding a model's assets (`vocab.txt`,
/// `config.json`, `tokenizer.json`, `model.safetensors`).
pub trait ModelDirectoryResolving: Send + Sync {
    /// Directory for `model_id`, or `None` when this device has no copy.
    fn model_dir_for(&self, model_id: &str) -> Option<PathBuf>;
}
