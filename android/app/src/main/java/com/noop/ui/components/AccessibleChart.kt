package com.noop.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.noop.ui.Metrics
import com.noop.ui.NoopCard
import com.noop.ui.NoopType
import com.noop.ui.Palette

/** Compose twin of Swift AccessibleChart — visible summary + optional table disclosure. */
@Composable
fun AccessibleChart(
    summary: String,
    accessibilityChartDescriptor: String,
    table: List<Pair<String, String>> = emptyList(),
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val showTable = remember { mutableStateOf(false) }
    Column(
        modifier = modifier
            .fillMaxWidth()
            .semantics { contentDescription = accessibilityChartDescriptor },
        verticalArrangement = Arrangement.spacedBy(Metrics.gap),
    ) {
        Text(summary, style = NoopType.subhead, color = Palette.textSecondary)
        if (table.isNotEmpty()) {
            Text(
                if (showTable.value) "Hide data table" else "Show data table",
                style = NoopType.caption,
                color = Palette.accent,
                modifier = Modifier.clickable { showTable.value = !showTable.value },
            )
            if (showTable.value) {
                NoopCard {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        table.forEach { (day, value) ->
                            Text("$day  $value", style = NoopType.caption, color = Palette.textTertiary)
                        }
                    }
                }
            }
        }
        content()
    }
}
