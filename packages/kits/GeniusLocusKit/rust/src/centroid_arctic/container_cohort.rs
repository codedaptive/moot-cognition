// centroid_arctic/container_cohort.rs — one container's live Arctic cohort, built at query time.
pub(super) struct ContainerCohort {
    pub(super) sum: Vec<f32>,
    pub(super) span_count: usize,
    pub(super) source_ids: Vec<String>,
    pub(super) revision: String,
}
