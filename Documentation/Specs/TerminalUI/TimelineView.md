# Periodic TimelineView

**Proposal against commit `38952f1`.** Give a typed component a periodic time sample for a spinner, elapsed-time display, or group of elements that animate together. Place one timeline around content that shares a cadence. Its position determines which component reads the sample and how much content is rebuilt.

```swift
TimelineView(every: .milliseconds(125)) { sample in
    Text(["|", "/", "−", "\\"][sample.step % 4])
}
```

## Timing and lifetime

Accept a positive `Duration` and a `@ViewBuilder` closure. A zero or negative interval fails a precondition. Start the schedule at mount using `ContinuousClock`. The content receives `elapsed == .zero` and `step == 0` on its initial evaluation. When an interval expires, request a frame. Keep at most one request pending per timeline and sample the clock when the host prepares a frame. `TimelineSample` exposes `elapsed: Duration` and `step: Int`. The step counts complete intervals since mount and caps at `Int.max`.

For a 125 ms timeline whose next frame is prepared at 510 ms, the host resolves the content with step 4 and the next deadline is 625 ms. Steps 1 through 3 are skipped. The host can keep a request pending while writing the previous frame or while the terminal is unavailable.

An ordinary parent reevaluation preserves the schedule and supplies the latest content closure. Removing the timeline cancels its task. Remounting starts at zero. Key the private scheduled component by interval, following the timed banner pattern. Changing the interval therefore starts a new schedule **and resets state owned by its content**. Hiding a mounted timeline preserves its lifetime. Remove it when it should stop consuming time.

## Implementation boundary

The view lives in the typed `TerminalUI` target and follows `BannerContent` for keyed mount identity. Each schedule uses a one-shot task that sleeps until the next absolute deadline and checks cancellation before requesting a frame. Consuming the request arms the next deadline. Unmount cancels the task and discards the request.

Add a package-internal preparation hook for typed presentations. The host calls it before resolving a live frame or preview. Frame preparation consumes pending requests using one clock reading and writes the new samples to tracked state. Respect transaction deferral when consuming requests. The body reads the current sample and calls the current content closure. Input routing can still resolve ordinary state and parent changes using the last sample. Keeping timeline requests separate from ordinary component invalidation prevents input-only resolution from advancing the animation.

## Acceptance

- Test the sample calculation with explicit times, including an exact deadline and a delay spanning several intervals. Verify the initial zero sample, parent reevaluation, interval change and unmount through a mounted component.
- Hold frame preparation after a deadline and run input-only resolutions while several intervals elapse. Verify that there is one pending request, no timeline-driven body evaluations during the stall, and one evaluation with the current step when frame preparation resumes.
- Exercise a 33 ms spinner alongside a static sibling and an input counter. Verify that a tick reevaluates the timeline while the sibling stays clean, input still reaches the counter, and removal ends timeline-driven updates.
- In a release Linux PTY run, record terminal dimensions, CPU, emitted frames per second and input latency with the spinner mounted and removed. Use a glyph that visibly changes each step. Report the achieved cadence for this workload. Thousands of independently scheduled components would require a separate performance target and design decision.
