// brain/duty_census/duty_census.rs — the census state of one open estate and
// its everything-dirty default.

use std::collections::{HashMap, HashSet};

use substrate_types::hlc::HLC;

use super::DutyCensusReading;
use crate::brain::duty_queue::DutyKind;

/// The census state of one open estate.
#[derive(Debug, Clone)]
pub struct DutyCensus {
    /// The last audit event folded; `None` until the first census of this open.
    pub cursor: Option<HLC>,
    /// Duties whose count may have changed since it was last taken.
    pub dirty: HashSet<DutyKind>,
    /// The last count taken per duty.
    pub counts: HashMap<DutyKind, usize>,
    /// The last answer `duty_debt_at` gave per duty and when, whether counted
    /// fresh, answered from `counts`, or zero for an absent prerequisite.
    pub readings: HashMap<DutyKind, DutyCensusReading>,
    /// The scopes behind the last fresh count of a scope-list duty (room
    /// ids for the room topics, wing ids for the wing lexicon), in the order
    /// the batch works them. Its length is the duty's count.
    pub owed_scopes: HashMap<DutyKind, Vec<String>>,
    /// Owed scopes whose build was refused since that count: still owed, not
    /// attempted again until the duty is counted fresh.
    pub refused_scopes: HashMap<DutyKind, HashSet<String>>,
}

impl Default for DutyCensus {
    fn default() -> Self {
        Self {
            cursor: None,
            dirty: DutyKind::ALL.iter().copied().collect(),
            counts: HashMap::new(),
            readings: HashMap::new(),
            owed_scopes: HashMap::new(),
            refused_scopes: HashMap::new(),
        }
    }
}
