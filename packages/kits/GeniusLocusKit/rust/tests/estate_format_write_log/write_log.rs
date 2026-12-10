use std::sync::{Arc, Mutex};

/// The write attempts recorded by one `CountingStorage` tree, in call order.
/// Clones share one list, so the storage, its row stores and its transactions
/// all report into the same log.
#[derive(Clone, Default)]
pub struct WriteLog(Arc<Mutex<Vec<String>>>);

impl WriteLog {
    pub(super) fn record(&self, attempt: impl Into<String>) {
        self.0.lock().expect("write log lock").push(attempt.into());
    }

    /// Every write attempt recorded so far, in call order.
    pub fn attempts(&self) -> Vec<String> {
        self.0.lock().expect("write log lock").clone()
    }
}
