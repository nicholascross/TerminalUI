# Animation stress test

```sh
swift run -c release AnimationDemo
```

The grid uses a 33 ms interval. Start with a shared timeline and switch to independent timelines to compare the same animation at the same tile count.

| Input | Action |
| --- | --- |
| Enter on **Count** | Increment the counter while the grid runs. |
| Alt+F | Toggle fullscreen. Escape also restores the panel view. |
| Alt+R | Stop or start the animation. Stopping removes all timelines. |
| Alt+S | Switch between one shared timeline and one timeline per tile. |
| Alt+L | Cycle through 24, 96, 240 and 480 tiles in the panel view. |
| Ctrl-C | Quit. |

Use an 80 × 32 terminal to see the full 480-tile grid and keyboard hints. The load counts mounted tiles, including any clipped by a smaller terminal. The interval is a target cadence. Under load, the host skips missed steps.

Fullscreen uses one tile per terminal cell below the toolbar and resizes with the terminal. At 80 × 24, per-tile mode runs 1,840 timelines. Leaving fullscreen restores the selected panel load.
