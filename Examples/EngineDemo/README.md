# Engine demo

A single-file application using raw `Element` values and an explicit `TerminalHost`. For the declarative layout DSL, start with the [layout demo](../LayoutDemo/README.md).

```sh
swift run EngineDemo
```

Tab moves between controls, arrows select topics and scroll details, and Ctrl-C quits. Mouse input is enabled; use `--no-mouse` to preserve normal terminal text selection.

The `SegmentedPicker` at the top of Details shares its selection with the Topics list. Use Left and Right while the picker has focus, or click a segment, to update both controls and the description.

Select **Charts** and use the chart picker to try horizontal or vertical bars, grouped build comparisons, or 100% stacked capacity bars. **Line** plots build times on their own. **Spike** shows CPU load jumping from 20% to 95% for one sample. **Trend** layers the rolling average and a target over build times and shows the same build times in a one-row sparkline. Resize the terminal to see the chart adapt to the Details pane.

Select **Images** to preview the Layout demo’s command menu in Details. Tab to the image mode picker and use Left or Right to switch modes, or click a segment. **Auto** is selected initially. It uses Kitty graphics in Ghostty and other compatible terminals when the preview can be placed natively, and falls back to sampled cells. **Native** shows alt text if Kitty graphics are unavailable. **Sampled** draws the same PNG using colored cells, including in Ghostty. With color output disabled, for example by setting `NO_COLOR=1`, the sampled preview displays alt text.

The two Formats lists share the same checked IDs. Use Up/Down in the vertical list or Left/Right in the horizontal list, then press Space to toggle the highlighted format. You can also click a format in either list and see both lists update.

[EngineDemo.swift](EngineDemo.swift) shows how to compose lists, a scrolling detail pane, a text field and a Quit button. Its action handler applies text and selection changes to application values, while the host retains focus, caret position and scrolling through stable control IDs.

See [engine and custom controls](../../Documentation/Engine.md) for the API and [repository checks](../../Documentation/Development.md#repository-checks) for validation commands.
