"""Validate real external SwiftPM consumers and the curated public API boundary."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parent.parent
os.chdir(root)

def run(args, **kwargs):
    result = subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs)
    if result.returncode:
        raise RuntimeError(' '.join(map(str, args)) + '\n' + (result.stdout + result.stderr)[-14000:])
    return result.stdout

graph = json.loads(run(['swift', 'package', 'dump-package']))
products = {product['name'] for product in graph['products']}
assert {'TerminalUI', 'TerminalUIEngine', 'TerminalUIBridge', 'TerminalUIChroma', 'TerminalUIMermaid'} <= products
assert not {'TerminalUIComponents', 'TerminalUILayout'} & products
by_name = {target['name']: target for target in graph['targets']}
def dependencies(name):
    return {dependency['byName'][0] for dependency in by_name[name]['dependencies'] if 'byName' in dependency}
assert 'TerminalUIEngine' not in dependencies('TerminalUI')
assert not {'TerminalUI', 'TerminalUIComponentMacros'} & dependencies('TerminalUIEngine')
assert dependencies('TerminalUIInteraction') == {'TerminalUICore'}
assert dependencies('TerminalUIBridge') == {'TerminalUI', 'TerminalUIEngine', 'TerminalUICore'}
assert 'TerminalUICore' in dependencies('TerminalUIChroma')
assert dependencies('TerminalUIArgumentParser') == {'TerminalUI', 'TerminalUIComponentMacros'}
assert not {'TerminalUIArgumentParser', 'ArgumentParser'} & dependencies('TerminalUI')
assert not {'TerminalUIArgumentParser', 'ArgumentParser'} & dependencies('TerminalUIEngine')
assert any(dependency.get('product', [None])[0] == 'ArgumentParser' for dependency in by_name['TerminalUIArgumentParser']['dependencies'])
for target in ['TerminalUICore', 'TerminalUIInput', 'TerminalUILayoutEngine',
               'TerminalUIInteraction', 'TerminalUIRendering', 'TerminalUIRuntime', 'TerminalUIComponentRuntime', 'TerminalUIChroma']:
    assert not {'TerminalUI', 'TerminalUIEngine', 'TerminalUIBridge'} & dependencies(target)
    for path in (root / 'Sources' / target).rglob('*.swift'):
        assert not re.search(r'^.*import (?:TerminalUI|TerminalUIEngine|TerminalUIBridge)$', path.read_text(), re.MULTILINE), path
assert not any('@_exported import' in path.read_text() for path in (root / 'Sources').rglob('*.swift'))
print('Package graph and imports: independent facades, explicit bridge, shared Chroma models and no re-exports passed')

with tempfile.TemporaryDirectory(prefix='terminalui-api-') as directory:
    package = Path(directory)
    manifest = '''// swift-tools-version: 6.3
import PackageDescription
let package = Package(name: "ExternalConsumers", dependencies: [
    .package(name: "TerminalUI", path: ROOT),
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2")
], targets: [
    .executableTarget(name: "HighConsumer", dependencies: [.product(name: "TerminalUI", package: "TerminalUI")]),
    .executableTarget(name: "EngineConsumer", dependencies: [.product(name: "TerminalUIEngine", package: "TerminalUI")]),
    .executableTarget(name: "CompositionConsumer", dependencies: [.product(name: "TerminalUIEngine", package: "TerminalUI")]),
    .executableTarget(name: "EditorConsumer", dependencies: [
        .product(name: "TerminalUIEngine", package: "TerminalUI"),
        .product(name: "TerminalUI", package: "TerminalUI"),
        .product(name: "TerminalUIBridge", package: "TerminalUI")
    ]),
    .executableTarget(name: "ArgumentConsumer", dependencies: [
        .product(name: "TerminalUI", package: "TerminalUI"),
        .product(name: "TerminalUIArgumentParser", package: "TerminalUI"),
        .product(name: "ArgumentParser", package: "swift-argument-parser")
    ]),
    .executableTarget(name: "BridgeConsumer", dependencies: [
        .product(name: "TerminalUI", package: "TerminalUI"),
        .product(name: "TerminalUIEngine", package: "TerminalUI"),
        .product(name: "TerminalUIBridge", package: "TerminalUI"),
        .product(name: "TerminalUIChroma", package: "TerminalUI"),
        .product(name: "TerminalUIMermaid", package: "TerminalUI")
    ])
])
'''.replace('ROOT', json.dumps(str(root)))
    (package / 'Package.swift').write_text(manifest)
    for target in ['HighConsumer', 'EngineConsumer', 'BridgeConsumer', 'ArgumentConsumer', 'EditorConsumer', 'CompositionConsumer']:
        (package / 'Sources' / target).mkdir(parents=True)
    (package / 'Sources/HighConsumer/Main.swift').write_text((root / 'Tests/Fixtures/PublicAPIConsumer/Consumer.swift').read_text())
    (package / 'Sources/ArgumentConsumer/Main.swift').write_text((root / 'Tests/Fixtures/ArgumentApplicationConsumer/Main.swift').read_text())
    editor_target = package / 'Sources/EditorConsumer'
    for fixture in sorted((root / 'Tests/Fixtures/IndependentEditorConsumer').glob('*.swift')):
        (editor_target / fixture.name).write_text(fixture.read_text())
    for name in ['EditorCoordinates.swift', 'EditorSurface.swift']:
        original = root / 'Sources/TerminalUICore/Widgets' / name
        (editor_target / name).write_text('import TerminalUIEngine\n' + original.read_text())
    composition_target = package / 'Sources/CompositionConsumer'
    for fixture in sorted((root / 'Tests/Fixtures/IndependentCompositionConsumer').glob('*.swift')):
        (composition_target / fixture.name).write_text(fixture.read_text())
    core = root / 'Sources/TerminalUICore'
    for name in ['Widgets/Outline.swift', 'Widgets/TabsWidget.swift', 'Widgets/DividerSurface.swift',
                 'Widgets/ListSurface.swift', 'Widgets/TextSurface.swift', 'Text/TextContent.swift']:
        original = core / name
        (composition_target / original.name).write_text('import TerminalUIEngine\n' + original.read_text())
    (package / 'Sources/EngineConsumer/Main.swift').write_text('''import TerminalUIEngine
struct Widget: RetainedSurface, RetainedSurfacePlacement {
    func measure(_ context: SurfaceMeasurement, state: Void) -> WidgetSize { .init(width: 6, height: 1) }
    func place(in context: SurfaceAllocation, state: inout Void) -> Self { self }
    func draw(in drawing: inout SurfaceDrawing) { drawing.write("engine", row: 0) }
    func respond(to event: TerminalEvent, context: SurfaceInput<Void>, state: inout Void) -> UIEventResult? {
        event == .key(.enter) ? .rebuild(action: .activated("widget")) : nil
    }
}
struct OneChild: ElementLayout {
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        subviews[0].sizeThatFits(proposal)
    }
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        [.init(index: 0, x: 1, y: 0, size: subviews[0].sizeThatFits(.init(width: size.width)))]
    }
}
@MainActor final class RawApp: TerminalUIEngine.TerminalApplication {
    func view() -> TerminalUIEngine.Element { .layout(OneChild(), children: [.retainedSurface(Widget(), id: "widget", focusable: true)]) }
    func handle(_ action: UIAction) {}
}
@main struct Main {
    @MainActor static func main() {
        let app = RawApp()
        let source = RawApplicationPresentation(app)
        precondition(TerminalHost().preview(source)[0].hasPrefix(" engine"))
        let engine = UIEngine()
        let root = app.view()
        precondition(engine.render(root, width: 20, height: 2)[0].hasPrefix(" engine"))
        precondition(engine.handle(.enter, in: root) == .activated("widget"))
        var decoder = TerminalUIEngine.InputDecoder()
        precondition(decoder.feed([13]) == [.enter])
    }
}
''')
    (package / 'Sources/BridgeConsumer/Main.swift').write_text('''import TerminalUI
import TerminalUIEngine
import TerminalUIBridge
import TerminalUIChroma
import TerminalUIMermaid
@main struct Main {
    @MainActor static func main() throws {
        let diagram = try MermaidDocument("graph LR; A-->B")
        let typed = TerminalApp(root: MermaidDiagram(diagram)).preview(width: 20, height: 3)
        let rendered = UIEngine().render(.mermaidDiagram(diagram), width: 20, height: 3)
        precondition(typed == rendered && rendered[1].contains("▶"))
        let spans = try SyntaxHighlighter().spans("let answer = 42", language: "swift")
        let view = EngineContent(TerminalUIEngine.Element.text("embedded"))
        let source = ViewPresentation(root: TerminalUI.Column {
            view
            TerminalUI.Paragraph(spans)
        })
        let frame = TerminalUIEngine.TerminalHost().preview(source)
        precondition(frame.joined().contains("embedded"))
        precondition(frame.joined().contains("let answer = 42"))
        let raw = TerminalUIEngine.Element.paragraph(spans)
        precondition(UIEngine().render(raw, width: 30, height: 1)[0].contains("let answer = 42"))
    }
}
''')
    # Reuse the workspace build cache; the consumers themselves have no package access.
    build = ['swift', 'build', '--package-path', str(package), '--scratch-path', str(root / '.build'), '-j', '4']
    for product in ['HighConsumer', 'EngineConsumer', 'BridgeConsumer', 'ArgumentConsumer', 'EditorConsumer', 'CompositionConsumer']:
        run(build + ['--product', product])
    bin_path = Path(run(build + ['--show-bin-path']).strip())
    preview = run([str(bin_path / 'HighConsumer'), '--preview'])
    assert 'Workspace' in preview
    run([str(bin_path / 'EngineConsumer')])
    run([str(bin_path / 'BridgeConsumer')])
    editor_consumer = bin_path / 'EditorConsumer'
    run([str(editor_consumer)])
    print('Independent editor sources: both editor modes matched styled frames, focus, actions and render work counts')
    if sys.platform == 'linux':
        from pty_support import TerminalSession

        editor_results = []
        for arguments in [(), ('--built-in',)]:
            with TerminalSession(editor_consumer, '--terminal', *arguments, columns=10, rows=2) as session:
                session.wait('gg')
                # One input batch must place the caret against the wheel's new viewport before typing.
                session.send(b'\x1b[<64;1;1M\x1b[<0;1;1M!')
                session.wait('!dd')
                session.stop()
                final = re.search(rb'Editor final value: (.*)\r?\nEditor view calls: (\d+)', session.history)
                assert final and final[1].strip() == b'aa|bb|cc|!dd|ee|ff|gg|hh', session.history
                editor_results.append(final[2])
        assert editor_results[0] == editor_results[1], editor_results
        print('Independent editor PTY: batched wheel, caret placement, text edit and retained view-call parity passed')
        with TerminalSession(bin_path / 'CompositionConsumer', columns=64, rows=16) as session:
            session.wait('Selectable row 0')
            session.click('Preview')
            session.wait('Preview page')
            session.send(b'\x1b[D')
            session.wait('Selectable row 0')
            session.click('Second item')
            session.wait('Opened: b')
            behind_modal = session.position('Open modal')
            session.mouse(behind_modal)
            session.wait('Modal scope')
            session.mouse(behind_modal, release=True)
            session.send(b'\x1b')
            session.wait('Modal scope', absent=True)
            session.wait('Opened: b')
            assert 'Opened: invalid' not in '\n'.join(session.screen())
            session.wheel('Selectable row 0')
            start = session.position('Selectable row 3')
            end = (start[0] + 3, start[1])
            session.mouse(start)
            session.mouse(end, code=32)
            session.mouse(end, release=True)
            assert b'\x1b]52;c;U2VsZQ==' in session.history
            edge = session.screen()[0].index('┐')
            session.mouse((edge, 1))
            session.mouse((edge + 4, 1), code=32)
            session.mouse((edge + 4, 1), release=True)
            session.wait('Width: 36')
            session.stop(mouse_mode=1002)
        print('Independent composition PTY: tabs, matched release, modal invalidation, source copy, and live resize passed')
    assert 'typed-external-preview' in run([str(bin_path / 'ArgumentConsumer'), '--message', 'typed-external-preview', '--preview'])
    for args, exit_code in [(['--message', 'do-not-build', '--help'], 0),
                            (['--message', 'do-not-build', '--unknown'], 64), (['--message'], 64)]:
        result = subprocess.run([str(bin_path / 'ArgumentConsumer'), *args], text=True, capture_output=True)
        assert result.returncode == exit_code, (args, result.stdout, result.stderr)
        assert 'Usage:' in result.stdout + result.stderr or 'USAGE:' in result.stdout + result.stderr
    print('Argument-aware external application: generated initializer, typed preview and help/errors before root construction passed')
    print('External SwiftPM consumers: opaque and typed bodies, generics, private macros, engine/retained surface, both bridges, Chroma and Mermaid passed')

    c_modules = ['CTerminalSupport']
    if sys.platform == 'linux':
        c_modules.append('CTerminalPNG')
    module_maps = [arg for module in c_modules
                   for arg in ('-Xcc', f'-fmodule-map-file={bin_path}/{module}.build/module.modulemap')]
    compiler = ['swiftc', '-typecheck', '-swift-version', '6', '-parse-as-library', '-module-name', 'BoundaryConsumer',
                '-I', str(bin_path / 'Modules'), '-module-cache-path', str(bin_path / 'ModuleCache'),
                *module_maps]
    excluded = ['Element', 'UIEngine', 'TerminalHost', 'InputDecoder', 'FrameEncoder', 'Canvas', 'CellGrid',
                'RetainedSurface', 'SurfaceMeasurement', 'SurfaceDrawing', 'TerminalPresentationSource', 'PresentationServices']
    checks = [(name, f'let value: {name}? = nil', f"cannot find type '{name}'") for name in excluded]
    checks += [
        ('removed-component', '@MainActor func check() { _ = Component(Text("x"), key: "x") }', "cannot find 'Component' in scope"),
        ('removed-menu-action', 'let value: MenuAction? = nil', "cannot find type 'MenuAction'"),
        ('removed-menu-action-builder', 'let value: MenuActionBuilder? = nil', "cannot find type 'MenuActionBuilder'"),
        ('inferred-host', '@MainActor func check() { _ = TerminalApp(root: Text("x")).host }', "'host' is inaccessible"),
        ('inferred-presentation', '@MainActor func check() { _ = TerminalApp(root: Text("x")).presentation }', "'presentation' is inaccessible"),
        ('harness-elements', '@MainActor func check() { _ = ApplicationHarness(root: Text("x")).resolve() }', "has no member 'resolve'"),
    ]
    for name, source, expected in checks:
        path = package / (name + '.swift')
        path.write_text('import TerminalUI\n' + source + '\n')
        result = subprocess.run(compiler + [str(path)], text=True, capture_output=True)
        assert result.returncode != 0 and expected in result.stderr, (name, result.stdout, result.stderr)
    print(f'Public boundary: {len(checks)} external compile-failure fixtures passed')

    symbols = package / 'symbols'
    symbols.mkdir()
    triple = json.loads(run(['swiftc', '-print-target-info']))['target']['triple']
    run(['swift', 'symbolgraph-extract', '-module-name', 'TerminalUI', '-I', str(bin_path / 'Modules'), '-target', triple,
         '-minimum-access-level', 'public', '-output-dir', str(symbols), '-module-cache-path', str(bin_path / 'ModuleCache'),
         *module_maps])
    graph = json.loads((symbols / 'TerminalUI.symbols.json').read_text())
    forbidden = re.compile(r'\b(?:' + '|'.join(excluded) + r')\b')
    for symbol in graph['symbols']:
        for fragment in symbol.get('declarationFragments', []):
            # Collection.Element is a generic associated type, not the raw engine Element.
            if forbidden.fullmatch(fragment['spelling']) and fragment.get('preciseIdentifier', '').startswith(('s:14TerminalUICore', 's:17TerminalUIRuntime', 's:19TerminalUIRendering', 's:15TerminalUIInput')):
                raise AssertionError(symbol['pathComponents'])
    print(f'Public symbol graph: {len(graph["symbols"])} declarations inspected without excluded engine types')

    # Compile unchanged implementation bodies in a different module with package access,
    # and execute them beside the built-ins against the same engine objects.
    implementations = package / 'RelocatedComponents'
    implementations.mkdir()
    core = root / 'Sources' / 'TerminalUICore'
    # Image previews use TerminalUICore's internal drawing and native placement APIs.
    image_preview_sources = {'ImagePreviewSurface.swift', 'SampledImage.swift'}
    paths = sorted(path for path in (core / 'Widgets').glob('*.swift') if path.name not in image_preview_sources)
    paths.extend(core / name for name in ['RawStackLayout.swift', 'StackLayout.swift'])
    sources = []
    for original in paths:
        copy = implementations / original.name
        copy.write_text('import TerminalUICore\n' + original.read_text())
        sources.append(str(copy))
    fixture = root / 'Tests/Fixtures/PackageComponentConsumer/Main.swift'
    compile_components = compiler.copy()
    compile_components.remove('-typecheck')
    compile_components[compile_components.index('BoundaryConsumer')] = 'RelocatedComponents'
    engine_link = bin_path / 'EngineConsumer.product' / 'Objects.LinkFileList'
    objects = [name for name in engine_link.read_text().splitlines() if '/EngineConsumer.build/' not in name]
    executable = implementations / 'probe'
    linker_flags = ['-lpng'] if sys.platform == 'linux' else []
    run(compile_components + ['-package-name', 'terminalui', *sources, str(fixture), *objects, *linker_flags, '-o', str(executable)])
    run([str(executable)])
    print(f'Package extension boundary: {len(paths)} relocated source files compiled and executed with frame, input and work-count parity')

    denied = implementations / 'Denied.swift'
    for module, symbol, type_name in [
        ('TerminalUICore', 'SurfaceImplementation', 'SurfaceImplementation'),
        ('TerminalUICore', 'SurfaceState', 'SurfaceState'),
        ('TerminalUICore', 'SurfaceInputGeometry', 'SurfaceInputGeometry'),
        ('TerminalUICore', 'ElementPaintContext', 'ElementPaintContext'),
        ('TerminalUICore', 'StackResizeAllocation', 'StackResizeAllocation'),
        ('TerminalUICore', 'SelectableCell', 'SelectableCell'),
        ('TerminalUIRendering', 'FramePointerScene', 'FramePointerScene'),
        ('TerminalUILayoutEngine', 'LayoutNode', 'LayoutNode'),
    ]:
        denied.write_text(f'import {module}\nlet implementation: {type_name}? = nil\n')
        result = subprocess.run(compiler + [str(denied)], text=True, capture_output=True)
        assert result.returncode != 0 and f"cannot find type '{symbol}'" in result.stderr, result.stderr
    print('Independent packages can use retained surfaces through the provisional API while engine storage remains inaccessible')
