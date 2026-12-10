// centroid_arctic/centroid_error.rs — wraps any error as `SignalReadError::Underlying`.

use crate::signal_read::SignalReadError;
pub(super) fn centroid_error(e: impl std::fmt::Debug) -> SignalReadError { SignalReadError::Underlying(format!("{e:?}")) }
