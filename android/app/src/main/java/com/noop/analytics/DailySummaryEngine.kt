package com.noop.analytics

/** Cautious daily paragraph for TTS — mirror of Swift [DailySummaryEngine]. */
object DailySummaryEngine {
    const val ALGO_VERSION = "daily-summary-v1"

    data class Input(
        val charge: Double? = null,
        val effort: Double? = null,
        val restScore: Double? = null,
        val sleepHours: Double? = null,
        val topJournalFlag: String? = null,
        val healthFlagLabel: String? = null,
    )

    data class Output(val paragraph: String, val quality: Double, val algoVersion: String)

    fun summarize(input: Input): Output {
        val parts = mutableListOf<String>()
        var signals = 0
        input.charge?.let { parts.add("Charge is about ${it.roundToInt()} percent."); signals++ }
        input.effort?.let { parts.add("Effort is around ${it.roundToInt()}."); signals++ }
        input.restScore?.let { parts.add("Rest scored ${it.roundToInt()} percent."); signals++ }
        input.sleepHours?.let { parts.add(String.format("You logged about %.1f hours of sleep.", it)); signals++ }
        input.topJournalFlag?.takeIf { it.isNotEmpty() }?.let { parts.add("Journal note: $it."); signals++ }
        input.healthFlagLabel?.takeIf { it.isNotEmpty() }?.let {
            parts.add("Health pattern flag for awareness: $it. This is informational, not a diagnosis.")
            signals++
        }
        val q = minOf(1.0, signals / 3.0)
        if (parts.isEmpty()) {
            return Output(
                "Not enough data logged yet for a daily summary. Sync or log sleep to hear more.",
                0.0,
                ALGO_VERSION,
            )
        }
        return Output(parts.joinToString(" "), q, ALGO_VERSION)
    }
}
