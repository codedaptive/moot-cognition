// RecallLane: the internal lane discriminant for multi-lane merging.

/// Internal lane discriminant used during multi-lane candidate merging.
///
/// Provides a named vocabulary for the coordinator's source-mask book-keeping.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum RecallLane {
    Locus,
    Corpus,
    Vector,
}
