//! How `remap` turns a LocusKit error into a typed `VerbError`.

#[test]
fn remap_discipline_violation_yields_typed_case() {
    assert_eq!(
        super::remap("mutate", "", locus_kit::error::LocusKitError::DisciplineViolation {
            from: 1, to: 3, reason: "illegal belief transition".to_string(),
        }),
        super::VerbError::DisciplineViolation {
            verb: "mutate".to_string(), from: 1, to: 3,
            reason: "illegal belief transition".to_string(),
        }
    );
}

#[test]
fn remap_discipline_violation_keeps_raw_states() {
    assert_eq!(
        super::remap("supersede", "", locus_kit::error::LocusKitError::DisciplineViolation {
            from: 0, to: 7, reason: "x".to_string(),
        }),
        super::VerbError::DisciplineViolation {
            verb: "supersede".to_string(), from: 0, to: 7, reason: "x".to_string(),
        }
    );
}

#[test]
fn remap_s3_constant_still_yields_ever_accepted_refused() {
    assert_eq!(
        super::remap("expunge", "", locus_kit::error::LocusKitError::DisciplineViolation {
            from: 3, to: 33,
            reason: locus_kit::drawer_store::EVER_ACCEPTED_EXPUNGE_REFUSAL.to_string(),
        }),
        super::VerbError::EverAcceptedRefused { verb: "expunge".to_string() }
    );
}
