package dev.tipstroke.media;

import java.util.function.Consumer;
import java.util.function.UnaryOperator;

/** UI thread only. Hold at most one owned hover sample, never a contact. */
final class StylusHoverQueue<T> {
    private final Consumer<Runnable> schedule;
    private final UnaryOperator<T> copy;
    private final Consumer<T> recycle, dispatch;
    private boolean scheduled, touching;
    private int buttons;
    private long lastAlive;
    private T pending;

    // While motion is suppressed keep an existing outline alive without
    // sending positions or synthesizing any Flutter pointer events.
    boolean needsHeartbeat(long now) {
        if (!touching || now - lastAlive < 500) return false;
        lastAlive = now;
        return true;
    }

    StylusHoverQueue(Consumer<Runnable> schedule, UnaryOperator<T> copy,
                     Consumer<T> recycle, Consumer<T> dispatch) {
        this.schedule = schedule;
        this.copy = copy;
        this.recycle = recycle;
        this.dispatch = dispatch;
    }

    void discard() {
        if (pending != null) recycle.accept(pending);
        pending = null;
    }

    void contact(boolean active) {
        discard();
        touching = active;
    }

    // Button edges must still reach Flutter immediately, even during touch.
    boolean consume(T event, int state) {
        discard();
        if (state != buttons) {
            buttons = state;
            return false;
        }
        if (!touching) {
            pending = copy.apply(event);
            if (!scheduled) {
                scheduled = true;
                schedule.accept(this::deliver);
            }
        }
        return true;
    }

    private void deliver() {
        scheduled = false;
        T event = pending;
        pending = null;
        if (event == null) return;
        try {
            dispatch.accept(event);
        } finally {
            recycle.accept(event);
        }
    }
}
