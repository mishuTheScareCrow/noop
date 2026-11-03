package com.noop.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Twin of Swift WhoopStore v25 `signalQualityWindow` migration. */
class SignalQualityMigrationTest {

    @Test
    fun migration_isAdditive_onlyCreateTable() {
        val sql = WhoopDatabase.SIGNAL_QUALITY_WINDOW_MIGRATION_SQL
        assertEquals(2, sql.size)
        for (s in sql) {
            val up = s.trimStart().uppercase()
            assertTrue("only CREATE allowed: $s", up.startsWith("CREATE"))
            for (banned in listOf("DROP ", "DELETE ", "UPDATE ", "INSERT ", "ALTER ")) {
                assertTrue("must not contain $banned: $s", !up.contains(banned))
            }
        }
    }

    @Test
    fun migration_versionPair_is16to17() {
        assertEquals(16, WhoopDatabase.MIGRATION_16_17.startVersion)
        assertEquals(17, WhoopDatabase.MIGRATION_16_17.endVersion)
    }
}
