package dev.tipstroke.app

import androidx.compose.runtime.Composable
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

typealias ExportRequest = dev.tipstroke.core.model.ExportRequest

typealias AnimationExportRequest = dev.tipstroke.core.model.AnimationExportRequest

@Composable
fun AnimationExportDialog(
    drawingName: String,
    canvasWidth: Int,
    canvasHeight: Int,
    onDismiss: () -> Unit,
    onStillImage: () -> Unit,
    hasMedia: Boolean = false,
    onExport: (AnimationExportRequest) -> Unit,
) {
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        dev.tipstroke.ui.AnimationExportSheet(drawingName, canvasWidth, canvasHeight, onDismiss, onStillImage, hasMedia, onExport)
    }
}

@Composable
fun ExportDrawingDialog(drawingName: String, canvasWidth: Int, canvasHeight: Int, onDismiss: () -> Unit, onExport: (ExportRequest) -> Unit) {
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        ExportDrawingSheet(drawingName, canvasWidth, canvasHeight, onDismiss, onExport)
    }
}

@Composable
internal fun ExportDrawingSheet(drawingName: String, canvasWidth: Int, canvasHeight: Int, onDismiss: () -> Unit, onExport: (ExportRequest) -> Unit) =
    dev.tipstroke.ui.ExportDrawingSheet(drawingName, canvasWidth, canvasHeight, onDismiss, onExport)
