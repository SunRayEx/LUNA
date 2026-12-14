"""Read launchable desktop entries; never run their Exec commands to probe them."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

from gi.repository import Gio, GLib


def installed_flatpaks():
    try:
        result = subprocess.run(['flatpak', 'list', '--app', '--columns=application,arch,branch'],
                                capture_output=True, text=True, check=True, timeout=2)
    except (OSError, subprocess.SubprocessError):
        return None
    return [line.split('\t') for line in result.stdout.splitlines()]


def launchable(app, flatpaks):
    if not Path(app.get_filename()).is_file():
        return False
    command = app.get_commandline()
    if not command:
        return app.get_boolean('DBusActivatable')
    try:
        _, args = GLib.shell_parse_argv(command)
    except GLib.Error:
        return False
    path = os.environ.get('PATH', os.defpath)
    if args and os.path.basename(args[0]) == 'env':
        if not shutil.which(args.pop(0), path=path):
            return False
        while args and re.match(r'^[A-Za-z_][A-Za-z_0-9]*=', args[0]):
            key, value = args.pop(0).split('=', 1)
            if key == 'PATH':
                path = value
        if args[:1] == ['--']:
            args.pop(0)
        elif args and args[0].startswith('-'):
            return True  # Nontrivial env options cannot be resolved statically.
    if not args or not shutil.which(args[0], path=path):
        return False
    tool = os.path.basename(args[0])
    if tool == 'flatpak' and 'run' in args and flatpaks is not None:
        options = args[args.index('run') + 1:]
        ref = app.get_string('X-Flatpak') or next((s for s in options if not s.startswith('-')), '')
        parts = ref.removeprefix('app/').split('/')
        if not parts[0] or '.' not in parts[0]:
            return True
        arch = next((s[7:] for s in options if s.startswith('--arch=')), parts[1] if len(parts) > 1 else '')
        branch = next((s[9:] for s in options if s.startswith('--branch=')), parts[2] if len(parts) > 2 else '')
        return any(len(row) == 3 and row[0] == parts[0] and (not arch or arch == row[1]) and (not branch or branch == row[2]) for row in flatpaks)
    if tool == 'java' and '-jar' in args:
        index = args.index('-jar') + 1
        return index < len(args) and check_file(args[index], app)
    if tool in ('bash', 'sh', 'python', 'python3', 'node', 'perl', 'ruby') and len(args) > 1 and not args[1].startswith(('-', '%')):
        return check_file(args[1], app)
    return True


def check_file(name, app):
    if os.path.isabs(name):
        return Path(name).is_file()
    directory = app.get_string('Path')
    return not directory or (Path(directory) / name).is_file()


if __name__ == '__main__':
    refs = installed_flatpaks()
    entries = []
    for app in Gio.AppInfo.get_all():
        if not app.should_show() or app.get_id() == 'local.umbriel.Launchpad.desktop' or not launchable(app, refs):
            continue
        entries.append(dict(id=app.get_id().removesuffix('.desktop'), name=app.get_display_name(),
                            genericName=app.get_generic_name() or '', keywords=app.get_keywords() or [],
                            icon=app.get_string('Icon') or '', categories=(app.get_categories() or '').split(';')))
    print(json.dumps(sorted(entries, key=lambda e: e['id']), ensure_ascii=False))
