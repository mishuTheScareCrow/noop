package com.noop.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Twin of Swift WhoopStore v26 `nightlyMetric` migration. */
class NightlyMetricMigrationTest {

    @Test
    fun migration_isAdditive_onlyCreateTable() {
        val sql = WhoopDatabase.NIGHTLY_METRIC_MIGRATION_SQL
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
    fun migration17to18CreatesNightlyMetricTable() {
        assertEquals(17, WhoopDatabase.MIGRATION_17_18.startVersion)
        assertEquals(18, WhoopDatabase.MIGRATION_17_18.endVersion)
        assertTrue(WhoopDatabase.NIGHTLY_METRIC_MIGRATION_SQL.isNotEmpty())
        assertTrue(
            WhoopDatabase.NIGHTLY_METRIC_MIGRATION_SQL[0].contains("CREATE TABLE IF NOT EXISTS `nightlyMetric`"),
        )
    }
}
