//! One encoder placement report and its serve-start stderr line.

use corpus_kit::encoder::{ComputePlacement, PlacementUnit};

use super::encoder_placement_kind::EncoderPlacementKind;
use super::encoder_placement_unit::EncoderPlacementUnit;
use crate::encoder_compute_units::EncoderLane;

/// One encoder of an estate for one lane, the unit the lane requested, and
/// the compute unit it runs on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EncoderPlacementReport {
    /// The encoder seam.
    pub kind: EncoderPlacementKind,
    /// The lane the report is for.
    pub lane: EncoderLane,
    /// The model the seam runs (or would load).
    pub model_id: String,
    /// The unit the lane's setting requested.
    pub requested_unit: PlacementUnit,
    /// Where it runs.
    pub unit: EncoderPlacementUnit,
    /// Why it is off its requested unit, or why the cross encoder's lane is
    /// off or temporarily unavailable; `None` otherwise.
    pub fallback_reason: Option<String>,
}

impl EncoderPlacementReport {
    /// The report for a loaded seam's `compute_placement()`: its unit and
    /// fallback reason, or `cpu` for a seam with no report.
    pub fn from_placement(
        kind: EncoderPlacementKind,
        lane: EncoderLane,
        model_id: String,
        requested_unit: PlacementUnit,
        placement: Option<ComputePlacement>,
    ) -> Self {
        let (unit, fallback_reason) = match placement {
            Some(placement) => (placement.unit.into(), placement.fallback_reason),
            None => (EncoderPlacementUnit::Cpu, None),
        };
        Self { kind, lane, model_id, requested_unit, unit, fallback_reason }
    }

    /// The report of a lane whose encoder is not loaded (`reason` when its
    /// load failed).
    pub fn not_loaded(
        kind: EncoderPlacementKind,
        lane: EncoderLane,
        model_id: String,
        requested_unit: PlacementUnit,
        reason: Option<String>,
    ) -> Self {
        Self { kind, lane, model_id, requested_unit, unit: EncoderPlacementUnit::NotLoaded, fallback_reason: reason }
    }

    /// The serve-start stderr line for this report on the estate whose UUID
    /// is `estate_uuid` (lower-case hyphenated):
    /// `mootx01 encoder: estate <uuid> <model-id> <kind> <lane> on <unit>`,
    /// followed by ` (requested <unit>)` when the lane runs on another unit
    /// than it requested, and ` (fallback: <reason>)` when a reason is
    /// recorded. No newline.
    pub fn serve_line(&self, estate_uuid: &[u8; 16]) -> String {
        let mut line = format!(
            "mootx01 encoder: estate {} {} {} {} on {}",
            uuid::Uuid::from_bytes(*estate_uuid),
            self.model_id,
            self.kind.as_str(),
            self.lane.as_str(),
            self.unit.as_str()
        );
        if self.unit.as_str() != self.requested_unit.as_str() {
            line.push_str(&format!(" (requested {})", self.requested_unit.as_str()));
        }
        if let Some(reason) = &self.fallback_reason {
            line.push_str(&format!(" (fallback: {reason})"));
        }
        line
    }
}
