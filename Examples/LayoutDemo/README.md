# Layout demo

A workspace built with the TerminalUI layout DSL. It has a resizable sidebar, a tabbed inspector, a growing command editor and searchable pane navigation.

```sh
swift run LayoutDemo
```

![Layout demo workspace](../../Documentation/Images/layout-workspace.png)

## Using the demo

| Input | Action |
| --- | --- |
| Alt+1 / Alt+2 / Alt+3 | Focus Topics, Inspector or Command. |
| Alt+O / Alt+E | Show the Inspector’s Overview or Examples tab. |
| Ctrl-P | Open the searchable command menu. |
| Alt+N | Open notification examples. |
| Alt+T | Switch to the light theme or restore the previous theme. |
| Drag the marked right border of Topics | Resize the sidebar. |
| Escape | Cancel the active drag or close the menu and restore focus. |
| Tab | Move between controls. |
| Enter in Command | Submit and clear the draft. |
| Shift+Enter in Command | Insert a newline when the terminal reports the key distinctly. |
| Ctrl-C | Quit. |

Focus starts on Topics. Selecting a topic updates the inspector; moving between panes preserves the selection and command draft. Pasted multiline text stays in the editor without submitting.

Click **Overview** or **Examples** in the Inspector header to switch tabs. While the Inspector has focus, use Left and Right to switch tabs and Up and Down to scroll the page. [InspectorView](Support/Views/InspectorView.swift)

Select **Activity indicator** in Topics and open **Overview** to see a two-second simulated load in the inspector. Select another topic and return to replay it.

Press **Alt+3** and type in the Command editor, then click **Light theme** or press **Alt+T**. You can keep typing in the same draft after the theme changes. The theme button uses `focusable: false`, so Tab skips it. [HeaderView](Support/Views/HeaderView.swift)

Choose **Notifications** in the toolbar or press **Alt+N** to open a compact choice dialog. Use **Tab** and **Enter** to try an acknowledgement dialog with **OK**, or preview an info, success, warning, or error banner. Sample banners disappear after three seconds.

Mouse clicks, wheel scrolling, and drag reports are enabled by default. Run `swift run LayoutDemo --no-mouse` to preserve normal terminal text selection. Control+1–3 also navigate when the terminal reports those combinations distinctly.

## Reading the code

`App/` contains the entry point and theme. `Support/` contains the reusable screen, model and views.

- [LayoutScreen](Support/Views/LayoutScreen.swift) composes the screen, opens the command menu and reads the focused pane.
- [WorkspaceView](Support/Views/WorkspaceView.swift) owns topic selection and shares it with the sidebar and inspector.
- [InspectorView](Support/Views/InspectorView.swift) uses `PanelTab` to place two scrollable pages behind tabs in the title border.
- [CommandPane](Support/Views/CommandPane.swift) owns the editor draft.
- [LayoutViewModel](Support/ViewModels/LayoutViewModel.swift) supplies topics, status and commands.

For the APIs used here, see [layout and sizing](../../Documentation/Layout.md) and [views, state and focus](../../Documentation/Components.md).
