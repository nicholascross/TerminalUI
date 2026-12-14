# Development guide

## Repository checks

Use Swift 6.3 and run these commands from the repository root. On Linux, install the libpng development headers and library (`libpng-dev` on Debian and Ubuntu, `libpng` on Arch). Apple builds use Image I/O.

```sh
swift build -j 4
swift test -j 4
bash Scripts/test-terminalui-components-consumer.sh
```

The consumer check builds external Swift packages to exercise the public APIs and module boundaries. macOS CI also builds a clean external package with Xcode 27.2 and Swift Build. On Linux, build first and run the Python 3 PTY checks to exercise real terminal input, resizing and restoration.

```sh
python3 Scripts/test-terminalui-components-pty.py
python3 Scripts/test-terminalui-layout-pty.py
python3 Scripts/test-terminalui-layout-pty.py --no-mouse
python3 Scripts/test-terminalui-pty.py
python3 Scripts/test-terminalui-engine-pty.py
```
