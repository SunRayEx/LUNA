import os
from pathlib import Path
import subprocess
import sys
import tempfile

from gi.repository import Gio, GLib


def launch_entry(entry_id):
    if '/' in entry_id or not entry_id:
        raise ValueError('无效的应用标识')
    app = Gio.DesktopAppInfo.new(entry_id + '.desktop')
    if not app:
        raise ValueError('找不到该应用的 .desktop 文件')
    if not app.launch([], None):
        raise ValueError('无法启动该应用')


def open_entry(action, entry_id):
    if '/' in entry_id or not entry_id:
        raise ValueError('无效的应用标识')
    filename = entry_id + '.desktop'
    app = Gio.DesktopAppInfo.new(filename)
    if not app:
        raise ValueError('找不到该应用的 .desktop 文件')
    source = Path(app.get_filename())
    if action == 'location':
        os.execlp('dolphin', 'dolphin', '--select', str(source))
    if action != 'edit':
        raise ValueError('未知操作')

    directory = Path(GLib.get_user_data_dir()) / 'applications'
    directory.mkdir(parents=True, exist_ok=True)
    # Keep nested user entries at their current path. Make a private copy
    # for package-owned entries and symlinks before handing off to the editor.
    target = source if source.is_relative_to(directory) else directory / filename
    if target.is_symlink() or not target.exists():
        data = source.read_bytes()
        with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as tmp:
            try:
                tmp.write(data)
                tmp.flush()
                os.replace(tmp.name, target)
            finally:
                Path(tmp.name).unlink(missing_ok=True)
    os.execlp('kwrite', 'kwrite', str(target))


if __name__ == '__main__':
    try:
        if sys.argv[1] == 'launch':
            launch_entry(sys.argv[2])
        else:
            open_entry(*sys.argv[1:])
    except (OSError, ValueError, TypeError, GLib.Error) as error:
        subprocess.run(['notify-send', '启动器', str(error)], check=False)
        sys.exit(1)
