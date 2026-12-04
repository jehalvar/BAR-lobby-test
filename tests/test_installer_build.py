"""Verify staging cannot accidentally ship the packager's account/game data."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('build_windows', Path(__file__).resolve().parents[1] / 'tools/build_windows.py')
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class StagingTests(unittest.TestCase):
    def test_application_files_only(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            install, output = root / 'BAR', root / 'stage'
            expected = ('Beyond-All-Reason.exe', 'runtime.dll', 'resources/app.asar', 'bin/pr-downloader.exe',
                        'locales/en-US.pak', 'LICENSE.electron.txt', 'resources/app.asar.unpacked/dep/LICENSE')
            excluded = ('data/LuaMenu/Config/IGL_data.lua', 'data/diagnostics/private.jsonl', 'data/maps/map.sd7',
                        'files/chobby_config.json', 'Uninstall Beyond-All-Reason.exe', 'account.json',
                        'resources/app-update.yml', 'resources/elevate.exe')
            for name in expected + excluded:
                path = install / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(name)
            inventory = builder.stage_helper(install, output)
            self.assertEqual({entry['path'] for entry in inventory}, set(expected))
            for entry in inventory:
                self.assertEqual(entry['sha256'], builder.sha256_file(output / 'support' / entry['path']))
            for name in excluded:
                self.assertFalse((output / 'support' / name).exists(), name)


if __name__ == '__main__':
    unittest.main()
