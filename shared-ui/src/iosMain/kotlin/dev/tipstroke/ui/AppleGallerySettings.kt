package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.ComposeUIViewController
import dev.tipstroke.core.model.FingerAction
import dev.tipstroke.core.model.GestureSettings
import platform.Foundation.NSUserDefaults
import platform.UIKit.UIPasteboard
import platform.UIKit.UIViewController
import kotlin.math.roundToLong

interface AppleSettingsActions {
    fun closeGallerySettings()
}

class AppleGallerySettings(private val actions: AppleSettingsActions) : GalleryPickerPreferences {
    private val defaults = NSUserDefaults.standardUserDefaults
    private fun bool(key: String, fallback: Boolean) =
        if (defaults.objectForKey(key) == null) fallback else defaults.boolForKey(key)
    override var holdToolPicker: Boolean
        get() = bool("holdDrawingTools", true)
        set(value) = defaults.setBool(value, forKey = "holdDrawingTools")
    override var useFilesForImages: Boolean
        get() = defaults.boolForKey("useFilesForImages")
        set(value) = defaults.setBool(value, forKey = "useFilesForImages")

    private fun finger(slot: String, fallback: FingerAction) =
        FingerAction.entries.firstOrNull { it.displayName == defaults.stringForKey("finger.$slot") } ?: fallback

    private fun load() = GestureSettings(
        oneFingerDrag = finger("One-finger drag", FingerAction.DRAW),
        oneFingerHold = finger("One-finger hold", FingerAction.PICK_COLOR),
        twoFingerTap = finger("Two-finger tap", FingerAction.UNDO),
        threeFingerTap = finger("Three-finger tap", FingerAction.REDO),
        holdDelayMillis = if (defaults.objectForKey("finger.holdDelay") == null) 420 else defaults.integerForKey("finger.holdDelay").coerceIn(150, 1000),
        smudgeStrength = if (defaults.objectForKey("finger.smudgeStrength") == null) .45f else defaults.floatForKey("finger.smudgeStrength").coerceIn(.05f, 1f),
        rotationLocked = bool("canvas.rotationLocked", false),
        hideNavigationBarWhileDrawing = bool("canvas.focused", false),
        showStylusHoverPreview = bool("canvas.hoverPreview", true),
        fillAnimationMillis = if (defaults.objectForKey("fillSeconds") == null) 500 else (defaults.doubleForKey("fillSeconds") * 1000).roundToLong().coerceIn(250, 5000),
    )

    private fun save(old: GestureSettings, next: GestureSettings) {
        if (old.oneFingerDrag != next.oneFingerDrag) {
            defaults.setObject(next.oneFingerDrag.displayName, forKey = "finger.One-finger drag")
            defaults.setBool(next.oneFingerDrag != FingerAction.NAVIGATE, forKey = "fingerDrawing")
        }
        if (old.oneFingerHold != next.oneFingerHold) defaults.setObject(next.oneFingerHold.displayName, forKey = "finger.One-finger hold")
        if (old.twoFingerTap != next.twoFingerTap) defaults.setObject(next.twoFingerTap.displayName, forKey = "finger.Two-finger tap")
        if (old.threeFingerTap != next.threeFingerTap) defaults.setObject(next.threeFingerTap.displayName, forKey = "finger.Three-finger tap")
        if (old.holdDelayMillis != next.holdDelayMillis) defaults.setInteger(next.holdDelayMillis, forKey = "finger.holdDelay")
        if (old.smudgeStrength != next.smudgeStrength) defaults.setFloat(next.smudgeStrength, forKey = "finger.smudgeStrength")
        if (old.rotationLocked != next.rotationLocked) defaults.setBool(next.rotationLocked, forKey = "canvas.rotationLocked")
        if (old.hideNavigationBarWhileDrawing != next.hideNavigationBarWhileDrawing) defaults.setBool(next.hideNavigationBarWhileDrawing, forKey = "canvas.focused")
        if (old.showStylusHoverPreview != next.showStylusHoverPreview) defaults.setBool(next.showStylusHoverPreview, forKey = "canvas.hoverPreview")
        if (old.fillAnimationMillis != next.fillAnimationMillis) defaults.setDouble(next.fillAnimationMillis / 1000.0, forKey = "fillSeconds")
    }

    fun controller(): UIViewController = ComposeUIViewController {
        TipStrokeTheme {
            var settings by remember { mutableStateOf(load()) }
            var diagnostics by remember { mutableStateOf(false) }
            GallerySettingsScreen(settings, { save(settings, it); settings = it }, actions::closeGallerySettings,
                this@AppleGallerySettings, androidPenButtons = false, diagnostics = {
                    Text("Troubleshooting", Modifier.padding(top = 22.dp), color = Color.White, style = MaterialTheme.typography.titleLarge)
                    Text("View recent drawing and file errors on this device.", color = Color.LightGray)
                    IconButton({ diagnostics = true }) { Icon(Icons.Outlined.BugReport, "Debug log", tint = Color.White) }
                }) { label, icon, click -> IconButton(click) { Icon(icon, label, tint = Color.White) } }
            if (diagnostics) {
                var report by remember { mutableStateOf(defaults.stringArrayForKey("drawing.errors").orEmpty().joinToString("\n")) }
                AlertDialog(onDismissRequest = { diagnostics = false }, title = { Text("Debug log") }, text = {
                    Column {
                        Row {
                            IconButton({ defaults.removeObjectForKey("drawing.errors"); report = "" }, enabled = report.isNotEmpty()) { Icon(Icons.Outlined.DeleteSweep, "Clear log") }
                            IconButton({ UIPasteboard.generalPasteboard.string = report }, enabled = report.isNotEmpty()) { Icon(Icons.Outlined.ContentCopy, "Copy log") }
                        }
                        SelectionContainer { Text(report.ifEmpty { "No errors recorded." }, Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) }
                    }
                }, confirmButton = { TextButton({ diagnostics = false }) { Text("Close") } })
            }
        }
    }
}
