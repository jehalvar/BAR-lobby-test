"""Build a Windows EXE containing the reviewed Lua lobby; no pip/npm dependencies."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]


def sha256_file(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def build(launcher: Path, content_config: Path, output: Path):
    compiler = Path('C:/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe')
    if not compiler.is_file():
        raise SystemExit('Windows .NET Framework 4 compiler is required.')
    source = (ROOT / 'LuaMenu/widgets/api_analytics.lua').read_text()
    if 'local UPSTREAM_TELEMETRY_ENABLED = false' not in source:
        raise SystemExit('Telemetry must remain disabled before packaging.')
    files = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
    files = sorted(p for p in files if p and not p.startswith(('.github/', 'tests/', 'tools/', 'docs/', 'profile/')))
    digest = hashlib.sha256()
    for name in files:
        digest.update(name.encode() + b'\0' + (ROOT / name).read_bytes())
    for path in [ROOT / 'tools/windows/Launcher.cs', ROOT / 'tools/windows/launch-packaged.ps1', content_config]:
        digest.update(path.read_bytes())
    launcher_hash = sha256_file(launcher.parent / 'resources/app.asar')
    exe_hash = sha256_file(launcher)
    digest.update((launcher_hash + exe_hash).encode())
    build_id = digest.hexdigest()[:12]
    output.mkdir(parents=True, exist_ok=True)
    payload = output / 'lobby.sdz'
    with zipfile.ZipFile(payload, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for name in files:
            data = (ROOT / name).read_bytes()
            if name == 'modinfo.lua':
                text = data.decode().replace("name = 'BYAR Chobby'", "name = 'BAR-lobby-test'")
                text = text.replace("version = '$VERSION'", f"version = '{build_id}'")
                data = text.encode()
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data)
    seed = json.loads(content_config.read_text(encoding='utf-8-sig'))
    seed = next(s for s in seed['setups'] if s['package']['id'] == 'manual-win')
    (output / 'content-seed.json').write_text(json.dumps(seed), encoding='utf-8')
    manifest = {
        'build': build_id, 'menuName': 'BAR-lobby-test ' + build_id,
        'archiveName': 'bar-lobby-test-' + build_id + '.sdz',
        'lobbySha256': sha256_file(payload),
        'launcherSha256': launcher_hash,
        'launcherExeSha256': exe_hash,
    }
    (output / 'manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
    (output / 'BuildInfo.cs').write_text('internal static class BuildInfo { public const string Id = "' + build_id + '"; }')
    exe = output / 'BAR-lobby-test.exe'
    command = [str(compiler), '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/out:' + str(exe),
               '/reference:System.Windows.Forms.dll', str(ROOT / 'tools/windows/Launcher.cs'), str(output / 'BuildInfo.cs')]
    for path in [ROOT / 'tools/windows/launch-packaged.ps1', output / 'manifest.json', output / 'content-seed.json', payload]:
        command.append('/resource:' + str(path) + ',' + path.name)
    subprocess.run(command, cwd=ROOT, check=True)
    print(json.dumps({'exe': str(exe), 'bytes': exe.stat().st_size, **manifest}, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--launcher', type=Path, required=True)
    parser.add_argument('--content-config', type=Path, required=True)
    parser.add_argument('--output', type=Path, default=ROOT / 'dist/windows')
    args = parser.parse_args()
    build(args.launcher.resolve(), args.content_config.resolve(), args.output.resolve())
