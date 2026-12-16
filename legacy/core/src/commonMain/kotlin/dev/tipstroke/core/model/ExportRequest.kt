package dev.tipstroke.core.model

enum class ExportFormat(val extension: String, val mimeType: String) {
    PNG("png", "image/png"), JPEG("jpg", "image/jpeg"), WEBP("webp", "image/webp")
}

enum class ArtworkDestination { PHOTOS, SHARE, FILE }

data class ExportRequest(
    val format: ExportFormat,
    val quality: Int,
    val scale: Float,
    val transparent: Boolean,
    val fileName: String,
    val destination: ArtworkDestination = ArtworkDestination.PHOTOS,
)

enum class AnimationExportFormat(val extension: String, val mimeType: String) {
    MP4("mp4", "video/mp4"), GIF("gif", "image/gif"), PNG_SEQUENCE("zip", "application/zip"),
}

data class AnimationExportRequest(
    val format: AnimationExportFormat,
    val scale: Float,
    val fileName: String,
    val timing: MediaExportTiming = MediaExportTiming.SMOOTH_VIDEO,
    val destination: ArtworkDestination = ArtworkDestination.PHOTOS,
)
