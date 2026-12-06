# Engine demo

A single-file application using raw `Element` values and an explicit `TerminalHost`. For the declarative layout DSL, start with the [layout demo](../LayoutDemo/README.md).

```sh
swift run EngineDemo
```

Tab moves between controls, arrows select topics and scroll details, and Ctrl-C quits. Mouse input is enabled; use `--no-mouse` to preserve normal terminal text selection.

The `SegmentedPicker` at the top of Details shares its selection with the Topics list. Use Left and Right while the picker has focus, or click a segment, to update both controls and the description.

Select **Images** to preview the Layout demo’s command menu in Details. Ghostty and other terminals that support Kitty graphics display the bundled PNG. The demo shows a text description when graphics are unavailable.

The two Formats lists share the same checked IDs. Use Up/Down in the vertical list or Left/Right in the horizontal list, then press Space to toggle the highlighted format. You can also click a format in either list and see both lists update.

[EngineDemo.swift](EngineDemo.swift) shows how to compose lists, a scrolling detail pane, a text field and a Quit button. Its action handler applies text and selection changes to application values, while the host retains focus, caret position and scrolling through stable control IDs.

See [engine and custom controls](../../Documentation/Engine.md) for the API and [repository checks](../../Documentation/Development.md#repository-checks) for validation commands.
