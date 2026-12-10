// The sequencing operators: order rows, split rows into units, order units.

use genius_locus_kit::composed_recall_operators::{self as ops, ComposedUnit};

use super::support::load;

#[test]
fn order_event_time_and_chain_position() {
    let f = load();
    for c in &f.operators.order {
        let out = ops::order(&f.rows(&c.rows), c.key, &f.tunnels(&c.tunnels), c.newest_first);
        let keys: Vec<String> = out.iter().map(|r| f.key(&r.id)).collect();
        assert_eq!(keys, c.expected, "{}", c.name);
    }
}

#[test]
fn split_whole_time_gap_chain_break_room_change() {
    let f = load();
    for c in &f.operators.split {
        let units = ops::split(&f.rows(&c.rows), c.rule, &f.tunnels(&c.tunnels));
        assert_eq!(f.keys(&units), c.expected, "{}", c.name);
        for u in &units {
            assert_eq!(u.first_time, u.members.iter().map(|m| m.event_time).min().unwrap(), "{}: first_time", c.name);
            assert_eq!(u.last_time, u.members.iter().map(|m| m.event_time).max().unwrap(), "{}: last_time", c.name);
            assert!(u.scores.is_empty() && u.replaced_by.is_none(), "{}: a new unit is unscored", c.name);
        }
    }
}

#[test]
fn order_units_by_first_or_last_time() {
    let f = load();
    for c in &f.operators.order_units {
        let units: Vec<ComposedUnit> = c.units.iter().map(|u| f.unit(u)).collect();
        let out = ops::order_units(&units, c.by, c.newest_first);
        assert_eq!(f.keys(&out), c.expected, "{}", c.name);
    }
}
