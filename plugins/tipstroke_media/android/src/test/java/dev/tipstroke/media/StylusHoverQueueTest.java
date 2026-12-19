package dev.tipstroke.media;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.junit.Test;
import static org.junit.Assert.*;

public class StylusHoverQueueTest {
    private final List<Runnable> frames = new ArrayList<>();
    private final List<Integer> recycled = new ArrayList<>();
    private final List<Integer> sent = new ArrayList<>();
    private final StylusHoverQueue<Integer> hover = new StylusHoverQueue<>(
        frames::add, sample -> sample, recycled::add, sent::add);

    @Test public void burstDeliversOnlyLatestAndRecyclesAll() {
        for (int i = 0; i < 100; i++) assertTrue(hover.consume(i, 0));
        assertEquals(1, frames.size());
        frames.remove(0).run();
        assertEquals(Arrays.asList(99), sent);
        assertEquals(100, recycled.size());
    }

    @Test public void exitBeforeFrameNeverResurrectsOutline() {
        hover.consume(1, 0);
        hover.discard();
        frames.remove(0).run();
        assertTrue(sent.isEmpty());
        assertEquals(Arrays.asList(1), recycled);
        hover.consume(2, 0);
        frames.remove(0).run();
        assertEquals(Arrays.asList(2), sent);
    }

    @Test public void touchesPreemptPendingMotionThroughLastLiftOrCancel() {
        hover.consume(1, 0);
        hover.contact(true);
        assertTrue(hover.consume(2, 0));
        frames.remove(0).run();
        assertTrue(sent.isEmpty());
        hover.contact(true); // second finger
        hover.contact(true); // first finger up
        assertTrue(hover.consume(3, 0));
        assertTrue(frames.isEmpty());
        hover.contact(false);
        hover.consume(4, 0);
        frames.remove(0).run();
        assertEquals(Arrays.asList(4), sent);
        assertEquals(Arrays.asList(1, 4), recycled);
    }

    @Test public void heartbeatIsBoundedAndOnlyWhileTouching() {
        assertFalse(hover.needsHeartbeat(2000));
        hover.contact(true);
        assertTrue(hover.needsHeartbeat(2010));
        assertFalse(hover.needsHeartbeat(2490));
        assertTrue(hover.needsHeartbeat(2510));
        hover.contact(false);
        assertFalse(hover.needsHeartbeat(3500));
    }

    @Test public void buttonEdgesStayImmediateAcrossTouch() {
        hover.contact(true);
        assertFalse(hover.consume(1, 32));
        assertTrue(hover.consume(2, 32));
        assertFalse(hover.consume(3, 0));
        assertTrue(frames.isEmpty());
    }
}
