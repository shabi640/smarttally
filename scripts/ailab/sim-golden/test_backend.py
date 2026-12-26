#!/usr/bin/env python3
"""Synthetic/offline controls only: never xcodebuild, simctl, Swift, or a model."""
import copy
import json
import os
import plistlib
from pathlib import Path
import signal
import shlex
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import backend as b
import verify_reuse as reuse

CONTROLS = []
ROOT = Path(__file__).resolve().parents[3]


def positive(label):
    CONTROLS.append({'control': label, 'result': 'accepted_synthetic_or_static'})


class OfflineControls(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='ailab-sim-offline-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'source'
        for relative in b.SOURCE_PATHS:
            p = self.root / relative
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text('synthetic fixture only: ' + relative + '\n')
        self.profile = b.generate_project(self.root, Path(self.temp.name) / 'scratch', 'synthetic-not-git', True)
        # Only these deliberately fake-source fixtures mock Git provenance. Real CLI controls below do not.
        mock = patch.object(b, 'verify_fixed_source', return_value={'synthetic_unit_fixture': True})
        mock.start(); self.addCleanup(mock.stop)

    def reject(self, label, callback):
        with self.assertRaises((ValueError, OSError, KeyError)):
            callback()
        CONTROLS.append({'control': label, 'result': 'rejected_as_expected'})

    def mutate(self, label, mutation):
        profile = copy.deepcopy(self.profile)
        mutation(profile)
        self.reject(label, lambda: b.verify_profile(profile))

    def test_generated_identity_and_membership(self):
        b.verify_profile(self.profile)
        self.assertEqual(len(self.profile['compiled_inputs']), 16)
        text = (Path(self.profile['scratch']) / (b.NAME + '.xcodeproj/project.pbxproj')).read_text()
        self.assertIn('SWIFT_OPTIMIZATION_LEVEL = "-O"', text)
        self.assertIn('BUNDLE_LOADER = "$(TEST_HOST)"', text)
        self.assertNotIn('import finance', b.entry_text(self.profile['source_sha256']))
        self.assertEqual(len(self.profile['host_compiled_inputs']), 1)
        positive('synthetic project16 test inputs plus1 isolated native host input/approved identity')

    def test_deployment_and_exact_precreated_workspace(self):
        scratch = Path(self.profile['scratch']); project = scratch / (b.NAME + '.xcodeproj')
        entry = (scratch / 'GeneratedEntry.swift').read_text()
        self.assertNotIn('@available(iOS 27.0, *)', entry)
        text = (project / 'project.pbxproj').read_text()
        self.assertEqual(text.count('IPHONEOS_DEPLOYMENT_TARGET = 27.0'), 2)
        expected = ['project.xcworkspace', 'project.xcworkspace/xcshareddata',
                    'project.xcworkspace/xcshareddata/swiftpm', 'project.xcworkspace/xcshareddata/swiftpm/configuration']
        self.assertEqual(sorted(key for key in self.profile['project_tree'] if key.startswith('project.xcworkspace')), sorted(expected))
        self.assertTrue(all(self.profile['project_tree'][key] == {'kind': 'directory'} for key in expected))
        b.verify_profile(self.profile)
        positive('deployment27 retained; no suite availability; only four exact empty workspace directories')
        extra = project / 'project.xcworkspace/unknown.txt'; extra.write_text('unapproved')
        self.reject('unknown workspace file is not ignored', lambda: b.verify_profile(self.profile))
        extra.unlink()
        directory = project / expected[-1]; directory.rmdir()
        self.reject('missing approved workspace directory is not ignored', lambda: b.verify_profile(self.profile))

    def test_source_and_input_byte_mutations(self):
        for rel in [reuse.CANONICAL[0], reuse.PRODUCTION[0], reuse.CORPUS[0], reuse.GOLDEN[0]]:
            p = self.root / rel
            saved = p.read_bytes()
            p.write_bytes(saved + b'changed')
            self.reject('changed actual byte:' + rel, lambda: b.verify_profile(self.profile))
            p.write_bytes(saved)

    def test_manifest_mutations(self):
        self.mutate('compile membership reorder', lambda p: p['compiled_inputs'].reverse())
        self.mutate('source whitelist omission', lambda p: p['source_sha256'].pop(reuse.PRODUCTION[0]))
        self.mutate('extra sealed-like input rejected without reading it', lambda p: p['inputs_sha256'].update({'unapproved.json': '00'}))
        self.mutate('scratch bundle mutation', lambda p: p['identity'].update({'bundle_id': 'wrong'}))
        self.mutate('old source-list baseline', lambda p: p.update({'source_list_baseline': 'stale'}))

    def test_forged_generated_entry_self_hash(self):
        profile = copy.deepcopy(self.profile)
        entry = Path(profile['scratch']) / 'GeneratedEntry.swift'
        entry.write_text(entry.read_text() + '// changed\n')
        profile['entry_sha256'] = b.digest(entry.read_bytes())
        self.reject('entry plus forged self stamp', lambda: b.verify_profile(profile))

    def test_forged_project_self_tree(self):
        profile = copy.deepcopy(self.profile)
        project = Path(profile['scratch']) / (b.NAME + '.xcodeproj')
        p = project / 'project.pbxproj'
        p.write_text(p.read_text().replace(b.BUNDLE_ID, 'wrong.bundle'))
        profile['project_tree'] = b.tree(project)
        self.reject('project plus forged self tree', lambda: b.verify_profile(profile))

    def test_generated_scheme_mutation(self):
        profile = copy.deepcopy(self.profile)
        project = Path(profile['scratch']) / (b.NAME + '.xcodeproj')
        p = project / 'xcshareddata/xcschemes' / (b.NAME + '.xcscheme')
        p.write_text(p.read_text().replace('skipped="NO"', 'skipped="YES"'))
        profile['project_tree'] = b.tree(project)
        self.reject('skip test plus forged scheme tree', lambda: b.verify_profile(profile))

    def xctestrun_fixture(self):
        host = Path(self.temp.name) / 'synthetic.app'; host.mkdir()
        (host / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'synthetic', 'CFBundleIdentifier': 'local.synthetic.fixture'}))
        (host / 'synthetic').write_bytes(b'SYNTHETIC HOST; NOT MACH-O')
        products = Path(self.temp.name) / 'Products'; products.mkdir()
        bundle = products / (b.NAME + '.xctest'); bundle.mkdir()
        (bundle / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleName': b.NAME, 'CFBundleIdentifier': b.BUNDLE_ID, 'CFBundleExecutable': b.NAME}))
        (bundle / b.NAME).write_bytes(b'SYNTHETIC TEST; NOT MACH-O')
        target = {'TestHostPath': str(host), 'TestBundlePath': str(bundle), 'BlueprintName': b.NAME,
                  'IsUITestBundle': False, 'IsAppHostedTestBundle': True,
                  'OnlyTestIdentifiers': ['CanonicalAilabTests/runCanonical()']}
        document = {'__xctestrun_metadata__': {'FormatVersion': 2}, 'TestConfigurations': [{'IsEnabled': True, 'TestTargets': [target]}]}
        path = products / 'synthetic.xctestrun'
        path.write_bytes(plistlib.dumps(document))
        return host, products, bundle, target, document, path

    def fake_module_reader(self, executable):
        symbol = '_$s' + str(len(b.NAME)) + b.NAME + '19CanonicalAilabTestsV12runCanonicalSYNTHETIC'
        raw = '\n'.join([symbol, symbol + 'TYPE'])
        pretty = 'nominal type descriptor for ' + b.NAME + '.CanonicalAilabTests\n' + b.NAME + '.CanonicalAilabTests.runCanonical() async throws -> ()'
        return b.validate_module_symbols(raw, ['arm64'], pretty)

    def fake_host_reader(self, executable):
        symbol = '_$s' + str(len(b.HOST_NAME)) + b.HOST_NAME + '25' + b.HOST_NAME + 'AppV'
        raw = '\n'.join([symbol, symbol + 'APP'])
        pretty = 'nominal type descriptor for ' + b.HOST_NAME + '.' + b.HOST_NAME + 'App\nprotocol conformance descriptor for ' + b.HOST_NAME + '.' + b.HOST_NAME + 'App : SwiftUI.App in ' + b.HOST_NAME
        return b.validate_host_symbols(raw, ['arm64'], pretty)

    def compiler_fixture(self, profile):
        intermediate = Path(profile['scratch']) / 'DerivedData/Build/Intermediates.noindex'
        lines = []
        for module, paths in [(b.NAME, profile['compiled_inputs']), (b.HOST_NAME, profile['host_compiled_inputs'])]:
            file = intermediate / (module + '.build') / (module + '.SwiftFileList')
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text('\n'.join(shlex.quote(path) for path in paths) + '\n')
            lines.append('builtin-SwiftDriver -- /synthetic/swiftc -module-name ' + module + ' ' + shlex.quote('@' + str(file)))
        return '\n'.join(lines)

    def test_native_host_graph_and_exact_source(self):
        project = Path(self.profile['scratch']) / (b.NAME + '.xcodeproj/project.pbxproj')
        result = subprocess.run(['/usr/bin/plutil', '-convert', 'json', '-o', '-', str(project)], capture_output=True)
        self.assertEqual(result.returncode, 0)
        document = json.loads(result.stdout); objects = document['objects']; root = objects[document['rootObject']]
        self.assertEqual(len(root['targets']), 2)
        host, test = (objects[value] for value in root['targets'])
        self.assertEqual(host['name'], b.HOST_NAME); self.assertEqual(host['productType'], 'com.apple.product-type.application')
        self.assertEqual(test['name'], b.NAME)
        dependency = objects[test['dependencies'][0]]
        self.assertEqual(dependency['target'], root['targets'][0])
        self.assertEqual(root['attributes']['TargetAttributes'][root['targets'][1]]['TestTargetID'], root['targets'][0])
        self.assertEqual(len(objects[host['buildPhases'][0]]['files']), 1)
        self.assertEqual(len(objects[test['buildPhases'][0]]['files']), 16)
        positive('actual plutil parse: genuine native App target1source, test16, dependency+TestTargetID')
        entry = Path(self.profile['host_compiled_inputs'][0]); original = entry.read_text(); entry.write_text(original + '// changed')
        mutant = copy.deepcopy(self.profile); mutant['host_entry_sha256'] = b.digest(entry.read_bytes())
        self.reject('native host source plus forged self hash', lambda: b.verify_profile(mutant))
        entry.write_text(original)
        self.mutate('native host cross-module source', lambda p: p['host_compiled_inputs'].append(p['compiled_inputs'][0]))
        self.mutate('native host identity change', lambda p: p['host_identity'].update(bundle_id='other'))

    def test_native_host_module_and_compiler_membership_controls(self):
        self.fake_host_reader('synthetic')
        positive('synthetic native host module and arm64 symbol policy; no nm/lipo')
        self.reject('native host wrong architecture', lambda: b.validate_host_symbols('', ['x86_64']))
        self.reject('native host missing module', lambda: b.validate_host_symbols('_main', ['arm64']))
        commands = self.compiler_fixture(self.profile)
        bound = b.compilation_inputs(self.profile, commands)
        self.assertEqual(len(bound[b.NAME]['source_paths']), 16); self.assertEqual(len(bound[b.HOST_NAME]['source_paths']), 1)
        positive('actual synthetic two filelists bind module-specific compiler text; no Swift executed')
        host_file = Path(bound[b.HOST_NAME]['file_list']); saved = host_file.read_text()
        host_file.write_text(saved + shlex.quote(self.profile['compiled_inputs'][0]) + '\n')
        self.reject('native host absorbs canonical test source', lambda: b.compilation_inputs(self.profile, commands))
        host_file.write_text(saved + saved)
        self.reject('native host duplicate compile source', lambda: b.compilation_inputs(self.profile, commands))
        host_file.write_text(saved)
        self.reject('compiler module name changed', lambda: b.compilation_inputs(self.profile, commands.replace('-module-name ' + b.HOST_NAME, '-module-name Other')))
        self.reject('compiler source outside actual filelist', lambda: b.compilation_inputs(self.profile, commands + ' /outside/Extra.swift'))
        self.reject('additional compiler response file', lambda: b.compilation_inputs(self.profile, commands + ' @/outside/extra.rsp'))

    def test_all_same_module_source_invocations(self):
        commands = self.compiler_fixture(self.profile)
        frontends = '\n'.join('/synthetic/swift-frontend -module-name ' + module + ' -primary-file ' + shlex.quote(paths[0])
                              for module, paths in [(b.NAME, self.profile['compiled_inputs']), (b.HOST_NAME, self.profile['host_compiled_inputs'])])
        bound = b.compilation_inputs(self.profile, commands + '\n' + frontends)
        self.assertTrue(all(len(value['source_invocations']) == 2 for value in bound.values()))
        positive('canonical drivers plus legitimate same-module frontend jobs use only approved inputs')
        for module in [b.NAME, b.HOST_NAME]:
            for extra in ['/outside/Extra.swift', '@/outside/Extra.rsp']:
                changed = commands + '\n/synthetic/swiftc -module-name ' + module + ' ' + extra
                self.reject('separate same-module invocation ' + module + ':' + extra, lambda: b.compilation_inputs(self.profile, changed))

    def test_alternate_source_list_flags_are_rejected(self):
        commands = self.compiler_fixture(self.profile)
        extra = Path(self.temp.name) / 'Other.SwiftFileList'
        extra.write_text('/outside/Extra.swift\n')
        for module in [b.NAME, b.HOST_NAME]:
            own = next(line for line in commands.splitlines() if '-module-name ' + module + ' ' in line)
            for flag in ['-filelist', '-primary-filelist']:
                argument = flag + ' ' + shlex.quote(str(extra))
                for label, changed in [('separate', commands + '\n/synthetic/swift-frontend -module-name ' + module + ' ' + argument),
                                       ('bound', commands.replace(own, own + ' ' + argument))]:
                    self.reject('unverified source list ' + module + ':' + flag + ':' + label,
                                lambda: b.compilation_inputs(self.profile, changed))

    def test_known_driver_child_roles(self):
        commands = self.compiler_fixture(self.profile)
        children = '\n'.join(line.replace('builtin-SwiftDriver', role, 1)
                             for line in commands.splitlines()
                             for role in ['builtin-Swift-Compilation-Requirements', 'builtin-Swift-Compilation'])
        bound = b.compilation_inputs(self.profile, commands + '\n' + children)
        self.assertTrue(all(len(value['source_invocations']) == 3 for value in bound.values()))
        positive('same approved swiftc and response bind driver plus two observed Xcode child roles')
        for role in ['builtin-Swift-Compilation-Requirements', 'builtin-Swift-Compilation']:
            own = next(line for line in children.splitlines() if line.startswith(role))
            changed = commands + '\n' + children.replace(own, own.replace('/synthetic/swiftc', '/other/swiftc'))
            self.reject('child swiftc differs:' + role, lambda: b.compilation_inputs(self.profile, changed))
            self.reject('duplicate known compiler child:' + role, lambda: b.compilation_inputs(self.profile, commands + '\n' + children + '\n' + own))
        unknown = commands.splitlines()[0].replace('builtin-SwiftDriver', 'builtin-UnapprovedCompiler')
        self.reject('unknown source-bearing wrapper', lambda: b.compilation_inputs(self.profile, commands + '\n' + unknown))
        malformed = commands.replace('builtin-SwiftDriver --', 'builtin-SwiftDriver')
        self.reject('known wrapper missing separator', lambda: b.compilation_inputs(self.profile, malformed))

    def test_retired_copy_host_cli_cannot_copy(self):
        command = [sys.executable, str(ROOT / 'scripts/ailab/sim-golden/backend.py'), 'bind-host', '--profile', str(Path(self.temp.name) / 'absent.json')]
        result = subprocess.run(command, capture_output=True, text=True, env=dict(os.environ, PYTHONDONTWRITEBYTECODE='1'))
        self.assertEqual(result.returncode, 2)
        positive('retired copy-host command rejected by actual CLI before profile or App access')

    def test_actual_xctestrun_bundle_and_execution_set(self):
        host, products, bundle, target, document, path = self.xctestrun_fixture()
        with patch.object(b, 'inspect_test_executable', side_effect=self.fake_module_reader):
            b.validate_xctestrun(path, host)
            positive('synthetic complete plist/bundle/entry accepted; module reader mocked, no Mach-O claim')
            target.pop('IsUITestBundle'); path.write_bytes(plistlib.dumps(document)); b.validate_xctestrun(path, host)
            positive('missing IsUITestBundle defaults false only for otherwise approved hosted unit target')
            target['IsUITestBundle'] = False
            for label, change in [
                ('missing bundle', lambda t: t.pop('TestBundlePath')),
                ('wrong target', lambda t: t.update(BlueprintName='OtherTests')),
                ('UI bundle', lambda t: t.update(IsUITestBundle=True)),
                ('UI null', lambda t: t.update(IsUITestBundle=[])),
                ('UI stringfalse', lambda t: t.update(IsUITestBundle='false')),
                ('UI integerzero', lambda t: t.update(IsUITestBundle=0)),
                ('not app hosted', lambda t: t.update(IsAppHostedTestBundle=False)),
                ('target disabled', lambda t: t.update(IsEnabled=False)),
                ('skip canonical', lambda t: t.update(SkipTestIdentifiers=['CanonicalAilabTests/runCanonical()'])),
                ('missing only', lambda t: t.pop('OnlyTestIdentifiers')),
                ('other entry', lambda t: t.update(OnlyTestIdentifiers=['OtherTests/run()'])),
                ('extra entry', lambda t: t['OnlyTestIdentifiers'].append('OtherTests/run()')),
                ('wrong module declaration', lambda t: t.update(ProductModuleName='OtherTests')),
                ('wrong test bundle id', lambda t: t.update(TestBundleIdentifier='other')),
                ('external dependency', lambda t: t.update(DependentProductPaths=[str(Path(self.temp.name))])),
                ('external loader path', lambda t: t.update(TestingEnvironmentVariables={'DYLD_FRAMEWORK_PATH': str(Path(self.temp.name))})),
                ('unapproved SDK macro', lambda t: t.update(TestingEnvironmentVariables={'DYLD_INSERT_LIBRARIES': '__PLATFORMS__/unbound.dylib'}))]:
                mutant = copy.deepcopy(document); change(mutant['TestConfigurations'][0]['TestTargets'][0])
                path.write_bytes(plistlib.dumps(mutant))
                self.reject('actual xctestrun:' + label, lambda: b.validate_xctestrun(path, host))
            for label, change in [('configuration disabled', lambda d: d['TestConfigurations'][0].update(IsEnabled=False)),
                                  ('extra configuration', lambda d: d['TestConfigurations'].append(copy.deepcopy(d['TestConfigurations'][0]))),
                                  ('extra target', lambda d: d['TestConfigurations'][0]['TestTargets'].append(copy.deepcopy(target)))]:
                mutant = copy.deepcopy(document); change(mutant); path.write_bytes(plistlib.dumps(mutant))
                self.reject(label, lambda: b.validate_xctestrun(path, host))
            other = Path(self.temp.name) / 'Other.xctest'; other.mkdir()
            mutant = copy.deepcopy(document); mutant['TestConfigurations'][0]['TestTargets'][0]['TestBundlePath'] = str(other)
            path.write_bytes(plistlib.dumps(mutant))
            self.reject('real existing external unrelated bundle', lambda: b.validate_xctestrun(path, host))
            path.write_bytes(plistlib.dumps(document))
            (bundle / b.NAME).unlink()
            self.reject('actual test executable missing', lambda: b.validate_xctestrun(path, host))

    def test_verify_build_complete_graph_and_escape_controls(self):
        host, products, bundle, target, document, path = self.xctestrun_fixture()
        scratch = Path(self.profile['scratch'])
        destination = scratch / 'DerivedData/Build/Products'; destination.parent.mkdir(parents=True)
        products.rename(destination)
        host_destination = b.native_host_path(self.profile); host_destination.parent.mkdir(); host.rename(host_destination)
        host, products = host_destination, destination
        bundle, path = products / (b.NAME + '.xctest'), products / path.name
        (host / 'synthetic').rename(host / b.HOST_NAME)
        (host / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': b.HOST_BUNDLE_ID, 'CFBundleExecutable': b.HOST_NAME, 'CFBundlePackageType': 'APPL'}))
        target.update(TestHostPath=str(host), TestBundlePath=str(bundle))
        path.write_bytes(plistlib.dumps(document))
        log = scratch / 'synthetic-build.log'
        commands = self.compiler_fixture(self.profile)
        log.write_text(commands + '\n/synthetic/clang -bundle_loader ' + shlex.quote(str(host / b.HOST_NAME)) + ' -o ' + shlex.quote(str(bundle / b.NAME)))
        profile = copy.deepcopy(self.profile)
        with patch.object(b, 'inspect_test_executable', side_effect=self.fake_module_reader), patch.object(b, 'inspect_host_executable', side_effect=self.fake_host_reader):
            profile['host'] = b.capture_built_host(profile, 'synthetic')
            binding = b.validate_xctestrun(path, host)
            profile['build'] = {'record': {'exit': 0, 'log': str(log), 'log_sha256': b.digest(log.read_bytes())},
                                'source_sha256': profile['source_sha256'], 'products': str(products),
                                'products_tree': b.tree(products), 'xctestrun': str(path), 'xctestrun_binding': binding,
                                'linker_binding': b.validate_linker_binding(log.read_text(), host / b.HOST_NAME, bundle / b.NAME),
                                'compilation_inputs': b.compilation_inputs(profile, log.read_text()),
                                'host_app_tree': b.tree(host)}
            b.verify_build(profile)
            positive('complete synthetic verify_build graph; Git/Mach-O readers explicitly mocked')
            saved_log = log.read_text()
            extra_list = Path(self.temp.name) / 'Other.SwiftFileList'; extra_list.write_text('/outside/Extra.swift\n')
            for module, source in [(b.NAME, '/outside/Extra.swift'), (b.HOST_NAME, '@/outside/Extra.rsp'),
                                   (b.NAME, '-filelist ' + shlex.quote(str(extra_list))),
                                   (b.HOST_NAME, '-primary-filelist ' + shlex.quote(str(extra_list)))]:
                log.write_text(saved_log + '\n/synthetic/swiftc -module-name ' + module + ' ' + source)
                mutant = copy.deepcopy(profile); mutant['build']['record']['log_sha256'] = b.digest(log.read_bytes())
                self.reject('complete graph separate compiler job ' + module + ':' + source, lambda: b.verify_build(mutant))
                log.write_text(saved_log)
            mutant = copy.deepcopy(profile); mutant['build']['products'] = str(Path(self.temp.name))
            self.reject('verify_build external products root', lambda: b.verify_build(mutant))
            mutant = copy.deepcopy(profile); mutant['build']['xctestrun'] = str(Path(self.temp.name) / 'outside.xctestrun')
            self.reject('verify_build external xctestrun', lambda: b.verify_build(mutant))
            external = Path(self.temp.name) / 'outside-binary'; external.write_bytes(b'old synthetic')
            link = products / 'external-link'; link.symlink_to(external)
            self.reject('verify_build external referent old bytes', lambda: b.verify_build(profile))
            external.write_bytes(b'changed synthetic')
            self.reject('verify_build external referent changed bytes', lambda: b.verify_build(profile))
            link.unlink()
            document['TestConfigurations'][0]['TestTargets'][0]['SkipTestIdentifiers'] = ['CanonicalAilabTests/runCanonical()']
            path.write_bytes(plistlib.dumps(document))
            mutant = copy.deepcopy(profile); mutant['build']['products_tree'] = b.tree(products)
            self.reject('verify_build coherent products stamp cannot bless skipped entry', lambda: b.verify_build(mutant))
            target.pop('SkipTestIdentifiers'); path.write_bytes(plistlib.dumps(document))
            legacy = {'__xctestrun_metadata__': {'FormatVersion': 1}, b.NAME: target}
            path.write_bytes(plistlib.dumps(legacy)); b.validate_xctestrun(path, host)
            positive('synthetic supported legacy exact target/entry')
            legacy['OtherTests'] = target; path.write_bytes(plistlib.dumps(legacy))
            self.reject('legacy extra target', lambda: b.validate_xctestrun(path, host))

    def test_actual_linker_policy_binds_loader_and_test_output(self):
        host = Path(self.temp.name) / 'allocated app/synthetic'
        output = Path(self.temp.name) / 'Products' / (b.NAME + '.xctest') / b.NAME
        line = '/synthetic/clang -bundle_loader ' + shlex.quote(str(host)) + ' -o ' + shlex.quote(str(output))
        b.validate_linker_binding(line, host, output)
        wrapped = line.replace('-bundle_loader ', '-Xlinker -bundle_loader -Xlinker ')
        b.validate_linker_binding(wrapped, host, output)
        positive('synthetic actual-linker text binds driver and wrapped flags; no linker executed')
        for label, text in [('wrong loader', line.replace(str(host), '/unallocated/host')),
                            ('wrong output', line.replace(str(output), '/other/test')),
                            ('duplicate command', line + '\n' + line), ('missing command', 'no linker output')]:
            self.reject('linker:' + label, lambda: b.validate_linker_binding(text, host, output))

    def test_module_and_architecture_policy(self):
        self.fake_module_reader(None)
        for symbols, arch in [('OtherTests.runCanonical', ['arm64']),
                              ('_$s' + str(len(b.NAME)) + b.NAME + '19CanonicalAilabTestsVother', ['arm64']),
                              ('wrong', ['x86_64']), ('wrong', ['arm64', 'x86_64'])]:
            self.reject('actual module policy synthetic nm/arch input', lambda: b.validate_module_symbols(symbols, arch))

    def test_exact_defined_demangled_symbols(self):
        host_prefix = '_$s' + str(len(b.HOST_NAME)) + b.HOST_NAME
        raw = host_prefix + '0abcdE3AppVTYPE\n' + host_prefix + '0abcdE3AppVAPP'
        qualified = b.HOST_NAME + '.' + b.HOST_NAME + 'App'
        pretty = 'nominal type descriptor for ' + qualified + '\nprotocol conformance descriptor for ' + qualified + ' : SwiftUI.App in ' + b.HOST_NAME
        b.validate_host_symbols(raw, ['arm64'], pretty)
        positive('compressed defined host symbols pair with exact nominal/App conformance')
        for label, original, demangled, arch in [
            ('wrong module', raw.replace(b.HOST_NAME, 'OtherModule'), pretty, ['arm64']),
            ('wrong type', raw, pretty.replace(b.HOST_NAME + 'App', 'OtherApp'), ['arm64']),
            ('non-App', raw, pretty.replace('SwiftUI.App', 'Other.Protocol'), ['arm64']),
            ('undefined-only excluded', '_undefined\n_undefined2', pretty, ['arm64']),
            ('pair count', raw, pretty + '\nextra', ['arm64']),
            ('duplicate exact witness', raw + '\n' + raw.splitlines()[0], pretty + '\n' + pretty.splitlines()[0], ['arm64']),
            ('wrong arch', raw, pretty, ['x86_64'])]:
            self.reject('host demangled:' + label, lambda: b.validate_host_symbols(original, arch, demangled))
        test_raw = '_$s' + str(len(b.NAME)) + b.NAME + '09CanonicalcE0VTYPE\n_$s' + str(len(b.NAME)) + b.NAME + '09CanonicalcE0V03runF0'
        test_pretty = 'nominal type descriptor for ' + b.NAME + '.CanonicalAilabTests\n' + b.NAME + '.CanonicalAilabTests.runCanonical() async throws -> ()'
        b.validate_module_symbols(test_raw, ['arm64'], test_pretty)
        positive('compressed defined test symbols require exact suite and canonical entry signature')
        for label, text in [('module', test_pretty.replace(b.NAME, 'OtherModule')), ('suite', test_pretty.replace('CanonicalAilabTests', 'OtherTests')), ('entry', test_pretty.replace('runCanonical', 'otherEntry')), ('signature', test_pretty.replace(' async throws', ''))]:
            self.reject('test demangled:' + label, lambda: b.validate_module_symbols(test_raw, ['arm64'], text))

    def test_exact_sdk_loader_references(self):
        host, products, bundle, target, document, path = self.xctestrun_fixture()
        platform = Path(self.temp.name) / 'chosen/iPhoneSimulator.platform'
        for suffix in ['Developer/Library/Frameworks', 'Developer/usr/lib']:
            (platform / suffix).mkdir(parents=True)
        inject = platform / 'Developer/usr/lib/libXCTestBundleInject.dylib'; inject.write_bytes(b'SYNTHETIC SDK LIBRARY')
        binding = {'platform': str(platform), 'xctest_inject': {'path': str(inject), 'sha256': b.digest(inject.read_bytes())},
                   'rpac': {'path': '/usr/lib/libRPAC.dylib', 'kind': 'physical_file', 'sha256': 'synthetic-rpac'},
                   'host_system': {'sha256': 'synthetic-host-os'}, 'platform_info': {'sha256': 'synthetic-platform'}, 'sdk_settings': {'sha256': 'synthetic-sdk'}}
        target['EnvironmentVariables'] = {'DYLD_INSERT_LIBRARIES': '/usr/lib/libRPAC.dylib'}
        target['TestingEnvironmentVariables'] = {
            'DYLD_INSERT_LIBRARIES': '__TESTHOST__/Frameworks/libXCTestBundleInject.dylib:/usr/lib/libRPAC.dylib',
            'DYLD_FRAMEWORK_PATH': '__TESTROOT__/Release-iphonesimulator:__PLATFORMS__/iPhoneSimulator.platform/Developer/Library/Frameworks',
            'DYLD_LIBRARY_PATH': '__TESTROOT__/Release-iphonesimulator:__PLATFORMS__/iPhoneSimulator.platform/Developer/usr/lib',
            '__XPC_DYLD_FRAMEWORK_PATH': '__TESTROOT__/Release-iphonesimulator', '__XPC_DYLD_LIBRARY_PATH': '__TESTROOT__/Release-iphonesimulator'}
        (products / 'Release-iphonesimulator').mkdir()
        def validate(value=document, bound=binding):
            path.write_bytes(plistlib.dumps(value)); return b.validate_xctestrun(path, host, bound)
        with patch.object(b, 'inspect_test_executable', side_effect=self.fake_module_reader), patch.object(b, 'capture_platform_binding', return_value=binding):
            result = validate(); references = result['loader_references']
            self.assertEqual(len(references), 5)
            logical = next(value for value in references if value['kind'] == 'xcode_logical_injection')
            self.assertFalse(logical['present_in_products'])
            positive('exact confirmed per-key SDK/system references; logical injection not asserted embedded')
            self.reject('external refs require selected platform binding', lambda: validate(bound=None))
            forged = copy.deepcopy(binding); forged['rpac']['sha256'] = 'restamped'
            self.reject('self-restamped platform binding rejected', lambda: validate(bound=forged))
            for label, change in [
                ('unknown DYLD key', lambda t: t['TestingEnvironmentVariables'].update(DYLD_UNAPPROVED='__TESTROOT__/Release-iphonesimulator')),
                ('bad macro', lambda t: t['TestingEnvironmentVariables'].update(DYLD_LIBRARY_PATH='__TESTROOT__/Release-iphonesimulator:__UNKNOWN__/iPhoneSimulator.platform/Developer/usr/lib')),
                ('extra component', lambda t: t['EnvironmentVariables'].update(DYLD_INSERT_LIBRARIES='/usr/lib/libRPAC.dylib:/outside/extra.dylib')),
                ('wrong library name', lambda t: t['TestingEnvironmentVariables'].update(DYLD_INSERT_LIBRARIES='__TESTHOST__/Frameworks/Other.dylib:/usr/lib/libRPAC.dylib')),
                ('wrong key', lambda t: t['EnvironmentVariables'].update(DYLD_FRAMEWORK_PATH='__PLATFORMS__/iPhoneSimulator.platform/Developer/Library/Frameworks')),
                ('escape', lambda t: t['TestingEnvironmentVariables'].update(DYLD_LIBRARY_PATH='__TESTROOT__/../../outside:__PLATFORMS__/iPhoneSimulator.platform/Developer/usr/lib')),
                ('duplicate component', lambda t: t['EnvironmentVariables'].update(DYLD_INSERT_LIBRARIES='/usr/lib/libRPAC.dylib:/usr/lib/libRPAC.dylib'))]:
                mutant = copy.deepcopy(document); change(mutant['TestConfigurations'][0]['TestTargets'][0])
                self.reject('confirmed loader:' + label, lambda: validate(mutant))
            outside = Path(self.temp.name) / 'outside'; outside.mkdir()
            frameworks = platform / 'Developer/Library/Frameworks'; frameworks.rmdir(); frameworks.symlink_to(outside)
            self.reject('platform directory symlink escape', lambda: validate())
            frameworks.unlink(); frameworks.mkdir()
            (host / 'Frameworks').symlink_to(outside)
            self.reject('logical injection symlink escape', lambda: validate())
            (host / 'Frameworks').unlink(); (host / 'Frameworks').mkdir()
            logical_file = host / 'Frameworks/libXCTestBundleInject.dylib'; logical_file.write_bytes(b'WRONG LIBRARY')
            self.reject('present injection library mismatches selected SDK source', lambda: validate())
            logical_file.write_bytes(inject.read_bytes()); validate()
            positive('present injection is accepted only when exact selected SDK bytes agree; synthetic fixture')
            logical_file.unlink(); (host / 'Frameworks').rmdir()
            binding['rpac'] = {'path': '/usr/lib/libRPAC.dylib', 'kind': 'logical_system_reference', 'sha256': None}
            result = validate(); self.assertTrue(all(value['source']['sha256'] is None for value in result['loader_references'] if value['kind'] == 'system_reference'))
            positive('logical RPAC has no fabricated file hash and retains host-system identity')

    def test_selected_platform_capture_binds_actual_driver_sdk(self):
        developer = Path(self.temp.name) / 'Xcode.app/Contents/Developer'
        platform = developer / 'Platforms/iPhoneSimulator.platform'; sdk = platform / 'Developer/SDKs/iPhoneSimulator27.1.sdk'
        compiler = developer / 'Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc'
        for file in [compiler, developer.parent / 'version.plist', platform / 'Info.plist', sdk / 'SDKSettings.plist', platform / 'Developer/usr/lib/libXCTestBundleInject.dylib']:
            file.parent.mkdir(parents=True, exist_ok=True); file.write_bytes(b'SYNTHETIC SELECTED XCODE IDENTITY')
        def selected(command, **_):
            if command[-1] == '--show-sdk-platform-path': return str(platform) + '\n'
            if command[-1] == '--show-sdk-path': return str(sdk) + '\n'
            if command[-1] == 'swiftc': return str(compiler) + '\n'
            raise AssertionError(command)
        commands = '\n'.join('builtin-SwiftDriver -- ' + str(compiler) + ' -module-name ' + module + ' -sdk ' + str(sdk) for module in [b.NAME, b.HOST_NAME])
        with patch.object(b.subprocess, 'check_output', side_effect=selected):
            value = b.capture_platform_binding(commands)
            self.assertEqual(value['sdk'], str(sdk.resolve()))
            positive('selected Xcode platform file identities bind both actual driver compiler/SDK arguments; synthetic paths')
            self.reject('actual compiler differs from selected Xcode', lambda: b.capture_platform_binding(commands.replace(str(compiler), '/outside/swiftc')))
            self.reject('actual SDK differs from selected Xcode', lambda: b.capture_platform_binding(commands.replace('-sdk ' + str(sdk), '-sdk /outside/Other.sdk')))
            self.reject('missing one selected canonical driver', lambda: b.capture_platform_binding(commands.splitlines()[0]))

    def test_tree_bytes_mode_and_symlink(self):
        root = Path(self.temp.name) / 'products'
        root.mkdir(); f = root / 'binary'; f.write_bytes(b'synthetic')
        link = root / 'link'; link.symlink_to('binary')
        original = b.tree(root)
        f.write_bytes(b'changed'); self.assertNotEqual(b.tree(root), original); f.write_bytes(b'synthetic')
        f.chmod(0o755); self.assertNotEqual(b.tree(root), original); f.chmod(original['binary']['mode'])
        link.unlink(); link.symlink_to('other'); self.reject('broken symlink', lambda: b.tree(root))
        link.unlink(); external = Path(self.temp.name) / 'outside'; external.write_bytes(b'old')
        link.symlink_to(external); self.reject('external symlink before referent mutation', lambda: b.tree(root))
        external.write_bytes(b'changed'); self.reject('external symlink after referent mutation', lambda: b.tree(root))
        positive('product tree catches byte/mode/internal target changes; external links never accepted')

    def test_synthetic_never_enters_host_build_run(self):
        with patch.object(b.subprocess, 'run') as call, patch.object(b.shutil, 'copytree') as copytree:
            self.reject('synthetic build cannot execute', lambda: b.build(self.profile, 'synthetic'))
            self.reject('synthetic run cannot execute', lambda: b.run(self.profile, ['--check'], 'synthetic', 'slot', 'slot'))
            call.assert_not_called(); copytree.assert_not_called()

    def test_disk_and_protected_device_gates(self):
        with patch.object(b.shutil, 'disk_usage', return_value=type('D', (), {'free': 8 * 1024**3 - 1})()):
            self.reject('disk just below8GiB', lambda: b.require_disk(self.root))
        with patch.object(b.shutil, 'disk_usage', return_value=type('D', (), {'free': 8 * 1024**3})()):
            b.require_disk(self.root)
        positive('synthetic disk exact8GiB boundary')
        for prefix in b.PROTECTED:
            self.reject('protected device:' + prefix, lambda: b.require_device(prefix + '-0000'))

    def test_run_id_and_no_overwrite(self):
        for value in ['', '..', '../bad', '/absolute', 'a/b']:
            self.reject('unsafe run_id:' + value, lambda: b.safe_id(value))
        b.safe_id('20261023-safe_1'); positive('safe run_id')
        self.reject('fresh directory cannot overwrite existing', lambda: b.generate_project(self.root, Path(self.profile['scratch']), 'synthetic', True))

    def test_simulator_parser_and_forbidden_update(self):
        self.assertEqual(b.parse_run_args(['--check', '--only', 'P9']), {'check': True, 'only': 'P9', 'help': False})
        self.assertEqual(b.parse_run_args(['--only', '--check', '--only', 'P9'])['check'], False)
        self.assertEqual(b.parse_run_args(['--only'])['only'], None)
        self.assertTrue(b.parse_run_args(['--check', '--help'])['help'])
        positive('parser preserves consumed values/missing only/help ordering')
        for args in [['--update-golden'], ['--root', 'elsewhere'], ['--backend', 'macos'], ['--unknown']]:
            self.reject('forbidden or unknown args:' + repr(args), lambda: b.parse_run_args(args))

    def report(self):
        ids = ['P%d' % i for i in range(1, 11)]
        return {'runner_status': 0, 'ordered_ids': ids,
                'bodies': {i: ['synthetic body; no model'] for i in ids},
                'comparisons': {i: {'matched': True, 'missing_golden': False} for i in ids}}

    def test_result_full_and_partial_are_distinct(self):
        report = self.report(); b.check_result(report, True, None)
        partial = {**report, 'ordered_ids': ['P9'], 'bodies': {'P9': report['bodies']['P9']}, 'comparisons': {'P9': report['comparisons']['P9']}}
        b.check_result(partial, True, 'P9')
        positive('synthetic full and explicit partial checks accepted separately')
        self.reject('partial cannot count as full', lambda: b.check_result(partial, True, None))

    def test_result_status_and_completeness_failures(self):
        for code in [1, 2, 3, -15, None, False]:
            report = self.report(); report['runner_status'] = code
            self.reject('canonical nonzero/invalid status:' + repr(code), lambda: b.check_result(report, True, None))
        for label, mutate in [
            ('missing Pn', lambda r: r['ordered_ids'].pop()),
            ('duplicate Pn', lambda r: r['ordered_ids'].__setitem__(1, 'P1')),
            ('wrong order', lambda r: r['ordered_ids'].reverse()),
            ('missing body', lambda r: r['bodies'].pop('P1')),
            ('empty body', lambda r: r['bodies'].__setitem__('P1', [])),
            ('missing comparison', lambda r: r['comparisons'].pop('P1')),
            ('golden mismatch', lambda r: r['comparisons']['P1'].update({'matched': False})),
            ('golden missing', lambda r: r['comparisons']['P1'].update({'missing_golden': True})),
            ('boolean spoof', lambda r: r['comparisons']['P1'].update({'matched': 1}))]:
            report = self.report(); mutate(report)
            self.reject(label, lambda: b.check_result(report, True, None))

    def test_transport_and_runtime_identity_controls(self):
        request = {'run_id': 'synthetic', 'source_sha256': {'source': '00'}, 'inputs_sha256': {'input': '11'}, 'arguments': ['--check']}
        report = {**self.report(), 'backend': 'ios-simulator', 'run_id': 'synthetic', 'actual_source_sha256': request['source_sha256'], 'actual_input_sha256': request['inputs_sha256'], 'arguments': request['arguments'], 'test_module_type': b.NAME + '.CanonicalAilabTests'}
        b.validate_execution({'exit': 0}, report, request, False); positive('synthetic transport+runtime identity positive')
        self.reject('missing exported report cannot become success', lambda: b.validate_execution({'exit': 0}, {}, request, False))
        for code in [65, 3, -15, None]:
            self.reject('transport nonzero/unknown:' + repr(code), lambda: b.validate_execution({'exit': code}, report, request, False))
        for key in ['backend', 'run_id', 'actual_source_sha256', 'actual_input_sha256', 'arguments', 'test_module_type']:
            wrong = dict(report); wrong[key] = 'changed'
            self.reject('runtime identity:' + key, lambda: b.validate_execution({'exit': 0}, wrong, request, False))
        preflight = {k: report[k] for k in ['backend','run_id','actual_source_sha256','actual_input_sha256','arguments','test_module_type']}
        preflight.update({'preflight_only': True, 'model_requests': 0, 'ordered_ids': []})
        b.validate_execution({'exit': 0}, preflight, request, True); positive('synthetic preflight0 distinct from full')
        self.reject('preflight cannot become real full', lambda: b.validate_execution({'exit': 0}, preflight, request, False))
        preflight['model_requests'] = False
        self.reject('boolean cannot claim0requests', lambda: b.validate_execution({'exit': 0}, preflight, request, True))
        preflight['model_requests'] = 1
        self.reject('preflight with model request', lambda: b.validate_execution({'exit': 0}, preflight, request, True))

    def test_real_child_exit_and_signal_are_not_success(self):
        for label, code, expected in [('exit7', 'import sys;print("synthetic child");sys.exit(7)', 7),
                                      ('SIGTERM', 'import os,signal;os.kill(os.getpid(),signal.SIGTERM)', -signal.SIGTERM)]:
            log = Path(self.temp.name) / (label + '.log')
            record = b.execute([sys.executable, '-c', code], log)
            self.assertEqual(record['exit'], expected)
            self.assertEqual(b.load(str(log)+'.command.json')['exit'], expected)
            positive('real synthetic child:' + label + ' recorded nonzero')
        log = Path(self.temp.name) / 'missing.log'
        self.reject('real child startup failure', lambda: b.execute(['/not-existing-ailab-synthetic-program'], log))
        self.assertIsNone(b.load(str(log)+'.command.json')['exit'])
        self.assertEqual(b.load(str(log)+'.command.json')['exception'], 'FileNotFoundError')
        self.assertEqual(b.RunFailure('signal', -15).code, 143)

    def test_keyboard_interrupt_still_records_unknown_exit(self):
        log = Path(self.temp.name) / 'interrupt.log'
        with patch.object(b.subprocess, 'run', side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt): b.execute(['synthetic'], log)
        record = b.load(str(log)+'.command.json')
        self.assertIsNone(record['exit']); self.assertEqual(record['exception'], 'KeyboardInterrupt')
        positive('synthetic KeyboardInterrupt retains unknown non-success exit')

    def test_command_record_write_failure_preserves_interrupt(self):
        log = Path(self.temp.name) / 'record-write-fails.log'
        original = KeyboardInterrupt('synthetic original before failed sidecar')
        with patch.object(b.subprocess, 'run', side_effect=original), \
             patch.object(b, 'write', side_effect=PermissionError('synthetic sidecar failure')):
            with self.assertRaises(KeyboardInterrupt) as caught: b.execute(['synthetic'], log)
        self.assertIs(caught.exception, original)
        self.assertTrue(log.exists())
        positive('failed command sidecar preserves original interrupt instead of replacing it')

    def test_log_hash_failure_preserves_original_interrupt(self):
        log = Path(self.temp.name) / 'log-hash-unavailable.log'
        original = KeyboardInterrupt('synthetic interrupt before log hash failure')
        read_bytes = Path.read_bytes
        def fail_only_log(path):
            if path == log: raise OSError('synthetic log hash unavailable')
            return read_bytes(path)
        with patch.object(b.subprocess, 'run', side_effect=original), \
             patch.object(Path, 'read_bytes', fail_only_log):
            with self.assertRaises(KeyboardInterrupt) as caught: b.execute(['synthetic'], log)
        self.assertIs(caught.exception, original)
        record = b.load(str(log) + '.command.json')
        self.assertIsNone(record['exit']); self.assertIsNone(record['log_sha256'])
        self.assertEqual(record['log_sha256_error'], 'OSError')
        self.assertEqual(record['exception'], 'KeyboardInterrupt')
        positive('real log-read OSError control records unknown hash and preserves original interrupt')

    def test_reversible_source_proof_and_reject_mutants(self):
        record = reuse.check(ROOT)
        self.assertEqual(len(record['files']), 34)
        self.assertTrue(all(i['inverse_reconstructed_sha256'] == i['original_sha256'] for i in record['files'].values()))
        positive('actual34-file fixed-transform and inverse proof')
        original = reuse.old_bytes(ROOT, reuse.CANONICAL[0]).decode()
        self.reject('nonunique changed Main anchor', lambda: reuse.main_adapter(original.replace('struct AILab {', 'struct Changed {')))

    def test_run_interrupt_exports_report_and_rethrows_original(self):
        for error in [KeyboardInterrupt('synthetic control'), SystemExit(42)]:
            profile = copy.deepcopy(self.profile); profile['synthetic_fixture'] = False
            profile['host'] = {'app': '/synthetic-no-real-app', 'bundle_id': 'local.synthetic'}
            profile['build'] = {'metadata': {'sdkVersion': 'synthetic', 'swiftVersion': 'synthetic', 'architecture': 'arm64'}, 'xctestrun': '/synthetic-never-executed.xctestrun'}
            container = Path(self.temp.name) / ('container-' + type(error).__name__); container.mkdir()
            def fake_run(command, stdout=None, stderr=None, env=None):
                if command[0] == 'xcrun': return subprocess.CompletedProcess(command, 0)
                self.assertEqual(command[0], 'xcodebuild')
                run_id = env['TEST_RUNNER_PAYLOG_AILAB_RUN_ID']
                output = container / 'Documents/PayLogAilabSimulator' / run_id / 'output'; output.mkdir()
                (output / 'report.json').write_text(json.dumps({'synthetic_only': True, 'runner_status': 3}))
                raise error
            with patch.object(b, 'verify_build'), patch.object(b, 'require_disk'), \
                 patch.object(b.subprocess, 'check_output', return_value=str(container)), \
                 patch.object(b.subprocess, 'run', side_effect=fake_run):
                with self.assertRaises(type(error)) as caught:
                    b.run(profile, ['--check'], 'SYNTHETIC-DEVICE', 'synthetic-slot', 'synthetic-slot')
            self.assertIs(caught.exception, error)
            runs = sorted((Path(profile['scratch']) / 'runs').iterdir())
            directory = next(p for p in runs if (p / 'export/report.json').exists() and type(error).__name__ in b.load(p / 'acceptance.json')['exception'])
            acceptance = b.load(directory / 'acceptance.json')
            self.assertFalse(acceptance['accepted']); self.assertFalse(acceptance['full_10_of_10']); self.assertTrue(acceptance['interrupted'])
            self.assertIsNone(acceptance['xcode_exit']); self.assertEqual(acceptance['runner_status'], 3)
            self.assertEqual(acceptance['export_status'], 'exported')
            self.assertTrue(b.load(directory / 'export/report.json')['synthetic_only'])
            self.assertEqual(b.load(directory / 'xcodebuild.log.command.json')['exception'], type(error).__name__)
            positive('complete run catchable interrupt exports and rethrows identical ' + type(error).__name__)

    def test_interrupt_cleanup_failure_does_not_mask_original(self):
        profile = copy.deepcopy(self.profile); profile['synthetic_fixture'] = False
        profile['host'] = {'app': '/synthetic-no-real-app', 'bundle_id': 'local.synthetic'}
        profile['build'] = {'metadata': {}, 'xctestrun': '/synthetic'}
        container = Path(self.temp.name) / 'failed-export-container'; container.mkdir()
        original = KeyboardInterrupt('original synthetic interrupt')
        def fake_run(command, stdout=None, stderr=None, env=None):
            if command[0] == 'xcrun': return subprocess.CompletedProcess(command, 0)
            output = container / 'Documents/PayLogAilabSimulator' / env['TEST_RUNNER_PAYLOG_AILAB_RUN_ID'] / 'output'
            output.mkdir(); (output / 'report.json').write_text('{"synthetic_only":true}')
            raise original
        with patch.object(b, 'verify_build'), patch.object(b, 'require_disk'), \
             patch.object(b.subprocess, 'check_output', return_value=str(container)), \
             patch.object(b.subprocess, 'run', side_effect=fake_run), \
             patch.object(b.shutil, 'copytree', side_effect=PermissionError('synthetic denied export')):
            with self.assertRaises(KeyboardInterrupt) as caught:
                b.run(profile, ['--check'], 'SYNTHETIC-DEVICE', 'synthetic', 'synthetic')
        self.assertIs(caught.exception, original)
        directory = next((Path(profile['scratch']) / 'runs').iterdir())
        acceptance = b.load(directory / 'acceptance.json')
        self.assertFalse(acceptance['accepted']); self.assertTrue(acceptance['interrupted'])
        self.assertEqual(acceptance['export_status'], 'failed')
        self.assertTrue(acceptance['export_errors'])
        positive('cleanup export failure records failed/unknown evidence and preserves original interrupt')

    def test_fixed_source_rejects_coherent_restamp_real_audit(self):
        head = subprocess.check_output(['git', '--no-replace-objects', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        source = Path(self.temp.name) / 'approved-snapshot'
        for relative in b.SOURCE_PATHS:
            p = source / relative; p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(subprocess.check_output(['git', '--no-replace-objects', 'show', head + ':' + relative], cwd=ROOT))
        profile = b.generate_project(source, Path(self.temp.name) / 'approved-project', head, False)
        path = Path(self.temp.name) / 'audit-profile.json'; b.write(path, profile)
        command = [sys.executable, str(ROOT / 'scripts/ailab/sim-golden/backend.py'), 'audit', '--profile', str(path)]
        env = dict(os.environ, PYTHONDONTWRITEBYTECODE='1')
        approved = subprocess.run(command, capture_output=True, text=True, env=env)
        self.assertEqual(approved.returncode, 0, approved.stderr)
        positive('real audit CLI approved Git snapshot, no mocked source gate')
        relative = 'finance/Services/AssistantRouter.swift'
        original = (source / relative).read_bytes()
        self.assertEqual(original.count(b'static let temperature: Double = 0'), 1)
        (source / relative).write_bytes(original.replace(b'static let temperature: Double = 0', b'static let temperature: Double = 0.75'))
        profile['source_sha256'][relative] = b.digest((source / relative).read_bytes())
        generated = Path(profile['scratch']) / 'GeneratedEntry.swift'; generated.write_text(b.entry_text(profile['source_sha256']))
        profile['entry_sha256'] = b.digest(generated.read_bytes())
        for declared_head in [head, 'this-is-not-a-git-commit']:
            profile['source_head'] = declared_head; b.write(path, profile)
            result = subprocess.run(command, capture_output=True, text=True, env=env)
            self.assertEqual(result.returncode, 2, result.stderr)
            CONTROLS.append({'control': 'real audit coherent temperature0.75/all stamps with head=' + declared_head, 'result': 'rejected_as_expected', 'actual_exit': result.returncode})

    def test_actual_dispatch_errors_and_help_never_compile(self):
        script = str(ROOT / 'scripts/ailab/run.sh')
        env = dict(os.environ, AILAB_PYTHON=sys.executable)
        env.pop('AILAB_SIM_PROFILE', None)
        for arguments, code in [(['--backend'], 2), (['--backend', 'invalid'], 2),
                                (['--backend', 'ios-simulator', '--help'], 0),
                                (['--backend', 'ios-simulator', '--update-golden'], 2),
                                (['--backend', 'ios-simulator', '--check'], 2)]:
            record = subprocess.run(['/bin/bash', script] + arguments, capture_output=True, text=True, env=env)
            self.assertEqual(record.returncode, code, record.stderr)
            positive('actual zero-model dispatch:' + repr(arguments) + ' exit' + str(code))

    def test_shell_default_mac_forwarding_without_compilation(self):
        # Only a synthetic cache executable is allowed; xcrun is replaced by a rejecting stub.
        lab = Path(self.temp.name) / 'macfixture/scripts/ailab'; lab.mkdir(parents=True)
        repo = lab.parents[1]
        for relative in reuse.PRODUCTION:
            p = repo / relative; p.parent.mkdir(parents=True, exist_ok=True); p.write_text('// synthetic\n')
        (lab / 'Sources').mkdir(); (lab / 'Sources/Placeholder.swift').write_text('// synthetic\n')
        (lab / '.build').mkdir()
        fake = lab / '.build/ailab'
        fake.write_text('#!' + sys.executable + '\nimport sys,json\nprint(json.dumps(sys.argv[1:]))\nsys.exit(17)\n')
        fake.chmod(0o755); os.utime(fake, (2000000000, 2000000000))
        tools = Path(self.temp.name) / 'fake-tools'; tools.mkdir()
        blocker = tools / 'xcrun'; blocker.write_text('#!/bin/sh\necho UNEXPECTED_COMPILATION_BLOCKED >&2\nexit 97\n'); blocker.chmod(0o755)
        old = lab / 'old.sh'; new = lab / 'new.sh'
        old.write_bytes(reuse.old_bytes(ROOT, 'scripts/ailab/run.sh')); new.write_bytes((ROOT / 'scripts/ailab/run.sh').read_bytes())
        env = dict(os.environ, PATH=str(tools)+os.pathsep+os.environ['PATH'], FORCE_REBUILD='0')
        for args in [[], ['--check'], ['--only', 'P 9', '--root', 'path with spaces'], ['--only'], ['--check', '--help']]:
            prior = subprocess.run(['/bin/bash', str(old)] + args, capture_output=True, text=True, env=env)
            after = subprocess.run(['/bin/bash', str(new)] + args, capture_output=True, text=True, env=env)
            explicit = subprocess.run(['/bin/bash', str(new), '--backend', 'macos'] + args, capture_output=True, text=True, env=env)
            self.assertEqual(prior.returncode, 17); self.assertEqual(prior.stdout, after.stdout); self.assertEqual(after.returncode, 17)
            self.assertEqual(prior.stdout, explicit.stdout); self.assertEqual(explicit.returncode, 17)
        positive('real bash synthetic cache default/explicit mac argv forwarding; no compiler allowed')


if __name__ == '__main__':
    output = None
    if '--output' in sys.argv:
        index = sys.argv.index('--output'); output = Path(sys.argv[index+1]); del sys.argv[index:index+2]
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(OfflineControls)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if output:
        b.write(output, {'kind': 'actual Python/synthetic/static controls; no Swift/build/simulator/model execution',
                         'tests_run': result.testsRun, 'failures': len(result.failures), 'errors': len(result.errors),
                         'controls': CONTROLS, 'builds': 0, 'simulator_operations': 0, 'model_requests': 0, 'real_probes': 0})
    sys.exit(0 if result.wasSuccessful() else 1)
