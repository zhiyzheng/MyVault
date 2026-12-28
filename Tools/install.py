"""Install only the locally built archive, with an atomic macOS bundle swap."""
import argparse
import ctypes
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import zipfile

CACHE = Path.cwd() / 'build/.myvault.noindex'
NAME = 'MyVault.app'
LS = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def verify(app):
    if app.is_symlink() or not app.is_dir():
        raise ValueError('Expected a real MyVault app directory')
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    if info['CFBundleIdentifier'] != 'local.zhiyzheng.myvault':
        raise ValueError('Unexpected app identifier')
    run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)


def swap(a, b):
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    if rename(os.fsencode(a), os.fsencode(b), 2):  # RENAME_SWAP
        raise OSError(ctypes.get_errno(), 'Atomic swap failed')


def idle():
    if subprocess.run(['/usr/bin/pgrep', '-x', 'MyVault'], stdout=subprocess.DEVNULL).returncode != 1:
        raise SystemExit('Finish editing and quit MyVault before installing.')


def install(folder, backups, test=False):
    target = folder / NAME
    if any(p != target for p in folder.glob('MyVault*.app')):
        raise ValueError('Resolve duplicate applications first')
    if not test:
        idle()
    with tempfile.TemporaryDirectory(dir=folder, prefix='.myvault-', suffix='.noindex') as tmp:
        new = Path(tmp) / NAME
        run('/usr/bin/unzip', '-q', CACHE / 'MyVault.zip', '-d', tmp)
        verify(new)
        run('/usr/bin/cmp', 'Info.plist', new / 'Contents/Info.plist')
        exists = os.path.lexists(target)
        if exists:
            verify(target)
            backups.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=backups, suffix='.zip', delete=False) as f:
                backup = Path(f.name)
            backup.unlink()
            run('/usr/bin/zip', '-Xqr', backup, NAME, cwd=folder)
            with zipfile.ZipFile(backup) as archive:
                if archive.testzip() is not None:
                    raise ValueError('Backup verification failed')
            print('Backup', backup)
        if not test:
            idle()
        if exists:
            swap(new, target)
        else:
            os.rename(new, target)
        try:
            verify(target)
        except BaseException:
            if exists:
                swap(new, target)
            else:
                os.rename(target, new)
            raise
    if not test:
        run(LS, '-f', target)


def self_test():
    with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
        folder = Path(tmp)
        backups = folder / 'backups'
        for _ in range(3):
            install(folder, backups, True)
            assert list(folder.rglob('*.app')) == [folder / NAME]
        assert len(list(backups.glob('*.zip'))) == 2
        (folder / 'MyVault-old.app').mkdir()
        try:
            install(folder, backups, True)
        except ValueError as error:
            assert 'duplicate' in str(error)
        else:
            raise AssertionError('Duplicate not detected')
    print('PASS first install, two updates, compressed backups, duplicate guard')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--self-test', action='store_true')
    if parser.parse_args().self_test:
        self_test()
    else:
        install(Path('/Applications'), CACHE / 'backups')
