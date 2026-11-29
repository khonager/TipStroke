package dev.tipstroke.app

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.BugReport
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import dev.tipstroke.core.model.GestureSettings
import dev.tipstroke.ui.GallerySettingsScreen

@Composable
fun SettingsScreen(settings: GestureSettings, onChange: (GestureSettings) -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    val ui = remember(context) { DrawingUiPreferences(context) }
    var diagnosticsOpen by remember { mutableStateOf(false) }
    if (diagnosticsOpen) DiagnosticsDialog { diagnosticsOpen = false }
    GallerySettingsScreen(settings, onChange, onBack, ui, androidPenButtons = true, diagnostics = {
        Text("Troubleshooting", color = Color.White, fontSize = 22.sp,
            fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 22.dp))
        Text("View crashes, Android process exits, and drawing save/load events. Logs stay on this device.",
            color = Color(0xFFA9ABB1), fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))
        ActionIconButton(onClick = { diagnosticsOpen = true }, modifier = Modifier.padding(top = 10.dp).navigationBarsPadding(), label = "Crash and debug log", icon = Icons.Outlined.BugReport)
    }) { label, icon, click -> TipAction(label, icon, onClick = click) }
}
