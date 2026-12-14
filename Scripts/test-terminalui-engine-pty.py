"""Check the small engine example and private engine interaction fixture. Run swift build first."""
import base64
import os
from pathlib import Path
import re
import subprocess
import tempfile

from pty_support import TerminalSession, module_objects

root = Path(__file__).resolve().parent.parent
os.chdir(root)
binary = root / '.build/debug/EngineDemo'

for arguments in [(), ('--no-mouse',)]:
    with TerminalSession(binary, *arguments, columns=80, rows=24) as session:
        session.wait('TerminalUI Engine')
        session.send(b'\x1b[B')
        session.wait('TerminalHost decodes input')
        session.send(b'\t\x1b[C')
        session.wait('The application applies text and selection changes')
        session.send(b'\t\t\x1b[200~!\x1b[201~')
        session.wait('Edit this in-memory note.!')
        session.stop(mouse='--no-mouse' not in arguments)
print('EngineDemo selection, text input, mouse opt-out and terminal restoration passed')

fallback = 'Screenshot of the Layout demo’s command menu'
block = '▀'
right = b'\x1b[C'
left = b'\x1b[D'
color_env = dict(os.environ, TERM='xterm-256color', COLORTERM='truecolor', NO_COLOR='')
with TerminalSession(binary, columns=80, rows=24, env=color_env) as s:
    s.wait('TerminalUI Engine')
    s.send(b'\x1b[B' * 3)
    s.wait(block)
    query = re.search(rb'\x1b_Ga=q,i=(\d+),', s.history)
    assert query and b'\x1b_Ga=T,' not in s.history
    assert b'38;2;' in s.history and b'48;2;' in s.history

    # Leave the Kitty query unanswered through keyboard mode changes.
    s.send(b'\t\t' + right)
    s.wait(fallback)
    s.send(right)
    s.wait(block)
    assert b'\x1b_Ga=T,' not in s.history

    s.send(left * 2)
    s.wait('*Auto')
    s.wait(block)
    assert b'\x1b_Ga=T,' not in s.history
    s.stop()

with TerminalSession(binary, columns=80, rows=24, env=color_env) as s:
    s.wait('TerminalUI Engine')
    s.send(b'\x1b[B' * 3)
    s.wait(block)
    query = re.search(rb'\x1b_Ga=q,i=(\d+),', s.history)
    assert query
    s.send(b'\t\t' + right * 2)
    s.wait('*Sampled')

    # A capability response cannot activate Kitty while Sampled is selected.
    s.send(b'\x1b_Gi=' + query[1] + b';OK\x1b\\')
    assert b'\x1b_Ga=T,' not in s.history
    s.send(left)
    s.wait(block, absent=True)
    image = re.search(rb'\x1b_Ga=T,t=d,f=100,i=(\d+),', s.history)
    assert image
    s.wait(fallback, absent=True)

    start = len(s.history)
    s.send(right)
    s.wait(block)
    sampled = s.history[start:]
    deletion = b'\x1b_Ga=d,d=I,i=' + image[1] + b','
    assert sampled.index(deletion) < sampled.index(block.encode())
    assert b'\x1b_Ga=T,' not in sampled

    start = len(s.history)
    s.send(left * 2)
    s.wait(block, absent=True)
    s.wait(fallback, absent=True)
    native = s.history[start:]
    assert re.search(rb'\x1b_Ga=T,t=d,f=100,i=(\d+),', native)
    s.stop()
print('EngineDemo keyboard mode switching, unanswered Kitty probe, native cleanup and sampled cell cleanup passed')

# Keep regression controls out of the public examples, just as ComponentHostProbe does.
bin_path = Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], text=True).strip())
modules = ['CTerminalSupport', 'CTerminalPNG', 'TerminalUICore', 'TerminalUIInput',
           'TerminalUILayoutEngine', 'TerminalUIInteraction', 'TerminalUIRendering',
           'TerminalUIRuntime', 'TerminalUIEngine']
objects = module_objects(bin_path, 'EngineDemo', modules)
with tempfile.TemporaryDirectory(prefix='terminalui-engine-') as directory:
    probe = Path(directory) / 'EngineInteractionProbe'
    subprocess.run(['swiftc', '-swift-version', '6', '-parse-as-library',
                    '-I', str(bin_path / 'Modules'), '-module-cache-path', str(bin_path / 'ModuleCache'),
                    '-Xcc', f'-fmodule-map-file={bin_path}/CTerminalSupport.build/module.modulemap',
                    '-Xcc', f'-fmodule-map-file={bin_path}/CTerminalPNG.build/module.modulemap',
                    'Tests/Fixtures/EngineInteractionProbe/Main.swift', *objects, '-lpng', '-o', str(probe)], check=True)
    with TerminalSession(probe) as s:
        s.wait('Engine interaction probe')
        s.click('Click to place caret:', 2)
        s.send(b'!')
        s.wait('Cl!ick to place caret:')
        s.click('Editable scratchpad', 4)
        s.send(b'\x1b[200~!\nPasted\x1b[201~')
        s.wait('Edit!')
        s.wait('Pastedable scratchpad')
        long_paste = '\n' + '\n'.join(f'L{index}' for index in range(30))
        s.send(b'\x1b[200~' + long_paste.encode() + b'\x1b[201~')
        s.wait('L29able scratchpad')
        s.wheel('L29able scratchpad', down=False, count=15)
        s.wait('Edit!')
        s.send(b'?')
        s.wait('L29?able scratchpad')
        s.wheel('Nested row 0', count=1)
        s.wait('Nested row 3')
        s.wait('Cl!ick to place caret:')
        s.wheel('Nested row 3', count=12)
        s.wait('Cl!ick to place caret:', absent=True)
        s.wait('Outer row')
        previous_frame = len(s.history)
        s.click('Change theme')
        assert b'48;2;248;249;252' in s.history[previous_frame:]
        s.resize(60, 24)
        s.wait('Engine interaction probe')
        previous_frame = len(s.history)
        s.send(b'\x1bx')
        s.wait('Launch failed')
        after_launch = s.history[previous_frame:]
        assert after_launch.index(b'\x1b[?1049l') < after_launch.index(b'\x1b[?1049h')
        s.stop()
    with TerminalSession(probe, '--resize-probe', columns=50, rows=12) as s:
        s.wait('Saved width: pending')
        assert b'\x1b[?1002h' in s.history and b'\x1b[?1006h' in s.history
        assert s.screen()[0][17] == '╮'
        s.mouse((17, 1))
        s.mouse((21, 1), code=32)
        assert s.screen()[0][21] == '╮'
        s.mouse((34, 0), release=True)
        s.wait('Saved width: 27')
        assert s.screen()[0][26] == '╮'
        assert b'\x1b]52;' not in s.history
        s.resize(32, 12)
        s.wait('Saved width: 27')
        assert not any('┼' in line for line in s.screen())
        s.resize(50, 12)
        s.wait('Saved width: 27')
        assert s.screen()[0][26] == '╮'
        s.stop(mouse_mode=1002)
    png_file = root / 'Documentation/Images/layout-commands.png'
    with TerminalSession(probe, '--image-probe', str(png_file), columns=70, rows=20) as s:
        s.wait('Image fallback')
        query = re.search(rb'\x1b_Ga=q,i=(\d+),', s.history)
        assert query and b'\x1b_Ga=T,' not in s.history
        s.send(b'\x1b_Gi=' + query[1] + b';O')
        s.send(b'K\x1b\\')
        s.wait('Image fallback', absent=True)
        initial = bytes(s.history)
        upload = re.search(rb'\x1b_Ga=T,t=d,f=100,i=(\d+),[^;]+,m=1;([^\x1b]+)\x1b\\', initial)
        assert upload
        chunks = [upload[2]] + re.findall(rb'\x1b_Gq=1,m=[01];([^\x1b]+)\x1b\\', initial)
        assert all(len(chunk) == 4096 for chunk in chunks[:-1]) and len(chunks[-1]) <= 4096
        assert base64.b64decode(b''.join(chunks)) == png_file.read_bytes()
        assert b',c=20,r=4,' in upload[0]

        start = len(s.history)
        s.send(b'f')
        filled = s.history[start:]
        assert b'\x1b_Ga=d,d=i,i=' + upload[1] in filled
        assert b'\x1b_Ga=p,i=' + upload[1] + b',q=1,c=20,r=5,C=1,z=0,x=84,y=0,w=760,h=380' in filled
        assert b'\x1b_Ga=T,' not in filled
        s.send(b'f')

        start = len(s.history)
        s.send(b'm')
        moved = s.history[start:]
        assert b'\x1b_Ga=d,d=i,i=' + upload[1] in moved
        assert b'\x1b[2;3H\x1b_Ga=p,i=' + upload[1] + b',q=1,c=22,r=5' in moved
        assert b'\x1b_Ga=T,' not in moved
        s.send(b'o')
        s.wait('Covered')
        assert b'\x1b_Ga=d,d=I,i=' + upload[1] in s.history[start + len(moved):]
        s.send(b'o')
        s.wait('Covered', absent=True)
        s.send(b's')
        s.wait('Image fallback')
        s.send(b's')
        s.wait('Image fallback', absent=True)

        start = len(s.history)
        s.send(b'x')
        s.wait('Resumed')
        resumed = s.history[start:]
        assert resumed.index(b'\x1b_Ga=d,d=I,') < resumed.index(b'\x1b[?1049l')
        assert resumed.index(b'\x1b[?1049h') < resumed.index(b'\x1b_Ga=T,')
        image = re.search(rb'\x1b_Ga=T,t=d,f=100,i=(\d+),', resumed)
        s.send(b'\x1b_Gi=' + image[1] + b';EINVAL: invalid PNG\x1b\\')
        s.wait('Image fallback')
        assert b'\x1b_Ga=d,d=I,i=' + image[1] in s.history[start:]
        s.send(b'm')
        s.wait('Image fallback')
        assert s.history[start:].count(b'\x1b_Ga=T,') == 1
        s.send(b's')
        s.wait('Image fallback')
        start = len(s.history)
        s.send(b's')
        s.wait('Image fallback', absent=True)
        s.stop(mouse=False)
        stopped = s.history[start:]
        image = re.search(rb'\x1b_Ga=T,t=d,f=100,i=(\d+),', stopped)
        assert stopped.index(b'\x1b_Ga=d,d=I,i=' + image[1] + b',') < stopped.index(b'\x1b[?1049l')
print('Engine caret placement, multiline paste, nested wheel routing, live theme change and resize passed')
print('Panel drag without clipboard copying, final release, narrow-terminal recovery and mouse teardown passed')
print('The engine resumes after a foreground command fails to launch')
print('Kitty PNG query, chunking, placement reuse, fallback and foreground handoff passed')
