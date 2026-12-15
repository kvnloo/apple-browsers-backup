#!/usr/bin/env python3

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).parents[1] / 'verify_string_extraction.py'
SOURCE = 'iOS/DuckDuckGo/UserText.swift'
CATALOG = 'iOS/DuckDuckGo/Localizable.xcstrings'
WIDGET_CATALOG = 'iOS/Widgets/Localizable.xcstrings'
SYNC_CATALOG = 'iOS/LocalPackages/SyncUI-iOS/Sources/SyncUI-iOS/Resources/Localizable.xcstrings'


def swift(*calls):
    return ''.join(f'let s{index} = {call}\n' for index, call in enumerate(calls))


def localized(key, value=None):
    value_argument = f', value: "{value}"' if value is not None else ''
    return f'NSLocalizedString("{key}"{value_argument}, comment: "A comment (with parentheses)")'


def catalog(values):
    return json.dumps({'sourceLanguage': 'en', 'version': '1.0', 'strings': {
        key: {'localizations': {'en': {'stringUnit': {'state': 'translated', 'value': value}}}}
        for key, value in values.items()}})


def plural_catalog(values, key, english, specifier):
    data = json.loads(catalog(values))
    data['strings'][key] = {'localizations': {'en': {
        'stringUnit': {'state': 'translated', 'value': english},
        'substitutions': {'popups': {'argNum': 1, 'formatSpecifier': specifier, 'variations': {'plural': {
            'one': {'stringUnit': {'state': 'translated', 'value': '%arg pop-up'}},
            'other': {'stringUnit': {'state': 'translated', 'value': '%arg pop-ups'}}}}}}}}}
    return json.dumps(data)


class VerifyStringExtractionTests(unittest.TestCase):

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name)
        self.git('init', '-q')
        self.git('config', 'user.name', 'Test')
        self.git('config', 'user.email', 'test@example.com')

    def git(self, *args):
        subprocess.run(['git', *args], cwd=self.repo, check=True, capture_output=True)

    def write(self, path, content):
        file = self.repo / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(content, encoding='utf-8')

    def commit_base(self, files):
        for path, content in files.items():
            self.write(path, content)
        self.git('add', '.')
        self.git('commit', '-q', '-m', 'Base')
        self.git('update-ref', 'refs/remotes/origin/main', 'HEAD')

    def check(self):
        environment = {key: value for key, value in os.environ.items() if key != 'GITHUB_BASE_REF'}
        return subprocess.run([sys.executable, str(SCRIPT_PATH), '--platform', 'iOS'],
                              cwd=self.repo, capture_output=True, text=True, check=False, env=environment)

    def testWhenTheCodeChangesEnglishThatTheCatalogKeepsThenTheCheckFails(self):
        self.commit_base({SOURCE: swift(localized('a', 'Old A'), localized('b', 'Old B')),
                          CATALOG: catalog({'a': 'Old A', 'b': 'Old B'})})
        self.write(SOURCE, swift(localized('a', 'New A'), localized('b', 'New B')))
        self.write(CATALOG, catalog({'a': 'New A', 'b': 'Old B'}))

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn('Key: b', result.stdout)
        self.assertNotIn('Key: a', result.stdout)

    def testWhenTheCatalogHasTheCodesEnglishThenTheCheckPasses(self):
        self.commit_base({SOURCE: swift(localized('a', 'Old')), CATALOG: catalog({'a': 'Old'})})
        self.write(SOURCE, swift(localized('a', 'Tap \\"%@\\" to see %lld tabs')))
        self.write(CATALOG, catalog({'a': 'Tap "%1$@" to see %2$lld tabs'}))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)

    def testWhenANewKeyIsInTheCatalogWithOtherEnglishThenTheCheckFails(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, swift(localized('a', 'A'), localized('b', 'New B')))
        self.write(CATALOG, catalog({'a': 'A', 'b': 'Draft B'}))

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn('Key: b', result.stdout)

    def testWhenANewKeyHasNoEnglishInCodeThenTheNextCallsEnglishIsNotComparedWithIt(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, swift(localized('count'), localized('a', 'New A')))
        self.write(CATALOG, catalog({'a': 'New A', 'count': '%lld items'}))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)

    def testWhenAMultilineValueMatchesTheCatalogThenTheCheckPasses(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, 'let s = NSLocalizedString("b", value: """\n'
                           '        Ready to "browse"?\n'
                           '\n'
                           '        Visit duckduckgo.com \\\n'
                           '        today.\n'
                           '        """, comment: "Share sheet")\n')
        self.write(CATALOG, catalog({'a': 'A', 'b': 'Ready to "browse"?\n\nVisit duckduckgo.com today.'}))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)

    def testWhenAMultilineValueChangesButTheCatalogDoesNotThenTheCheckFails(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, 'let s = NSLocalizedString("b", value: """\n    New text\n    """, comment: "c")\n')
        self.write(CATALOG, catalog({'a': 'A', 'b': 'Old text'}))

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn('Key: b', result.stdout)

    def testWhenAPluralCatalogEntryReadsTheCodesArgumentsThenTheCheckPasses(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, swift(localized('a', 'A'), localized('popups', 'Blocked %d pop-ups')))
        self.write(CATALOG, plural_catalog({'a': 'A'}, 'popups', 'Blocked %#@popups@', 'd'))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)

    def testWhenAPluralCatalogEntryReadsOtherArgumentsThenTheCheckFails(self):
        self.commit_base({SOURCE: swift(localized('a', 'A')), CATALOG: catalog({'a': 'A'})})
        self.write(SOURCE, swift(localized('a', 'A'), localized('popups', 'Blocked pop-ups on %@')))
        self.write(CATALOG, plural_catalog({'a': 'A'}, 'popups', 'Blocked %#@popups@', 'd'))

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn('Key: popups', result.stdout)

    def testWhenASharedSourceChangesEnglishThatOnlyOneTargetsCatalogTakesThenTheCheckFails(self):
        self.commit_base({SOURCE: swift(localized('vpn', 'Old')), CATALOG: catalog({'vpn': 'Old'}),
                          WIDGET_CATALOG: catalog({'vpn': 'Old'})})
        self.write(SOURCE, swift(localized('vpn', 'New')))
        self.write(CATALOG, catalog({'vpn': 'New'}))

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn('Key: vpn', result.stdout)

    def testWhenASharedSourceChangesEnglishThatEveryTargetsCatalogTakesThenTheCheckPasses(self):
        self.commit_base({SOURCE: swift(localized('vpn', 'Old')), CATALOG: catalog({'vpn': 'Old'}),
                          WIDGET_CATALOG: catalog({'vpn': 'Old'})})
        self.write(SOURCE, swift(localized('vpn', 'New')))
        self.write(CATALOG, catalog({'vpn': 'New'}))
        self.write(WIDGET_CATALOG, catalog({'vpn': 'New'}))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)

    def testWhenAnotherTargetHasTheKeyWithItsOwnEnglishThenOnlyThisCodesCatalogMustMatch(self):
        self.commit_base({SOURCE: swift(localized('limit', 'Manage')), CATALOG: catalog({'limit': 'Manage'}),
                          SYNC_CATALOG: catalog({'limit': 'Manage passwords…'})})
        self.write(SOURCE, swift(localized('limit', 'Manage Passwords')))
        self.write(CATALOG, catalog({'limit': 'Manage Passwords'}))

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout)


if __name__ == '__main__':
    unittest.main()
