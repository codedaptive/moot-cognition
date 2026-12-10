// hydration/historical_migration_schema.rs — a frozen composite reduced to the tables an old
// capsule may still declare.

use persistence_kit::schema::SchemaDeclaration;
/// Apply an old GLK capsule without redeclaring tables owned by the Locus
/// opener. Frozen historical composites remain exact fixture/read contracts;
/// runtime capsule work retains its GLK version and other component tables.
/// The derivation tables take their owner's current layout
/// (`DerivationStore::schema_declaration`): the capsule installs them at the
/// current derivation version before the composite, so a frozen v1
/// `derivation_results` would conflict with that install.
pub fn historical_migration_schema(mut historical: SchemaDeclaration) -> SchemaDeclaration {
    let locus = locus_kit::schema::schema();
    historical.tables.retain(|table| !locus.tables.iter().any(|owned| owned.name == table.name));
    let derivations = crate::derivations::DerivationStore::schema_declaration();
    for table in &mut historical.tables {
        if let Some(owned) = derivations.tables.iter().find(|owned| owned.name == table.name) { *table = owned.clone(); }
    }
    historical.indices.retain(|index| !locus.tables.iter().any(|owned| owned.name == index.table));
    historical
}
