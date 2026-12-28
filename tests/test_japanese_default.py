"""The desktop starts in Japanese, the language can be changed, and Pop is a whole icon set."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ElementTree

from package_tree import PROJECT, tree

SHELL = PROJECT / 'desktop/shell'


class Language(unittest.TestCase):
    def test_a_new_user_starts_in_japanese_with_our_texts(self):
        root = tree()
        self.assertEqual((root / 'etc/skel/.config/omarchy/language').read_text(), 'ja\n')
        # English shell texts are ours alone; a language of upstream's ships as it is.
        self.assertNotIn('upstream.only', (root / 'usr/share/omarchy/default/i18n/en/shell.json').read_text())
        self.assertTrue((root / 'usr/share/omarchy/default/i18n/da/cli.json').is_file())

    def test_our_translations_name_real_texts_and_keep_their_holes(self):
        english = json.loads((SHELL / 'default/i18n/en/shell.json').read_text())
        for key, text in json.loads((SHELL / 'default/i18n/ja/shell.json').read_text()).items():
            self.assertIn(key, english)
            self.assertEqual(set(re.findall(r'%\d', str(text))), set(re.findall(r'%\d', str(english[key]))), key)

    def test_the_language_can_be_changed(self):
        with tempfile.TemporaryDirectory() as tmp:
            def language(*args, status=0):
                ran = subprocess.run([SHELL / 'bin/omarchy-language', *args], capture_output=True, text=True, timeout=20,
                                     env={**os.environ, 'OMARCHY_PATH': str(SHELL), 'OMARCHY_LANGUAGE_FILE': f'{tmp}/omarchy/language'})
                self.assertEqual(ran.returncode, status, ran.stderr)
                return ran.stdout
            self.assertEqual(language(), 'en\n')
            language('ja')
            self.assertEqual(language(), 'ja\n')
            language('../../x', status=1)
            self.assertEqual(language(), 'ja\n')
            self.assertIn('日本語\tja\t', language('list'))


class Pop(unittest.TestCase):
    def test_every_app_of_papercraft_has_a_tile(self):
        icons = tree() / 'usr/share/omarchy/icons'
        names = lambda name: {file.name.removesuffix('.tpl') for file in (icons / name).glob('*.svg*')}
        self.assertLessEqual(names('papercraft'), names('pop'))
        for file in (icons / 'pop').glob('*.svg*'):
            # Qt draws neither filters nor an <svg> in an <svg>.
            root = ElementTree.fromstring(re.sub(r'\{\{ \w+ \}\}', '#000000', file.read_text()))
            tags = [element.tag.rsplit('}', 1)[-1] for element in root.iter()]
            self.assertEqual(tags.count('svg'), 1, file.name)
            self.assertNotIn('filter', tags, file.name)

    def test_the_drawings_are_the_generators(self):
        files = lambda: {file.name: file.read_bytes() for file in (PROJECT / 'desktop/icons/pop').iterdir()}
        with tempfile.TemporaryDirectory() as tmp:
            text = (PROJECT / 'desktop/generate-pop-icons.py').read_text().replace("Path(__file__).with_name('icons')", f'Path({tmp!r})')
            exec(compile(text, 'generate-pop-icons.py', 'exec'), {'__name__': '__main__', '__file__': tmp})
            self.assertEqual({file.name: file.read_bytes() for file in (Path(tmp) / 'pop').iterdir()}, files())


if __name__ == '__main__':
    unittest.main()
