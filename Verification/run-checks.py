#!/usr/bin/env python3
"""Run non-destructive pane, uninstall-command, and Installer regression checks."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET


def run(*arguments, **kwargs):
    return subprocess.run([str(item) for item in arguments], check=True, **kwargs)


def digest(path):
    checksum = hashlib.sha256()
    with path.open('rb') as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b''):
            checksum.update(chunk)
    return checksum.digest()


def verify_matching_payload(source, payload):
    info = Path('Contents/Info.plist')
    if digest(source / info) != digest(payload / info):
        raise ValueError('Installer payload Info.plist differs from the tested pane')
    with (source / info).open('rb') as file:
        executable = plistlib.load(file).get('CFBundleExecutable')
    if not isinstance(executable, str) or not executable or executable in ('.', '..') or '/' in executable:
        raise ValueError('Invalid preference-pane executable name')
    binary = Path('Contents/MacOS') / executable
    if digest(source / binary) != digest(payload / binary):
        raise ValueError('Installer payload executable differs from the tested pane')
    return binary


def bundle_manifest(root):
    manifest = {}
    for path in root.rglob('*'):
        relative = path.relative_to(root).as_posix()
        if path.is_symlink():
            manifest[relative] = ('link', str(path.readlink()))
        elif path.is_file():
            manifest[relative] = ('file', digest(path))
        elif path.is_dir():
            manifest[relative] = ('directory',)
        else:
            raise ValueError(f'Unsupported bundle entry: {relative}')
    return manifest


def verify_matching_resources(source, payload):
    if bundle_manifest(source) != bundle_manifest(payload):
        raise ValueError('Installer bundle resources differ from the tested pane')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('preference_pane', type=Path)
    parser.add_argument('installer_package', type=Path)
    args = parser.parse_args()
    project = Path(__file__).resolve().parent.parent
    for option in ('--application-identity', '--installer-identity'):
        result = subprocess.run(['/usr/bin/python3', str(project / 'Packaging/build-installer.py'),
                                 str(args.preference_pane), option, 'Invalid test identity'],
                                capture_output=True, text=True)
        assert result.returncode == 2 and 'requires both' in result.stderr
    with tempfile.TemporaryDirectory(prefix='program-features-regression-') as temporary:
        work = Path(temporary)
        # Output validation must run before signature/build tools and preserve input.
        input_fixture = work / 'Input.prefPane'
        (input_fixture / 'Contents/Resources').mkdir(parents=True)
        sentinel = input_fixture / 'Contents/Resources/Existing.pkg'
        sentinel.write_bytes(b'preserve input resource')
        alias = work / 'InputAlias'
        alias.symlink_to(input_fixture, target_is_directory=True)
        for forbidden in (input_fixture, sentinel, alias / 'Contents/Resources/Existing.pkg'):
            result = subprocess.run(['/usr/bin/python3', str(project / 'Packaging/build-installer.py'),
                                     str(input_fixture), '--output', str(forbidden)], capture_output=True, text=True)
            assert result.returncode == 2 and 'outside the input preference pane' in result.stderr
            assert sentinel.read_bytes() == b'preserve input resource'
        print('Packaging rejects direct and symlinked outputs inside its input bundle.')
        expanded = work / 'Expanded'
        run('/usr/sbin/pkgutil', '--expand-full', args.installer_package.resolve(), expanded)
        component = expanded / 'ProgramFeaturesComponent.pkg'
        payload = component / 'Payload/Library/PreferencePanes/Program and Features.prefPane'
        for pane in (args.preference_pane.resolve(), payload):
            run('/usr/bin/codesign', '--verify', '--strict', '--deep', pane)
        binary = verify_matching_payload(args.preference_pane.resolve(), payload)
        verify_matching_resources(args.preference_pane.resolve(), payload)
        resource_mismatch = work / 'MismatchedResources.prefPane'
        shutil.copytree(args.preference_pane, resource_mismatch, symlinks=True)
        # A different, independently signed resource set could otherwise have
        # the same executable and Info.plist. Never load this disposable copy.
        resource = next(path for path in (resource_mismatch / 'Contents/Resources').rglob('*')
                        if path.is_file() and not path.is_symlink())
        with resource.open('ab') as file:
            file.write(b'changed resource fixture')
        try:
            verify_matching_resources(resource_mismatch, payload)
        except ValueError as error:
            assert 'resources' in str(error)
        else:
            raise AssertionError('Mismatched installer resources were accepted')
        mismatch = work / 'MismatchedPane'
        for relative in (Path('Contents/Info.plist'), binary):
            (mismatch / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(args.preference_pane / relative, mismatch / relative)
        # Mutate only a disposable copy, which is never loaded or executed.
        with (mismatch / binary).open('r+b') as file:
            first = file.read(1)
            file.seek(0)
            file.write(bytes([first[0] ^ 1]))
        try:
            verify_matching_payload(mismatch, payload)
        except ValueError as error:
            assert 'executable' in str(error)
        else:
            raise AssertionError('Mismatched installer executable was accepted')
        print('Entire installer pane matches the tested build; mismatched executable and resources rejected.')
        pane_check = work / 'PaneCheck'
        run('/usr/bin/xcrun', 'clang', '-fobjc-arc', '-Wno-arc-performSelector-leaks', '-framework', 'Cocoa', '-framework', 'PreferencePanes', project / 'Verification/PaneSmokeCheck.m', '-o', pane_check)
        run(pane_check, args.preference_pane.resolve(), work)
        launch_check = work / 'LaunchCheck'
        run('/usr/bin/xcrun', 'clang', '-fobjc-arc', '-framework', 'Cocoa', '-framework', 'PreferencePanes', project / 'Verification/LaunchSmokeCheck.m', '-o', launch_check)
        run(launch_check, args.preference_pane.resolve(), work)
        script = (work / 'authenticated-trash.applescript').read_text()
        assert 'with administrator privileges' in script
        # Exercise the exact command with ordinary credentials and disposable fixtures only.
        script = script.replace(' with administrator privileges', '')
        for index, name in enumerate(['Example.app', 'App with spaces.app', '''Quote' " & $(touch INJECTED) `touch INJECTED2` café.app''', 'Line\nbreak.app', 'a' * 240 + '.app', 'é' * 120 + '.app']):
            source = work / name
            source.mkdir()
            (source / 'fixture').write_text('preserved')
            destination = work / ((work / 'long-trash-name.txt').read_text() if index == 4 else f'trashed-{index}.app')
            stat = source.stat()
            identity = f'{stat.st_dev}:{stat.st_ino}'
            result = run('/usr/bin/osascript', '-e', script, source, destination, identity, cwd=work, capture_output=True, text=True)
            assert result.stdout.strip() == 'trashed'
            assert not source.exists() and (destination / 'fixture').read_text() == 'preserved'
        assert not (work / 'INJECTED').exists() and not (work / 'INJECTED2').exists()
        source = work / 'unchanged.app'
        source.mkdir()
        destination = work / 'must-not-move.app'
        result = subprocess.run(['/usr/bin/osascript', '-e', script, str(source), str(destination), 'wrong-identity'], capture_output=True, text=True)
        assert result.returncode != 0 and source.exists() and not destination.exists()
        # An occupied destination must never become a container for the app.
        collision_source = work / 'collision-source.app'
        collision_source.mkdir()
        collision_destination = work / 'occupied-destination.app'
        collision_destination.mkdir()
        (collision_destination / 'preserve').write_text('existing destination')
        stat = collision_source.stat()
        result = subprocess.run(['/usr/bin/osascript', '-e', script, str(collision_source),
                                 str(collision_destination), f'{stat.st_dev}:{stat.st_ino}'],
                                capture_output=True, text=True)
        assert result.returncode != 0 and collision_source.exists()
        assert (collision_destination / 'preserve').read_text() == 'existing destination'
        assert not (collision_destination / collision_source.name).exists()
        for kind in ('file', 'broken-link'):
            collision_destination = work / f'occupied-{kind}.app'
            if kind == 'file':
                collision_destination.write_text('preserve file')
            else:
                collision_destination.symlink_to(work / 'missing-target')
            result = subprocess.run(['/usr/bin/osascript', '-e', script, str(collision_source),
                                     str(collision_destination), f'{stat.st_dev}:{stat.st_ino}'],
                                    capture_output=True, text=True)
            assert result.returncode != 0 and collision_source.exists()
            assert collision_destination.is_symlink() if kind == 'broken-link' else collision_destination.read_text() == 'preserve file'
        cancellation = script.replace('do shell script commandText', 'error number -128')
        result = run('/usr/bin/osascript', '-e', cancellation, source, destination, 'unused', capture_output=True, text=True)
        assert result.stdout.strip() == 'cancelled' and source.exists()
        print('Uninstall fixtures: filenames, contents, changed identity and cancellation passed.')
        plugins = expanded / 'Plugins'
        with (plugins / 'InstallerSections.plist').open('rb') as file:
            order = plistlib.load(file)['SectionOrder']
        assert order.index('Target') < order.index('Install') < order.index('ProgramFeaturesInstaller.bundle')
        plugin = plugins / 'ProgramFeaturesInstaller.bundle'
        run('/usr/bin/codesign', '--verify', '--strict', plugin)
        distribution = ET.parse(expanded / 'Distribution').getroot()
        assert distribution.find('domains').get('enable_localSystem') == 'true'
        with (payload / 'Contents/Info.plist').open('rb') as file:
            payload_info = plistlib.load(file)
        with (plugin / 'Contents/Info.plist').open('rb') as file:
            plugin_info = plistlib.load(file)
        payload_architectures = set(subprocess.check_output(
            ['/usr/bin/lipo', '-archs', str(payload / binary)], text=True).split())
        plugin_binary = plugin / 'Contents/MacOS' / plugin_info['CFBundleExecutable']
        plugin_architectures = set(subprocess.check_output(
            ['/usr/bin/lipo', '-archs', str(plugin_binary)], text=True).split())
        assert payload_architectures and payload_architectures == plugin_architectures
        assert set(distribution.find('options').get('hostArchitectures').split(',')) == payload_architectures
        minimum_os = payload_info.get('LSMinimumSystemVersion', '26.0')
        assert plugin_info['LSMinimumSystemVersion'] == minimum_os
        assert distribution.find('./allowed-os-versions/os-version').get('min') == minimum_os
        assert plugin_info['ManagedPreferencePaneIdentifier'] == payload_info['CFBundleIdentifier']
        assert plugin_info['CFBundleShortVersionString'] == payload_info.get('CFBundleShortVersionString', '1.0')
        domains = distribution.find('domains')
        assert domains.get('enable_currentUserHome') == 'false' and domains.get('enable_anywhere') == 'false'
        print('Payload, plug-in and Installer agree on architectures, OS minimum, product and installation domains.')
        package_info = ET.parse(component / 'PackageInfo').getroot()
        assert package_info.get('relocatable') == 'false'
        assert len(package_info.findall('./relocate/bundle')) == 0
        installer_check = work / 'InstallerCheck'
        run('/usr/bin/xcrun', 'clang', '-fobjc-arc', '-Wno-arc-performSelector-leaks', '-framework', 'Cocoa', '-framework', 'InstallerPlugins', project / 'Verification/InstallerSmokeCheck.m', '-o', installer_check)
        fixtures = work / 'InstallerFixtures'
        fixtures.mkdir()
        run(installer_check, plugin, fixtures)
        print('Package payload, plug-in signature/order, migration backup and Installer layout passed.')
    print('All native regression checks passed. No installed applications were removed; no administrator prompt was invoked.')


if __name__ == '__main__':
    main()
