package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.IntOffset
import kotlinx.coroutines.delay
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.ui.Alignment
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.tipstroke.core.model.*
import dev.tipstroke.core.drawing.PixelTool
import kotlinx.coroutines.launch
import kotlin.math.roundToInt
import dev.tipstroke.core.brush.BrushCategory
import dev.tipstroke.core.brush.LibraryBrush
import androidx.compose.ui.graphics.vector.ImageVector

@Composable
fun LibraryGallery(
    brushes: List<LibraryBrush>, current: BrushPreset, categories: List<BrushCategory>,
    favoriteIds: List<String>, libraryOrder: List<String>, section: String, onSection: (String) -> Unit,
    ready: Boolean, busy: Boolean, message: String?, inkAvailable: Boolean, androidInkInfo: Boolean,
    onOrder: (List<String>) -> Unit, onFavorites: (List<String>) -> Unit, updateCategories: (List<BrushCategory>) -> Unit,
    onUse: (BrushPreset) -> Unit, onDismiss: () -> Unit, onImport: () -> Unit, onCreate: () -> Unit, onManage: () -> Unit,
    onExportGroup: (String, List<LibraryBrush>) -> Unit, onEdit: (LibraryBrush, Boolean) -> Unit,
    onCategorize: (LibraryBrush) -> Unit, onExport: (LibraryBrush) -> Unit, onShare: (LibraryBrush) -> Unit,
    onDuplicate: (LibraryBrush) -> Unit, onDelete: (LibraryBrush) -> Unit,
    preview: @Composable (BrushPreset, Modifier) -> Unit,
    TipAction: @Composable (String, ImageVector, Boolean, () -> Unit) -> Unit,
) {
    val scope = rememberCoroutineScope()
    val selectedCategory = categories.firstOrNull { it.id == section }
    var draggedId by remember { mutableStateOf<String?>(null) }
    var dragPoint by remember { mutableStateOf(Offset.Zero) }
    var searchOpen by remember { mutableStateOf(false) }
    val gridState = rememberLazyGridState()
    var query by remember { mutableStateOf("") }
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Tip library", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            TipAction("Create tip", Icons.Outlined.Add, ready && !busy, {
                onCreate()
            })
            TipAction("Search", Icons.Outlined.Search, true, {
                searchOpen = !searchOpen
                scope.launch { gridState.animateScrollToItem(0) }
            })
            TipAction("Back to canvas", Icons.Outlined.Close, !busy, onDismiss)
        }
        val all = ((BrushPreset.libraryBuiltIns + PixelTool.presets).map { LibraryBrush(it, "TipStroke") } + brushes)
            .sortedBy { libraryOrder.indexOf(it.preset.id.value).takeIf { index -> index >= 0 } ?: Int.MAX_VALUE }
        val shown = (when (section) {
            "My tips" -> all.filter { entry -> brushes.any { it.preset.id == entry.preset.id } }
            "Favorites" -> favoriteIds.mapNotNull { id -> all.firstOrNull { it.preset.id.value == id } }
            else -> selectedCategory?.brushIds?.mapNotNull { id -> all.firstOrNull { it.preset.id.value == id } } ?: all
        }).filter { it.preset.displayName.contains(query, true) || it.author.contains(query, true) }
        val dragTarget = if (draggedId == null) null else gridState.layoutInfo.visibleItemsInfo.filter { info -> shown.any { it.preset.id.value == info.key } }
            .minByOrNull { info ->
                val center = Offset(info.offset.x + info.size.width / 2f, info.offset.y + info.size.height / 2f)
                (center - dragPoint).getDistanceSquared()
            }?.key as? String
        val currentShown by rememberUpdatedState(shown)
        val currentAll by rememberUpdatedState(all)
        val commitMove by rememberUpdatedState(newValue = { source: String, target: String ->
            val ids = when {
                section == "Favorites" -> favoriteIds
                selectedCategory != null -> selectedCategory.brushIds
                else -> currentAll.map { it.preset.id.value }
            }.toMutableList()
            val from = ids.indexOf(source)
            val to = ids.indexOf(target)
            if (from >= 0 && to >= 0 && from != to) {
                ids.add(to, ids.removeAt(from))
                when {
                    section == "Favorites" -> onFavorites(ids)
                    selectedCategory != null -> updateCategories(categories.map { if (it.id == selectedCategory.id) it.copy(brushIds = ids) else it })
                    else -> {
                        onOrder(ids)
                    }
                }
            }
        })
        LaunchedEffect(draggedId) {
            while (draggedId != null) {
                val layout = gridState.layoutInfo
                val edge = 80f
                val scroll = when {
                    dragPoint.y < layout.viewportStartOffset + edge -> -18f
                    dragPoint.y > layout.viewportEndOffset - edge -> 18f
                    else -> 0f
                }
                if (scroll != 0f) gridState.scrollBy(scroll)
                delay(16)
            }
        }
        Box(Modifier.weight(1f).pointerInput(section, query, busy) {
            if (!busy) detectDragGesturesAfterLongPress(
                onDragStart = { point ->
                    gridState.layoutInfo.visibleItemsInfo.firstOrNull { info ->
                        point.x >= info.offset.x && point.x < info.offset.x + info.size.width &&
                            point.y >= info.offset.y && point.y < info.offset.y + info.size.height &&
                            currentShown.any { it.preset.id.value == info.key }
                    }?.let { draggedId = it.key as String; dragPoint = point }
                },
                onDrag = { change, amount -> if (draggedId != null) { dragPoint += amount; change.consume() } },
                onDragEnd = {
                    draggedId?.let { source ->
                        // Resolve from the final pointer, even if release precedes the next composition.
                        val target = gridState.layoutInfo.visibleItemsInfo
                            .filter { info -> currentShown.any { it.preset.id.value == info.key } }
                            .minByOrNull { info ->
                                (Offset(info.offset.x + info.size.width / 2f, info.offset.y + info.size.height / 2f) - dragPoint).getDistanceSquared()
                            }?.key as? String
                        target?.let { commitMove(source, it) }
                    }
                    draggedId = null
                },
                onDragCancel = { draggedId = null },
            )
        }) {
        LazyVerticalGrid(
            columns = GridCells.Adaptive(320.dp), state = gridState, modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TipAction("Import", Icons.Outlined.FileOpen, ready && !busy, { onImport() })
                        TipAction("Manage tip groups", Icons.Outlined.Folder, ready && !busy) { onManage() }
                        val sections = listOf("All tips" to "All tips") + categories.map { it.id to it.name } +
                            listOf("My tips" to "My tips", "Favorites" to "Favorites")
                        sections.forEach { (id, name) ->
                            FilterChip(section == id, { onSection(id) }, label = { Text(name) })
                        }
                    }
                    selectedCategory?.let { category ->
                        TipAction("Export ${category.name} pack", Icons.Outlined.IosShare, !busy && ready && category.brushIds.any { id -> all.any { it.preset.id.value == id } }) {
                            onExportGroup(category.name, category.brushIds.mapNotNull { id -> all.firstOrNull { it.preset.id.value == id } })
                        }
                    }
                    if (searchOpen) OutlinedTextField(query, { query = it }, label = { Text("Search tips") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    if (section == "builtin-ink" && androidInkInfo) Text(
                        if (!inkAvailable) "Jetpack Ink drawing requires Android 14 or newer. Existing custom tips are still available."
                        else "Compare native Ink tips with your existing brushes. Soft is a spray-style brush; eraser tips use native raster masks.",
                        style = MaterialTheme.typography.bodySmall)
                    if (section == "builtin-manga") Text("Use a selection or Paint inside to shade cleanly. Size changes the painted area; Grain scale changes pattern spacing. Keep opacity at 100% for crisp tones.", style = MaterialTheme.typography.bodySmall)
                    if (busy || !ready && message == null) LinearProgressIndicator(Modifier.fillMaxWidth())
                    message?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                }
            }
            if (shown.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) { Text(if (query.isBlank()) "Your tips will appear here. Create a new shape-and-grain tip or import a shared file." else "No matching tips.") }
            items(shown, key = { it.preset.id.value }) { item ->
                val pixel = PixelTool.fromTipId(item.preset.id.value) != null
                val featured = pixel || item.preset.id in BrushPreset.libraryBuiltIns.map { it.id }
                val favorite = item.preset.id.value in favoriteIds
                val usable = item.preset.ink == null || inkAvailable
                OutlinedCard(Modifier.fillMaxWidth().animateItem()
                    .graphicsLayer { alpha = if (draggedId == item.preset.id.value) .3f else 1f }
                    .drawWithContent {
                        drawContent()
                        if (draggedId != null && dragTarget == item.preset.id.value && draggedId != dragTarget) {
                            val after = shown.indexOfFirst { it.preset.id.value == draggedId } < shown.indexOf(item)
                            val x = if (after) size.width - 2.dp.toPx() else 2.dp.toPx()
                            drawLine(Color(0xFFED6A5A), Offset(x, 0f), Offset(x, size.height), 4.dp.toPx())
                        }
                    }.semantics { contentDescription = "${item.preset.displayName}. Hold to reorder" }) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(item.preset.displayName, style = MaterialTheme.typography.titleMedium,
                                    color = if (item.preset.id == current.id) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface)
                                Text(if (item.author.isNotBlank()) item.author else if (item.preset.ink != null) "Jetpack Ink" else "Custom tip",
                                    style = MaterialTheme.typography.bodySmall)
                            }
                            TipAction(if (favorite) "Remove from favorites" else if (favoriteIds.size >= 200) "Favorites full" else "Add to favorites", if (favorite) Icons.Outlined.Star else Icons.Outlined.StarBorder, !busy && (favorite || favoriteIds.size < 200), {
                                onFavorites(if (favorite) favoriteIds - item.preset.id.value else favoriteIds + item.preset.id.value)
                            })
                        }
                        preview(item.preset, Modifier.fillMaxWidth().height(80.dp).background(Color(0xFF303238))
                            .clickable(enabled = !busy && usable, onClickLabel = "Use tip") { onUse(item.preset); onDismiss() }
                            .semantics { contentDescription = "Select ${item.preset.displayName}" })
                        FlowRow {
                            if (!pixel) TipAction(if (featured) "Customize" else "Edit", Icons.Outlined.Edit, ready && !busy, { onEdit(item, featured) })
                            TipAction("Categories", Icons.Outlined.Folder, !busy, { onCategorize(item) })
                                if (!pixel) TipAction("Export", Icons.Outlined.FileDownload, !busy, {
                                    onExport(item)
                                })
                                if (!pixel) TipAction("Share", Icons.Outlined.Share, !busy, {
                                    onShare(item)
                                })
                            if (!pixel) {
                                TipAction("Duplicate", Icons.Outlined.ContentCopy, ready && !busy, {
                                    onDuplicate(item)
                                })
                                if (!featured) TipAction("Delete", Icons.Outlined.DeleteOutline, ready && !busy, { onDelete(item) })
                            }
                        }
                    }
                }
            }
        }
        currentShown.firstOrNull { it.preset.id.value == draggedId }?.let { dragged ->
            Surface(Modifier.offset { IntOffset((dragPoint.x - 90.dp.toPx()).roundToInt(), (dragPoint.y - 40.dp.toPx()).roundToInt()) }
                .width(180.dp), shape = MaterialTheme.shapes.medium, shadowElevation = 8.dp) {
                Column(Modifier.padding(8.dp)) {
                    Text(dragged.preset.displayName, style = MaterialTheme.typography.labelMedium)
                    preview(dragged.preset, Modifier.fillMaxWidth().height(64.dp))
                }
            }
        }
        }
    }
}
