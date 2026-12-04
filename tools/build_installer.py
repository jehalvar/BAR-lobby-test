"""Build a per-user Windows setup executable with its own reviewed launcher service."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

from build_windows import ROOT, build, sha256_file


def build_installer(launcher, content_config, compiler, output, version):
    import re
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise SystemExit('Use a numeric major.minor.patch installer version')
    # A new staging directory avoids carrying obsolete/unintended files into a release.
    import tempfile
    output.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix='stage-', dir=output))
    build(launcher, content_config, stage, standalone=True)
    notices = stage / 'notices'
    notices.mkdir()
    shutil.copy2(ROOT / 'libs/spring-launcher/LICENSE', notices / 'spring-launcher-LICENSE.txt')
    shutil.copy2(ROOT / 'libs/chiliui/LICENSE', notices / 'GPL-2.0.txt')
    (notices / 'THIRD-PARTY-NOTICES.txt').write_text(
        'Community source: https://github.com/jehalvar/BAR-lobby-test\n'
        'Lobby source/assets and their existing notices are included in the embedded lobby.sdz ZIP archive.\n'
        'The bootstrap and build sources are installed in the source directory. New wrapper code: GPL-2.0-or-later.\n'
        'Launcher service: https://github.com/beyond-all-reason/spring-launcher (MIT); BAR packaging: https://github.com/beyond-all-reason/BYAR-Chobby.\n'
        'Electron and Chromium notices: support/LICENSE.electron.txt and support/LICENSES.chromium.html.\n'
        'Bundled npm dependency notices are retained in support/resources/app.asar and app.asar.unpacked.\n'
        'Downloader sources: https://github.com/beyond-all-reason/pr-downloader\n'
        'Butler sources/licenses: https://github.com/itchio/butler\n'
        '7-Zip sources/license: https://www.7-zip.org/ (LGPL and unRAR restriction); 7zip-bin wrapper notice is retained.\n'
        'Engine/game/maps are downloaded on demand from their distribution services and retain their own licenses.\n', encoding='utf-8')
    sources = stage / 'source'
    sources.mkdir()
    for relative in ('tools/windows/Launcher.cs', 'tools/windows/launch-packaged.ps1', 'tools/windows/installer.iss',
                     'tools/windows/INSTALL-INFO.txt', 'tools/build_windows.py', 'tools/build_installer.py'):
        destination = sources / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / relative, destination)
    shutil.copy2(stage / 'BuildInfo.cs', sources / 'BuildInfo.cs')
    shutil.copy2(stage / 'manifest.json', sources / 'manifest.json')
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT).decode().strip()
    if subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT):
        revision += ' + working tree changes (included bootstrap sources are authoritative)'
    (sources / 'REVISION.txt').write_text(revision + '\n')
    shutil.copy2(ROOT / 'tools/windows/INSTALL-INFO.txt', stage / 'INSTALL-INFO.txt')
    (stage / 'installed-community-lobby.txt').write_text('BAR-lobby-test installer v1\n')
    subprocess.run([str(compiler), '/Qp', '/DStageDir=' + str(stage), '/DOutputDir=' + str(output),
                    '/DPackageVersion=' + version, str(ROOT / 'tools/windows/installer.iss')], check=True)
    setup = output / ('BAR-Community-Lobby-Setup-' + version + '.exe')
    checksum = sha256_file(setup)
    setup.with_suffix('.exe.sha256').write_text(checksum + '  ' + setup.name + '\n')
    print(json.dumps({'installer': str(setup), 'bytes': setup.stat().st_size, 'sha256': checksum, 'stage': str(stage)}, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--launcher', type=Path, required=True)
    parser.add_argument('--content-config', type=Path, required=True)
    parser.add_argument('--compiler', type=Path, required=True, help='Inno Setup 6 ISCC.exe')
    parser.add_argument('--output', type=Path, default=ROOT / 'dist/installer')
    parser.add_argument('--version', default='0.3.0')
    args = parser.parse_args()
    build_installer(args.launcher.resolve(), args.content_config.resolve(), args.compiler.resolve(), args.output.resolve(), args.version)
