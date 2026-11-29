# Documentation

Start with the [package README](../README.md) for a complete application and a quick introduction to the layout DSL.

| Guide | What it covers |
| --- | --- |
| [Layout and sizing](Layout.md) | Containers, spacing, flexible panes and responsive arrangements. |
| [Views, state and focus](Components.md) | Reusable views, bindings, callbacks, menus and navigation. |
| [Command-line arguments](Arguments.md) | Typed options and shared terminal settings. |
| [Engine and custom controls](Engine.md) | Raw elements, custom widgets and integration with declarative views. |
| [Architecture](Architecture.md) | How the two APIs share an engine and how state, layout, input, and terminal output fit together. |

## Examples

- [Layout demo](../Examples/LayoutDemo/README.md): a workspace with shared selection, an inspector, a growing editor and command navigation.
- [Repository browser](../Examples/RepositoryDemo/README.md): a complete Git browser with responsive panes.
- [Engine demo](../Examples/EngineDemo/README.md): a small application using raw elements and an explicit host.

## Repository checks

Use Swift 6.3 and run these commands from the repository root.

```sh
swift build -j 4
swift test -j 4
bash Scripts/test-terminalui-components-consumer.sh
```

The consumer check builds external Swift packages to exercise the public APIs and module boundaries. On Linux, build first and run the Python 3 PTY checks to exercise real terminal input, resize, and restoration.

```sh
python3 Scripts/test-terminalui-components-pty.py
python3 Scripts/test-terminalui-layout-pty.py
python3 Scripts/test-terminalui-layout-pty.py --no-mouse
python3 Scripts/test-terminalui-pty.py
python3 Scripts/test-terminalui-engine-pty.py
```
