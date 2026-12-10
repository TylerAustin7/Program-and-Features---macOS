#!/usr/bin/env python3
"""Package an Xcode-built preference pane with a native macOS Installer plug-in."""
import argparse
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile


def run(*args):
    subprocess.run([str(arg) for arg in args], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('preference_pane', type=Path, help='Built Program and Features.prefPane')
    parser.add_argument('--output', type=Path, default=Path('dist/Program and Features.pkg'))
    parser.add_argument('--application-identity', help='Developer ID Application identity for the plug-in')
    parser.add_argument('--installer-identity', help='Developer ID Installer identity for the package')
    args = parser.parse_args()
    if bool(args.installer_identity) != bool(args.application_identity):
        parser.error('A distribution package requires both Application and Installer identities.')
    if args.installer_identity and not args.installer_identity.startswith('Developer ID Installer:'):
        parser.error('GitHub distribution requires Developer ID Installer, not a Mac App Store installer certificate.')
    if args.application_identity and not args.application_identity.startswith('Developer ID Application:'):
        parser.error('Distribution plug-ins require Developer ID Application.')
    source = args.preference_pane.resolve()
    output = args.output.resolve()
    # Packaging must never replace a resource (or executable) in its signed input.
    # Resolve links first so an output alias cannot bypass this boundary.
    if output == source or source in output.parents:
        parser.error('Installer output must be outside the input preference pane.')
    project = Path(__file__).resolve().parent.parent
    with (source / 'Contents/Info.plist').open('rb') as file:
        info = plistlib.load(file)
    if info.get('NSPrincipalClass') != 'Program_and_Features':
        parser.error('Input is not the Program and Features preference pane.')
    executable = source / 'Contents/MacOS' / info['CFBundleExecutable']
    run('/usr/bin/codesign', '--verify', '--strict', '--deep', source)
    if args.installer_identity:
        signature = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', str(source)], capture_output=True, text=True, check=True).stderr
        if 'Authority=Developer ID Application:' not in signature:
            parser.error('Distribution requires a Developer ID Application signed Release payload.')
        if 'Timestamp=' not in signature or '(runtime)' not in signature:
            parser.error('Distribution requires a secure timestamp and hardened runtime.')
        entitlements = subprocess.run(['/usr/bin/codesign', '-d', '--entitlements', ':-', str(source)], capture_output=True, check=True).stdout
        if entitlements and plistlib.loads(entitlements).get('com.apple.security.get-task-allow', False):
            parser.error('Distribution payload must not enable get-task-allow.')
    architectures = subprocess.check_output(['/usr/bin/lipo', '-archs', str(executable)], text=True).split()
    if not architectures or set(architectures) - {'arm64', 'x86_64'}:
        parser.error('Unsupported payload architecture.')
    version = info.get('CFBundleShortVersionString', '1.0')
    minimum_os = info.get('LSMinimumSystemVersion', '26.0')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='program-features-installer-') as temporary:
        work = Path(temporary)
        plugins = work / 'Plugins'
        bundle = plugins / 'ProgramFeaturesInstaller.bundle'
        (bundle / 'Contents/MacOS').mkdir(parents=True)
        (bundle / 'Contents/Resources').mkdir()
        shutil.copy2(project / 'InstallerPlugin/Resources/CountriesXL_Logo.png',
                     bundle / 'Contents/Resources/CountriesXL_Logo.png')
        plugin_info = {
            'CFBundleIdentifier': info['CFBundleIdentifier'] + '.installer',
            'CFBundleName': 'ProgramFeaturesInstaller',
            'CFBundleExecutable': 'ProgramFeaturesInstaller',
            'CFBundlePackageType': 'BNDL',
            'CFBundleVersion': info.get('CFBundleVersion', '1'),
            'CFBundleShortVersionString': version,
            'NSPrincipalClass': 'PFInstallerSection',
            'InstallerSectionTitle': 'App management',
            'ManagedPreferencePaneIdentifier': info['CFBundleIdentifier'],
            'LSMinimumSystemVersion': minimum_os,
            'NSHumanReadableCopyright': info.get('PFCopyright', '© 2026 CountriesXL.'),
            'PFReleaseChannel': 'Development Beta',
        }
        with (bundle / 'Contents/Info.plist').open('wb') as file:
            plistlib.dump(plugin_info, file)
        # Run migration only after Installer has completed its file transaction.
        with (plugins / 'InstallerSections.plist').open('wb') as file:
            plistlib.dump({'SectionOrder': ['Introduction', 'ReadMe', 'License', 'Target', 'PackageSelection', 'Install', bundle.name]}, file)
        compiler_args = []
        for architecture in architectures:
            compiler_args += ['-arch', architecture]
        run('/usr/bin/xcrun', 'clang', *compiler_args, '-fobjc-arc', '-Wall', '-Wextra', '-Werror',
            '-bundle', f'-mmacosx-version-min={minimum_os}', '-framework', 'Cocoa',
            '-framework', 'InstallerPlugins', project / 'InstallerPlugin/PFInstallerSection.m',
            '-o', bundle / 'Contents/MacOS/ProgramFeaturesInstaller')
        signing_args = ['--timestamp'] if args.application_identity else ['--timestamp=none']
        run('/usr/bin/codesign', '--force', '--sign', args.application_identity or '-',
            '--options', 'runtime', *signing_args, bundle)
        payload = work / 'Payload/Library/PreferencePanes'
        payload.mkdir(parents=True)
        shutil.copytree(source, payload / 'Program and Features.prefPane', symlinks=True)
        component = work / 'ProgramFeaturesComponent.pkg'
        components = work / 'Components.plist'
        run('/usr/bin/pkgbuild', '--analyze', '--root', work / 'Payload', components)
        with components.open('rb') as file:
            component_info = plistlib.load(file)
        for item in component_info:
            item['BundleIsRelocatable'] = False
        with components.open('wb') as file:
            plistlib.dump(component_info, file)
        # No privileged package scripts: Installer owns the payload transaction.
        run('/usr/bin/pkgbuild', '--root', work / 'Payload', '--identifier', info['CFBundleIdentifier'],
            '--version', version, '--install-location', '/', '--ownership', 'recommended', '--component-plist', components, component)
        distribution = work / 'Distribution.xml'
        run('/usr/bin/productbuild', '--synthesize', '--package', component, distribution)
        import xml.etree.ElementTree as ET
        tree = ET.parse(distribution)
        root = tree.getroot()
        title = root.find('title')
        if title is None:
            title = ET.SubElement(root, 'title')
        title.text = 'Program and Features'
        options = root.find('options')
        if options is None:
            options = ET.SubElement(root, 'options')
        options.set('hostArchitectures', ','.join(architectures))
        options.set('customize', 'never')
        domains = ET.SubElement(root, 'domains')
        domains.set('enable_anywhere', 'false')
        domains.set('enable_currentUserHome', 'false')
        domains.set('enable_localSystem', 'true')
        ET.SubElement(root, 'allowed-os-versions', {}).append(ET.Element('os-version', {'min': minimum_os}))
        tree.write(distribution, encoding='utf-8', xml_declaration=True)
        command = ['/usr/bin/productbuild', '--distribution', distribution, '--package-path', work, '--plugins', plugins]
        if args.installer_identity:
            command += ['--sign', args.installer_identity]
        # Write to a temporary product first so a failure does not overwrite an existing package.
        product = work / 'Program and Features.pkg'
        run(*command, product)
        # Stage beside the destination so replacement is atomic on its filesystem.
        # A failed copy must preserve the last usable package.
        with tempfile.TemporaryDirectory(prefix='.program-features-package-', dir=output.parent) as staging:
            staged_product = Path(staging) / output.name
            shutil.copy2(product, staged_product)
            staged_product.replace(output)
    print(f'Installer package: {output}')
    if not args.installer_identity:
        print('Local development package; Developer ID signing and notarization are required for distribution.')


if __name__ == '__main__':
    main()
