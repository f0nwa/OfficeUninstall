"""Run only the script's functions against temporary files and synthetic Keychain metadata."""
import os
import re
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = (Path(__file__).resolve().parents[1] / 'office_uninstaller.sh').read_text()
# Never execute the privilege escalation, user detection or uninstaller entry point.
FUNCTIONS = (SOURCE[:SOURCE.index('# ---------------------------------------------------------------- root / user')]
             + SOURCE[SOURCE.index('# ---------------------------------------------------------------- question helper'):
                      SOURCE.index('# ---------------------------------------------------------------- main')])
STUBS = r'''
defaults() { return 1; }
sudo() { exit 99; }
security() { exit 99; }
pgrep() { return 1; }
pkgutil() { return 1; }
launchctl() { return 1; }
pkill() { return 1; }
chown() { :; }
sleep() { :; }
can_read_tcc() { return 0; }
stop_defender() { exit 98; }
systemextensionsctl() { return 1; }
# Simulate removal by moving a fixture into a quarantine inside this test.
rm() {
    case "$2" in "$ROOT"/*) ;; *) exit 98 ;; esac
    mv "$2" "$(mktemp -d "$ROOT/trash.XXXXXXXX")/"
}
ask() {
    printf "%s %s [%s]\n" "$1" "$3" "$2"
    IFS= read -r reply <&3 && [ "$reply" = y ]
}
as_user() {
    if [ "$1" = sh ]; then "$@"; return; fi
    [ "$1" = security ] || return 99
    shift
    if [ "$1" = dump-keychain ]; then
        cat "$ROOT/dump"
        [ ! -f "$ROOT/locked" ]
    else
        printf '<%s>' "$@" >> "$ROOT/calls"
        printf '\n' >> "$ROOT/calls"
        if [ -f "$ROOT/after" ]; then cp "$ROOT/after" "$ROOT/dump"; fi
        if [ -f "$ROOT/last" ]; then mv "$ROOT/last" "$ROOT/after"; fi
    fi
}
LANG_UI=en
exec 3<&0
'''

CHAIN = '/Users/test/Library/Keychains/login test.keychain-db'
CACHE = 'Microsoft Office Identities Cache 3'


def item(account, service=None, label='Other', chain=CHAIN, tag='0x00000007', kind='genp'):
    value = '<NULL>' if service is None else f'"{service}"'
    field = 'srvr' if kind == 'inet' else 'svce'
    return f'''keychain: "{chain}"
version: 512
class: "{kind}"
attributes:
    {tag}<blob>="{label}"
    "acct"<blob>="{account}"
    "gena"<blob>="private-token"
    "{field}"<blob>={value}
'''


class Office(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.store = self.root / 'Library/Microsoft/Office/Licenses'
        self.vault = self.root / 'private/var/root'
        self.vault.mkdir(parents=True)
        self.vault.chmod(0o700)
        self.calls = self.root / 'calls'
        self.calls.touch()
        (self.root / 'dump').touch()

    def run_sh(self, body, answers='', setup='', status=0):
        # Map the fixed production roots in the test copy only. No override via sudo/env.
        code = FUNCTIONS.replace('< /dev/tty', '<&3').replace('/private/var/root', str(self.vault))
        code = re.sub(r'(?<=[ ="\n])/(Library|Applications|private/var/db|usr/local)/',
                      lambda match: str(self.root) + match.group(), code)
        script = 'defaults() { return 1; }\nUSER_HOME="$ROOT/home"\n' + code + STUBS + setup + '\n' + body
        result = subprocess.run([os.getenv('TEST_SH', '/bin/sh'), '-c', script], cwd=self.root,
                                env=dict(ROOT=str(self.root), TMPDIR=str(self.root), PATH='/usr/bin:/bin'),
                                input=answers, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, status, result.stderr + result.stdout)
        self.assertEqual(result.stderr, '')
        return result.stdout

    def license(self, version='5'):
        path = self.store / version / 'Perpetual' / 'sample'
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('old')
        path.chmod(0o640)
        return path

    def test_scan_counts_files_across_versions_and_decline_keeps_them(self):
        old = self.license()
        new = self.license('12')
        (new.parent / '.hidden').touch()
        out = self.run_sh('license_scan; echo "count=$PERPETUAL_COUNT"; isolate_licenses', 'n\n')
        self.assertIn('count=3', out)
        self.assertIn('all users', out)
        self.assertIn('[n]', out)
        self.assertTrue(old.exists() and new.exists())
        self.assertFalse(list(self.vault.iterdir()))

    def test_isolate_repeat_and_restore_never_overwrites(self):
        old = self.license()
        other = self.license('7')
        before = other.stat()
        out = self.run_sh('license_scan; isolate_licenses; license_scan; isolate_licenses', 'y\ny\n')
        backup, = self.vault.iterdir()
        self.assertIn(str(backup), out)
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        self.assertFalse(old.exists() or other.exists())
        self.license().write_text('new')
        out = self.run_sh(f'restore_licenses "{backup}" || echo conflict', 'y\n')
        self.assertIn('conflict', out)
        self.assertEqual(old.read_text(), 'new')
        self.assertEqual(other.read_text(), 'old')
        self.assertEqual(before.st_ino, other.stat().st_ino)
        self.assertEqual(before.st_mode, other.stat().st_mode)
        self.assertEqual(before.st_uid, other.stat().st_uid)
        self.assertEqual(len(list(backup.rglob('sample'))), 1)

    def test_backup_error_or_running_office_leaves_original(self):
        old = self.license()
        for setup in ['mktemp() { return 1; }', 'mv() { return 1; }', 'pgrep() { return 0; }']:
            out = self.run_sh('license_scan; isolate_licenses || echo stopped', 'y\n', setup)
            self.assertIn('stopped', out)
            self.assertEqual(old.read_text(), 'old')

    def test_links_inside_or_above_license_are_skipped(self):
        old = self.license()
        (old.parent / 'link').symlink_to(self.root)
        (self.store / '6').symlink_to(self.store / '5')
        self.run_sh('license_scan; isolate_licenses', 'y\n')
        self.assertTrue(old.exists())
        (old.parent / 'link').unlink()
        self.store.rename(self.root / 'elsewhere')
        self.store.symlink_to(self.root / 'elsewhere')
        self.run_sh('license_scan; isolate_licenses', 'y\n')
        self.assertTrue(old.exists())
        self.assertFalse(list(self.vault.iterdir()))

    def keychain(self, records, answers='y\n' * 10, after=''):
        (self.root / 'dump').write_text(records)
        (self.root / 'after').write_text(after)
        output = self.run_sh('keychain_scan; echo "count=$KC_COUNT"; keychain_cleanup', answers)
        self.assertNotIn('private-token', output)
        self.assertNotIn('@example.com', output)
        return output

    def test_identity_without_service_only_uses_unique_exact_account(self):
        for name in [f'Microsoft Office Identities {field} {version}'
                     for field in ('Cache', 'Settings') for version in (2, 3)]:
            self.calls.write_text('')
            out = self.keychain(item(name) + item('office@example.com') + item(name + ' extra'))
            self.assertIn('count=1', out)
            self.assertEqual(self.calls.read_text(), f'<delete-generic-password><-a><{name}><{CHAIN}>\n')

    def test_ambiguous_entries_including_non_candidates_are_skipped(self):
        data = (item(CACHE) + item(CACHE, 'unrelated') + item('same', 'OneAuthAccount') * 2
                + item('z', label='Microsoft') + item('', 'OneAuthAccount'))
        self.keychain(data)
        self.assertEqual(self.calls.read_text(), '')

    def test_original_keychain_and_selected_oneauth_only(self):
        data = item('id1', 'OneAuthAccount') + item('id2', 'OneAuthAccount', chain='/other chain')
        self.keychain(data, 'n\ny\n', after=item('id1', 'OneAuthAccount'))
        self.assertEqual(self.calls.read_text(),
                         '<delete-generic-password><-s><OneAuthAccount><-a><id2></other chain>\n')

    def test_both_label_formats_and_internet_server(self):
        data = item('user', 'host.test', 'Microsoft', kind='inet') + item('a', 's', 'Office', tag='"labl"')
        out = self.keychain(data, 'y\nn\n')
        self.assertIn('count=2', out)
        self.assertEqual(self.calls.read_text(), f'<delete-internet-password><-s><host.test><-a><user><{CHAIN}>\n')

    def test_delete_success_is_verified_and_refused_entries_are_counted(self):
        data = item(CACHE) + item('two', 'OneAuthAccount')
        out = self.keychain(data, 'y\nn\n', after=data)
        self.assertIn('Deleted: 0', out)
        self.assertIn('Skipped: 1', out)
        self.assertIn('Remaining: 2', out)

    def test_stale_selection_or_duplicate_after_prompt_is_skipped(self):
        (self.root / 'dump').write_text(item(CACHE))
        (self.root / 'more').write_text(item(CACHE, 'another service'))
        self.run_sh('keychain_scan; cat "$ROOT/more" >> "$ROOT/dump"; keychain_cleanup', 'y\n')
        self.assertEqual(self.calls.read_text(), '')

    def test_malformed_records_do_not_widen_selector(self):
        self.keychain(item('id|more', 'OneAuthAccount') + item(CACHE, chain='') +
                      item(CACHE, chain='/alt').replace('<NULL>', '0xABCD'))
        self.assertEqual(self.calls.read_text(), '')

    def test_license_mode_preserves_other_components_and_restores_plist(self):
        file = self.license()
        plist = self.root / 'Library/Preferences/com.microsoft.office.licensingV2.plist'
        plist.parent.mkdir()
        plist.write_text('plist')
        guard = 'keychain_scan() { exit 95; }; remove_all() { exit 96; }; stop_services() { exit 97; }'
        self.run_sh('run_mode --reset-licenses', 'n\n', guard)
        self.assertTrue(file.exists() and plist.exists())
        self.run_sh('run_mode --reset-licenses', 'y\n', guard)
        self.assertFalse(file.exists() or plist.exists())
        backup, = self.vault.iterdir()
        self.run_sh(f'run_mode --restore-licenses "{backup}"', 'y\n', guard)
        self.assertEqual(file.read_text(), 'old')
        self.assertEqual(plist.read_text(), 'plist')

    def test_scan_no_prompt_includes_helpers_receipt_and_widget_candidates(self):
        old = self.license('11')
        for path in ['LaunchDaemons/com.microsoft.office.licensingV3.helper.plist',
                     'PrivilegedHelperTools/com.microsoft.office.licensingV3.helper',
                     'home/Library/Containers/com.microsoft.Outlook.WidgetExtension',
                     'home/Library/Containers/com.microsoft.Edge.Widget']:
            file = (self.root if path.startswith('home') else self.root / 'Library') / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.touch()
        (self.root / 'dump').write_text(item(CACHE))
        out = self.run_sh('run_mode --scan', setup='''
ask() { exit 92; }
pgrep() { return 0; }
rm() { exit 93; }
pkgutil() { [ "$1" = --pkg-info ] && [ "$2" = com.microsoft.pkg.licensing.v3 ]; }
''')
        for label in ['Perpetual: 1', 'Licensing V3: 3/3', 'Widget containers: 1', 'Keychain entries: 1']:
            self.assertIn(label, out)
        self.assertTrue(old.exists())
        self.assertFalse(list(self.vault.iterdir()))
        self.assertEqual(self.calls.read_text(), '')

    def test_auth_isolates_only_the_confirmed_id_and_known_suffixes(self):
        blob = self.root / 'home/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth/BlobStore'
        blob.mkdir(parents=True)
        suffixes = ['avatar_metadata', 'substrate_profile', 'substrate_profile_metadata']
        for key in ['first', 'second']:
            for suffix in suffixes + ['other']:
                (blob / f'{key}_{suffix}').write_text(key)
        (self.root / 'dump').write_text(item('first', 'OneAuthAccount') + item('second', 'OneAuthAccount'))
        (self.root / 'after').write_text(item('second', 'OneAuthAccount'))
        out = self.run_sh('run_mode --reset-auth', 'y\ny\ny\nn\n',
                          'license_scan() { exit 95; }; remove_all() { exit 96; }')
        self.assertIn('other apps', out)
        self.assertEqual(len(self.calls.read_text().splitlines()), 1)
        for suffix in suffixes:
            self.assertFalse((blob / f'first_{suffix}').exists())
            self.assertEqual((blob / f'second_{suffix}').read_text(), 'second')
            saved, = (self.root / 'home').rglob('first_' + suffix)
            self.assertEqual(saved.read_text(), 'first')
        self.assertTrue((blob / 'first_other').exists())

    def test_oneauth_rejects_links_and_traversal(self):
        folder = self.root / 'home/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth'
        folder.mkdir(parents=True)
        (folder / 'BlobStore').symlink_to(self.root)
        outside = self.root / 'id_substrate_profile'
        outside.touch()
        self.run_sh('oneauth_files id || :; oneauth_files ../id || :', 'y\ny\n')
        self.assertTrue(outside.exists())

    def test_license_plist_is_excluded_from_bulk_deletion(self):
        self.run_sh('delete "$LICENSE_PREFS/com.microsoft.office.licensingV2.plist"; :',
                    setup='DO_SYSTEM=1; rm() { echo attempted >> "$ROOT/calls"; }\n'
                          'mkdir -p "$ROOT/Library/Preferences"; touch "$ROOT/Library/Preferences/com.microsoft.office.licensingV2.plist"')
        self.assertEqual(self.calls.read_text(), '')

    def test_backup_failure_on_later_version_restores_first(self):
        old = self.license()
        other = self.license('8')
        self.run_sh('license_scan; isolate_licenses || echo failed', 'y\n', '''
mv() {
    case "$2" in */8/Perpetual) return 1 ;; esac
    command mv "$@"
}
''')
        self.assertTrue(old.exists() and other.exists())

    def test_replacement_while_waiting_for_confirmation_is_preserved(self):
        old = self.license()
        self.run_sh('''license_scan
            mv "$LICENSE_STORE/5/Perpetual" "$ROOT/elsewhere"
            mkdir "$LICENSE_STORE/5/Perpetual"
            echo new > "$LICENSE_STORE/5/Perpetual/sample"
            isolate_licenses || echo failed''', 'y\n')
        self.assertTrue(old.exists())
        self.assertEqual(old.read_text().strip(), 'new')

    def test_restore_rejects_symlink_and_untrusted_backup(self):
        old = self.license()
        self.run_sh('license_scan; isolate_licenses', 'y\n')
        backup, = self.vault.iterdir()
        link = self.vault / 'OfficeUninstall-Licenses.12345678'
        link.symlink_to(backup)
        self.run_sh(f'restore_licenses "{link}" || :', 'y\n')
        self.assertFalse(old.exists())
        backup.chmod(0o755)
        self.run_sh(f'restore_licenses "{backup}" || :', 'y\n')
        self.assertFalse(old.exists())

    def test_numeric_label_with_space_and_no_token_in_prompt(self):
        data = item('account@example.com', 'private-token', 'Microsoft', tag='0x00000007 ')
        out = self.keychain(data, 'n\n')
        self.assertIn('count=1', out)
        self.assertEqual(self.calls.read_text(), '')

    def test_duplicate_attributes_are_unsafe(self):
        data = item('id1', 'OneAuthAccount').replace('    "gena"', '    "acct"<blob>="id2"\n    "gena"')
        self.keychain(data)
        self.assertEqual(self.calls.read_text(), '')

    def test_separate_source_keychains_and_safe_prompt(self):
        original = item('user@example.com', 'Office-secret-token')
        out = self.keychain(original + item('user@example.com', 'Office-secret-token', chain='/second'),
                            'n\ny\n', after=original)
        self.assertNotIn('secret-token', out)
        self.assertEqual(self.calls.read_text(),
                         '<delete-generic-password><-s><Office-secret-token><-a><user@example.com></second>\n')

    def test_full_scan_protects_adobe_addins_and_finds_v3(self):
        # Exercise the real inventory, intercept every delete call before any filesystem writes.
        setup = '''
delete() { printf '%s\\n' "$1" >> "$ROOT/targets"; }
remove_dock_icons() { :; }
forget_receipts() { :; }
'''
        self.license()
        out = self.run_sh('MODE=scan; remove_all; echo "files=$PERPETUAL_COUNT"', setup=setup)
        self.assertIn('files=1', out)
        targets = (self.root / 'targets').read_text().splitlines()
        addon = self.root / 'Library/Application Support/Microsoft/Office365/Adobe.bundle'
        self.assertTrue(all(Path(path) not in addon.parents for path in targets))
        self.assertFalse(any('Application Support/Microsoft/Office365' in path for path in targets))
        self.assertTrue(any('licensingV3.helper' in path for path in targets))

    def test_locked_auth_reports_failure_without_prompt(self):
        (self.root / 'locked').touch()
        (self.root / 'dump').write_text(item(CACHE))
        out = self.run_sh('run_mode --reset-auth', setup='ask() { exit 92; }', status=1)
        self.assertIn('Keychain unavailable', out)
        self.assertEqual(self.calls.read_text(), '')

    def test_auth_reports_nonzero_when_entry_reappears(self):
        (self.root / 'dump').write_text(item(CACHE))
        out = self.run_sh('run_mode --reset-auth', 'y\ny\n', status=1)
        self.assertIn('Deleted: 0', out)
        self.assertIn('Remaining: 1', out)

    def test_auth_decline_does_not_touch_keychain_or_oneauth(self):
        (self.root / 'dump').write_text(item('first', 'OneAuthAccount'))
        self.run_sh('run_mode --reset-auth', 'n\n', 'oneauth_files() { exit 91; }')
        self.assertEqual(self.calls.read_text(), '')

    def test_oneauth_file_move_requires_separate_approval(self):
        blob = self.root / 'home/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth/BlobStore'
        blob.mkdir(parents=True)
        sample = blob / 'first_avatar_metadata'
        sample.touch()
        (self.root / 'dump').write_text(item('first', 'OneAuthAccount'))
        (self.root / 'after').touch()
        self.run_sh('run_mode --reset-auth', 'y\ny\nn\n')
        self.assertTrue(sample.exists())
        self.assertFalse(list((self.root / 'home').glob('OfficeUninstall-OneAuth.*')))

    def test_missing_licenses_no_prompt_or_backup(self):
        out = self.run_sh('run_mode --reset-licenses', setup='ask() { exit 92; }')
        self.assertIn('Perpetual: 0', out)
        self.assertFalse(list(self.vault.iterdir()))

    def test_unsafe_store_reported_as_incomplete_scan(self):
        self.store.parent.mkdir(parents=True)
        self.store.symlink_to(self.root)
        (self.root / 'dump').touch()
        out = self.run_sh('run_mode --scan', status=1)
        self.assertIn('unsafe or unreadable', out)

    def test_menu_default_stop_invalid_retries_and_selective_returns(self):
        out = self.run_sh('run_mode; echo selective', 'invalid\n\n')
        self.assertIn('1. Diagnostics', out)
        self.assertIn('6. Restore', out)
        self.assertNotIn('selective', out)
        self.assertIn('No traces of Microsoft Office', self.run_sh('run_mode', '5\n0\n'))
        self.assertNotIn('selective', self.run_sh('run_mode; echo selective', '0\n'))

    def test_menu_repeats_scan_on_enter_and_exits_on_zero(self):
        self.license()
        out = self.run_sh('run_mode', '1\n\n1\n0\n')
        self.assertEqual(out.count('Choose a scenario'), 2)
        self.assertEqual(out.count('Return to the menu?'), 2)
        self.assertEqual(out.count('Perpetual: 1'), 2)
        self.assertFalse(list(self.vault.iterdir()))

    def test_menu_russian_return_and_exit(self):
        out = self.run_sh('run_mode', '1\nд\n6\nн\n', setup='LANG_UI=ru')
        self.assertEqual(out.count('Выберите сценарий'), 2)
        self.assertEqual(out.count('Вернуться в меню?'), 2)
        self.assertIn('Резервных копий лицензий нет', out)

    def test_menu_after_cancel_restores_manual_license_confirmation(self):
        old = self.license()
        out = self.run_sh('run_mode', '2\nn\ny\n5\nn\n0\n')
        self.assertIn('Apply these changes?', out)
        self.assertIn('Move Office licenses to a private backup?', out)
        self.assertTrue(old.exists())
        self.assertFalse(list(self.vault.iterdir()))

    def test_menu_can_retry_after_error_or_exit_with_failure_status(self):
        self.license()
        out = self.run_sh('run_mode', '2\ny\n\n1\n0\n', setup='pgrep() { return 0; }')
        self.assertIn('quit Office', out)
        self.assertEqual(out.count('Choose a scenario'), 2)
        self.assertIn('Check result', out)
        (self.root / 'locked').touch()
        out = self.run_sh('run_mode', '1\n0\n', status=1)
        self.assertIn('Return to the menu?', out)

    def test_direct_scan_never_offers_menu(self):
        out = self.run_sh('run_mode --scan', '\n1\n0\n')
        self.assertIn('Check result', out)
        self.assertNotIn('Return to the menu?', out)
        self.assertNotIn('Choose a scenario', out)

    def test_menu_scan_does_not_start_uninstall(self):
        self.license()
        out = self.run_sh('run_mode; echo unexpected', '1\n')
        self.assertIn('Perpetual: 1', out)
        self.assertNotIn('unexpected', out)
        self.assertNotIn('[n]', out)

    def test_menu_restore_lists_only_real_backups_and_restores_selected(self):
        old = self.license()
        self.run_sh('license_scan; isolate_licenses', 'y\n')
        folder, = self.vault.iterdir()
        (self.vault / 'OfficeUninstall-Licenses.abcdefgh').symlink_to(folder)
        out = self.run_sh('run_mode', '6\n1\ny\n')
        self.assertIn(str(folder), out)
        self.assertNotIn('abcdefgh', out)
        self.assertEqual(old.read_text(), 'old')

    def test_reset_uses_one_confirmation_only_on_known_identities_and_oneauth(self):
        old = self.license()
        blob = self.root / 'home/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth/BlobStore'
        blob.mkdir(parents=True)
        file = blob / 'first_avatar_metadata'
        file.touch()
        keep = (item('a', 'Office mailbox', kind='inet') + item('user', 'Microsoft') +
                item('b', 'ADAL') + item('c', 'OneDrive') + item('d', 'MSAL'))
        (self.root / 'dump').write_text(item(CACHE) + item('first', 'OneAuthAccount') + keep)
        (self.root / 'after').write_text(item('first', 'OneAuthAccount') + keep)
        (self.root / 'last').write_text(keep)
        out = self.run_sh('run_mode', '2\ny\n', '''
remove_all() { exit 98; }
stop_services() { exit 98; }
do_backup() { exit 98; }
''')
        self.assertEqual(out.count('[n]'), 1)
        self.assertIn('all users', out)
        self.assertIn('other apps', out)
        self.assertIn('OneAuth', out)
        self.assertIn('Deleted: 2', out)
        self.assertIn('Remaining: 0', out)
        self.assertIn('Perpetual: 0', out)
        self.assertEqual(len(self.calls.read_text().splitlines()), 2)
        self.assertFalse(old.exists() or file.exists())
        self.assertEqual((self.root / 'dump').read_text(), keep)

    def test_cancel_combined_reset_keeps_everything(self):
        old = self.license()
        (self.root / 'dump').write_text(item(CACHE))
        out = self.run_sh('run_mode --reset', 'n\n')
        self.assertEqual(out.count('[n]'), 1)
        self.assertTrue(old.exists())
        self.assertFalse(list(self.vault.iterdir()))
        self.assertEqual(self.calls.read_text(), '')

    def test_locked_keychain_blocks_combined_reset(self):
        old = self.license()
        (self.root / 'locked').touch()
        out = self.run_sh('run_mode --reset', 'y\n', status=1)
        self.assertIn('Keychain unavailable', out)
        self.assertTrue(old.exists())

    def test_ambiguous_or_returned_account_prevents_success_report(self):
        (self.root / 'dump').write_text(item(CACHE) * 2)
        out = self.run_sh('run_mode --reset', 'y\n', status=1)
        self.assertIn('Remaining: 2', out)
        self.assertEqual(self.calls.read_text(), '')
        (self.root / 'dump').write_text(item(CACHE))
        out = self.run_sh('run_mode --reset', 'y\n', status=1)
        self.assertIn('Remaining: 1', out)

    def mail_and_apps(self):
        mail = self.root / 'home/Library/Group Containers/UBF8T346G9.Office/data'
        mail.parent.mkdir(parents=True)
        mail.write_text('local archive')
        (self.root / 'home/Desktop').mkdir()
        apps = self.root / 'Applications'
        apps.mkdir()
        for name in ['Microsoft Word.app', 'OneDrive.app', 'Microsoft Defender.app']:
            (apps / name).mkdir()
        return mail, apps

    def test_keep_mail_compares_backup_and_preserves_optional_apps(self):
        mail, apps = self.mail_and_apps()
        out = self.run_sh('run_mode', '3\ny\n')
        self.assertEqual(out.count('[n]'), 1)
        saved, = (self.root / 'home/Desktop').glob('OfficeUninstall-backup-*/UBF8T346G9.Office/data')
        self.assertEqual(saved.read_text(), 'local archive')
        self.assertFalse(mail.exists() or (apps / 'Microsoft Word.app').exists())
        self.assertTrue((apps / 'OneDrive.app').exists())
        self.assertTrue((apps / 'Microsoft Defender.app').exists())
        self.assertIn('System components found: 0', out)

    def test_incomplete_copy_stops_before_license_keychain_or_app_removal(self):
        mail, apps = self.mail_and_apps()
        old = self.license()
        (self.root / 'dump').write_text(item(CACHE))
        for i, bad_copy in enumerate(['return 1', 'mkdir -p "$2"; echo corrupt > "$2/data"']):
            out = self.run_sh('run_mode --keep-mail', 'y\n',
                              f'date() {{ echo test-{i}; }}; ditto() {{ {bad_copy}; }}', status=1)
            self.assertEqual(out.count('[n]'), 1)
            self.assertTrue(mail.exists() and old.exists() and (apps / 'Microsoft Word.app').exists())
            self.assertEqual(self.calls.read_text(), '')

    def test_clean_requires_explicit_confirmation_and_no_mail_backup(self):
        mail, apps = self.mail_and_apps()
        out = self.run_sh('run_mode', '4\n\n')
        self.assertIn('permanently', out)
        self.assertTrue(mail.exists())
        out = self.run_sh('run_mode --clean', 'y\n', 'do_backup() { exit 95; }')
        self.assertEqual(out.count('[n]'), 1)
        self.assertFalse(mail.exists())
        self.assertTrue((apps / 'OneDrive.app').exists())
        self.assertTrue((apps / 'Microsoft Defender.app').exists())

    def test_services_dock_and_receipts_respect_onedrive_choice(self):
        setup = '''
pkgutil() { printf '%s\\n' com.microsoft.pkg.OneDrive com.microsoft.pkg.licensing.v3 com.microsoft.pkg.Edge; }
launchctl() { echo "$@" >> "$ROOT/events"; return 1; }
pkill() { echo "$@" >> "$ROOT/events"; return 1; }
dock_office_icons() { echo "$1|2|OneDrive"; }
'''
        out = self.run_sh('DO_SYSTEM=1; AUTOMATIC=1; MODE=scan; remove_dock_icons; echo "system=$FOUND_SYSTEM"; office_pkgs; stop_services',
                          setup=setup)
        self.assertIn('system=0', out)
        self.assertIn('licensing.v3', out)
        self.assertNotIn('OneDrive', out)
        self.assertNotIn('Edge', out)
        self.assertNotIn('onedrive', (self.root / 'events').read_text().lower())

    def test_reset_includes_exact_identity_services_and_skips_other_microsoft_passwords(self):
        other = item('a', 'Microsoft account') + item('x', 'Office 365', kind='inet')
        (self.root / 'dump').write_text(item('work', CACHE) + other)
        (self.root / 'after').write_text(other)
        out = self.run_sh('run_mode --reset', 'y\n')
        self.assertIn('Office Identities: 1', out)
        self.assertEqual(self.calls.read_text(), f'<delete-generic-password><-s><{CACHE}><-a><work><{CHAIN}>\n')

    def test_auto_verifies_recreated_oneauth_files_after_keychain_removal(self):
        folder = self.root / 'home/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth/BlobStore'
        folder.mkdir(parents=True)
        (folder / 'id_avatar_metadata').touch()
        (self.root / 'dump').write_text(item('id', 'OneAuthAccount'))
        (self.root / 'after').touch()
        out = self.run_sh('run_mode --reset', 'y\n', '''
sh() { command sh "$@" && touch "$blob/id_avatar_metadata"; }
''', status=1)
        self.assertIn('Matching OneAuth files: 1', out)
        self.assertIn('Cleanup incomplete', out)
        self.assertNotIn('VL Serializer', out)

    def test_keep_mail_skips_unbacked_new_outlook_folder(self):
        self.mail_and_apps()
        late = self.root / 'home/Library/Containers/com.microsoft.Outlook/new'
        out = self.run_sh('run_mode --keep-mail', 'y\n', '''
stop_services() {
    mkdir -p "$USER_HOME/Library/Containers/com.microsoft.Outlook"
    echo new > "$USER_HOME/Library/Containers/com.microsoft.Outlook/new"
}
''', status=1)
        self.assertTrue(late.exists())
        self.assertIn('Cleanup incomplete', out)

    def test_automatic_modes_stop_on_missing_access_or_open_office(self):
        mail, apps = self.mail_and_apps()
        for setup in ['can_read_tcc() { return 1; }', 'pgrep() { return 0; }']:
            self.run_sh('run_mode --clean', 'y\n', setup, status=1)
            self.assertTrue(mail.exists() and (apps / 'Microsoft Word.app').exists())

    def test_only_onedrive_selected_keeps_office_and_defender(self):
        mail, apps = self.mail_and_apps()
        self.run_sh('DO_ONEDRIVE=1; remove_all')
        self.assertFalse((apps / 'OneDrive.app').exists())
        self.assertTrue(mail.exists() and (apps / 'Microsoft Word.app').exists())
        self.assertTrue((apps / 'Microsoft Defender.app').exists())

    def test_locked_or_incomplete_dump_never_deletes(self):
        (self.root / 'locked').touch()
        out = self.keychain(item(CACHE))
        self.assertEqual(self.calls.read_text(), '')
        self.assertIn('count=0', out)


if __name__ == '__main__':
    unittest.main()
