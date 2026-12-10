// The selection operators: revisions mark the replaced unit, and pick chooses
// units by mode and limit.

use genius_locus_kit::composed_recall_operators::{self as ops, ComposedRevisionRow, ComposedUnit};

use super::fixture::state_raw;
use super::support::load;

#[test]
fn revisions_mark_the_replaced_unit() {
    let f = load();
    for c in &f.operators.revisions {
        let rows: Vec<ComposedRevisionRow> = c
            .drawers
            .iter()
            .map(|k| ComposedRevisionRow { id: f.id(k), lineage: f.lineage(k), state_raw: state_raw(&f.drawer(k).state) })
            .collect();
        let mut input: Vec<ComposedUnit> = c.units.iter().map(|u| f.unit(u)).collect();
        input[0].replaced_by = Some(7);
        let out = ops::apply_revisions(&input, &f.tunnels(&c.tunnels), &rows);
        let got: Vec<Option<usize>> = out.iter().map(|u| u.replaced_by).collect();
        assert_eq!(got, c.expected, "{}", c.name);
        assert_eq!(f.keys(&out), c.units, "{}: order unchanged", c.name);
    }
}

#[test]
fn pick_latest_trace_change() {
    let f = load();
    for c in &f.operators.pick {
        let units: Vec<ComposedUnit> = f
            .operators
            .pick_units
            .iter()
            .zip(&c.replaced_by)
            .map(|(keys, replaced_by)| {
                let mut u = f.unit(keys);
                u.replaced_by = *replaced_by;
                u
            })
            .collect();
        let out = ops::pick(&units, c.mode, c.limit);
        let expected: Vec<ComposedUnit> = c.expected.iter().map(|&i| units[i].clone()).collect();
        assert_eq!(out, expected, "{}", c.name);
    }
}
