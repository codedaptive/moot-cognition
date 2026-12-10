@_exported import GeniusLocusKit
#if GLK_MIGRATION_V1_18_TO_V1_19
@_exported import GLKMigrationV1_18ToV1_19
#endif
#if GLK_MIGRATION_V1_17_TO_V1_18
@_exported import GLKMigrationV1_17ToV1_18
#endif
#if GLK_MIGRATION_V1_16_TO_V1_17
@_exported import GLKMigrationV1_16ToV1_17
#endif
#if GLK_MIGRATION_V1_15_TO_V1_16
@_exported import GLKMigrationV1_15ToV1_16
#endif
#if GLK_MIGRATION_V1_14_TO_V1_15
@_exported import GLKMigrationV1_14ToV1_15
#endif
#if GLK_MIGRATION_V1_13_TO_V1_14
@_exported import GLKMigrationV1_13ToV1_14
#endif
#if GLK_MIGRATION_V1_12_TO_V1_13
@_exported import GLKMigrationV1_12ToV1_13
#endif
#if GLK_MIGRATION_V1_11_TO_V1_12
@_exported import GLKMigrationV1_11ToV1_12
#endif

#if GLK_MIGRATION_V1_10_TO_V1_11
@_exported import GLKMigrationV1_10ToV1_11
#endif
#if GLK_MIGRATION_V1_9_TO_V1_10
@_exported import GLKMigrationV1_9ToV1_10
#endif

#if GLK_MIGRATION_V1_0_TO_V1_1
@_exported import GLKMigrationV1_0ToV1_1
#endif

#if GLK_MIGRATION_V1_4_TO_V1_5
@_exported import GLKMigrationV1_4ToV1_5
#endif

#if GLK_MIGRATION_V1_5_TO_V1_6
@_exported import GLKMigrationV1_5ToV1_6
#endif

#if GLK_MIGRATION_V1_6_TO_V1_7
@_exported import GLKMigrationV1_6ToV1_7
#endif

#if GLK_MIGRATION_V1_7_TO_V1_8
@_exported import GLKMigrationV1_7ToV1_8
#endif

#if GLK_MIGRATION_V1_8_TO_V1_9
@_exported import GLKMigrationV1_8ToV1_9
#endif

#if GLK_MIGRATION_APP_CONTAINER_TO_CATALOG
@_exported import GLKMigrationAppContainerToCatalog
#endif

import Foundation
import LocusKit
import CorpusKitProviders

/// Build-time migration catalog. Traits select concrete capsule targets; an
/// ordinary `GeniusLocusKit` consumer never builds this module or its history.
public enum GLKMigrationCatalog {
    public static var compiledFloor: EstateFormatVersion? {
        #if GLK_MIGRATION_V1_0_TO_V1_1
        // Floor covers the 1.0→1.1, 1.4→1.5, 1.5→1.6, 1.6→1.7, 1.7→1.8 and 1.8→1.9 capsules.
        .v1_0
        #elseif GLK_MIGRATION_V1_4_TO_V1_5
        // The 1.4→1.5, 1.5→1.6, 1.6→1.7, 1.7→1.8 and 1.8→1.9 capsules are compiled. They
        // serve every stamp from 1.1 up. No capsule separates stamps 1.1 through 1.4:
        // the 1.1→1.2 column is added by CorpusKit's own ladder at open, schema v19
        // has no 1.2→1.3 column, and the 1.3→1.4 setting belongs to the retired index
        // composition policy.
        .v1_1
        #elseif GLK_MIGRATION_V1_5_TO_V1_6
        // The 1.5→1.6 column-drop, 1.6→1.7 vacuum, 1.7→1.8 seed and 1.8→1.9 seed capsules are compiled.
        .v1_5
        #elseif GLK_MIGRATION_V1_6_TO_V1_7
        // The 1.6→1.7 vacuum, 1.7→1.8 seed and 1.8→1.9 seed capsules are compiled.
        .v1_6
        #elseif GLK_MIGRATION_V1_7_TO_V1_8
        // The 1.7→1.8 fact-extraction-setting seed and 1.8→1.9 preference-seed capsules are compiled.
        .v1_7
        #elseif GLK_MIGRATION_V1_8_TO_V1_9
        // Only the 1.8→1.9 preference-seed capsule is compiled.
        .v1_8
        #elseif GLK_MIGRATION_V1_9_TO_V1_10
        .v1_9
        #elseif GLK_MIGRATION_V1_10_TO_V1_11
        .v1_10
        #elseif GLK_MIGRATION_V1_11_TO_V1_12
        .v1_11
        #elseif GLK_MIGRATION_V1_12_TO_V1_13
        .v1_12
        #elseif GLK_MIGRATION_V1_13_TO_V1_14
        .v1_13
        #elseif GLK_MIGRATION_V1_14_TO_V1_15
        .v1_14
        #elseif GLK_MIGRATION_V1_15_TO_V1_16
        .v1_15
        #elseif GLK_MIGRATION_V1_16_TO_V1_17
        .v1_16
        #elseif GLK_MIGRATION_V1_17_TO_V1_18
        .v1_17
        #elseif GLK_MIGRATION_V1_18_TO_V1_19
        // Only the 1.18→1.19 posture-declaration stamp capsule is compiled.
        .v1_18
        #else
        nil
        #endif
    }
}
