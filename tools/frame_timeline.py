"""Read Android FrameTimeline timing separately for each TipStroke render surface."""
import subprocess
import tempfile
import time
from pathlib import Path


def surface_frame_stats(local):
    from perfetto.trace_processor import TraceProcessor

    with TraceProcessor(trace=str(local)) as tp:
        # SurfaceFrames may include an Ink overlay, the host window and Flutter's
        # SurfaceView. Return all tracks; don't sum by-layer frames or imply pen latency.
        frames = list(tp.query("""
          SELECT layer_name, count(*) AS frames,
            sum(CASE WHEN jank_type != 'None' THEN 1 ELSE 0 END) AS flagged,
            round(percentile(dur / 1000000.0, 95), 1) AS p95_ms
          FROM actual_frame_timeline_slice a JOIN process p USING (upid)
          WHERE (p.name = 'dev.tipstroke.app' OR instr(layer_name, 'dev.tipstroke.app') > 0)
            AND dur > 0 AND layer_name IS NOT NULL
          GROUP BY layer_name ORDER BY frames DESC
        """))
    return [dict(layer=f.layer_name, frames=f.frames, jank_flagged=f.flagged, p95_surface_frame_ms=f.p95_ms) for f in frames]


def measure_gesture(draw):
    """Capture a single gesture after its controls are open and the canvas is idle."""

    remote = "/data/misc/perfetto-traces/tipstroke-gesture.perfetto-trace"
    config = """
buffers: { size_kb: 4096 fill_policy: RING_BUFFER }
data_sources: { config { name: "android.surfaceflinger.frametimeline" } }
data_sources: { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
duration_ms: 2500
"""
    with tempfile.TemporaryDirectory() as directory:
        local = Path(directory) / "gesture.perfetto-trace"
        subprocess.run(["adb", "shell", "perfetto", "--background-wait", "--txt", "-c", "-", "-o", remote],
                       input=config, text=True, capture_output=True, check=True, timeout=10)
        started = time.monotonic()
        draw()
        time.sleep(max(0, 2.8 - (time.monotonic() - started)))
        subprocess.run(["adb", "pull", remote, str(local)], capture_output=True, check=True, timeout=15)
        frames = surface_frame_stats(local)
        if not frames:
            return {"unavailable": "FrameTimeline reported no app surfaces for the gesture"}
        return {"source": "Android FrameTimeline", "capture_ms": 2500, "surface_frames": frames}
