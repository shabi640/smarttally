#!/usr/bin/env python3
"""Explicit simulator I/O backend. No probes, model calls, or scoring live here."""
import argparse
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import shlex
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from verify_reuse import BASE, CANONICAL, CORPUS, GOLDEN, PRODUCTION, check as check_reuse

NAME = 'PayLogAilabSimulatorTests'
BUNDLE_ID = 'local.paylog.ailab.simulatortests'
HOST_NAME = 'PayLogAilabSimulatorHost'
HOST_BUNDLE_ID = 'local.paylog.ailab.simulatorhost'
TOOL = Path(__file__).resolve().parent
TRUSTED_ROOT = TOOL.parents[2]
TOOLS = ['scripts/ailab/sim-golden/' + n for n in
         ('backend.py', 'verify_reuse.py', 'Entry.swift.txt', 'test_backend.py', 'README.md', 'HostApp.swift.txt')]
SOURCE_PATHS = CANONICAL + PRODUCTION + CORPUS + GOLDEN + ['scripts/ailab/run.sh'] + TOOLS
PROTECTED = ('57C7767C', '2A2CC785', '4F430A5F', '83CF1E18', '50FAE892', '3CFCDA5B',
             'F05A6900', '47924517', '055A7B94', '0C3ECAD5', '044CCE11', 'F8ACC1FE', 'B4D61A6A')


def require_disk(path):
    require(shutil.disk_usage(path).free >= 8 * 1024**3, 'disk free below8GiB')


def require_device(udid):
    require(udid and udid.upper().split('-')[0] not in PROTECTED, 'protected/missing simulator')


def entry_text(stamps):
    encoded = base64.b64encode(json.dumps(stamps, sort_keys=True).encode()).decode()
    template = (TOOL / 'Entry.swift.txt').read_text()
    require(template.count('__COMPILED_SOURCE_JSON_BASE64__') == 1, 'entry identity marker')
    return template.replace('__COMPILED_SOURCE_JSON_BASE64__', encoded)


def scheme_text():
    def reference(name, target, suffix):
        return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{name}.{suffix}" BlueprintName="{name}" ReferencedContainer="container:{NAME}.xcodeproj"/>'
    test = reference(NAME, 'A00000000000000000000006', 'xctest')
    host = reference(HOST_NAME, 'A00000000000000000000020', 'app')
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3"><BuildAction parallelizeBuildables="NO" buildImplicitDependencies="NO"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">{host}</BuildActionEntry><BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">{test}</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES"><MacroExpansion>{host}</MacroExpansion><Testables><TestableReference skipped="NO">{test}<SelectedTests><Test Identifier="CanonicalAilabTests/runCanonical()"/></SelectedTests></TestableReference></Testables></TestAction></Scheme>\n'''


def digest(data):
    return hashlib.sha256(data).hexdigest()


def load(path):
    return json.loads(Path(path).read_text())


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def file_hashes(root, paths):
    return {p: digest((Path(root) / p).read_bytes()) for p in paths}


def verify_files(root, expected):
    require(file_hashes(root, expected) == expected, 'actual file identity changed: ' + str(root))


def tree(root):
    root = Path(root)
    require(root.is_dir(), 'missing tree: ' + str(root))
    result = {}
    for p in sorted(root.rglob('*')):
        relative = p.relative_to(root).as_posix()
        if p.is_symlink():
            try:
                referent = p.resolve(strict=True)
            except (OSError, RuntimeError) as error:
                raise ValueError('broken/cyclic product symlink: ' + str(p)) from error
            require(referent.is_relative_to(root.resolve()), 'out-of-tree product symlink: ' + str(p))
            result[relative] = {'kind': 'symlink', 'target': os.readlink(p)}
        elif p.is_file():
            result[relative] = {'kind': 'file', 'bytes': p.stat().st_size,
                                'sha256': digest(p.read_bytes()), 'mode': p.stat().st_mode & 0o777}
        elif p.is_dir():
            result[relative] = {'kind': 'directory'}
        else:
            raise ValueError('unsupported tree member: ' + str(p))
    return result


def safe_id(value):
    require(value and value not in ('.', '..') and all(c.isalnum() or c in '-_' for c in value), 'unsafe run_id')
    return value


def project_text(root, entry):
    sources = [str(Path(root) / p) for p in CANONICAL + PRODUCTION] + [str(entry)]
    host_sources = [str(Path(entry).parent / 'GeneratedHostApp.swift')]
    ident = lambda value: hashlib.sha256(value.encode()).hexdigest()[:24].upper()
    q = lambda value: json.dumps(value, ensure_ascii=False)
    objects, files, test_builds, host_builds = [], [], [], []
    for source in sources + host_sources:
        f, b = ident('file:' + source), ident('build:' + source)
        files.append(f)
        (test_builds if source in sources else host_builds).append(b)
        objects += [f'{f} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {q(source)}; sourceTree = "<absolute>"; }};',
                    f'{b} = {{isa = PBXBuildFile; fileRef = {f}; }};']
    objects += [
        'A00000000000000000000001 = {isa = PBXGroup; children = (' + ','.join(files) + ', A00000000000000000000002); sourceTree = "<group>"; };',
        'A00000000000000000000002 = {isa = PBXGroup; children = (A00000000000000000000003,A00000000000000000000021); name = Products; sourceTree = "<group>"; };',
        f'A00000000000000000000003 = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = {NAME}.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};',
        f'A00000000000000000000021 = {{isa = PBXFileReference; explicitFileType = wrapper.application; path = {HOST_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};',
        'A00000000000000000000004 = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ','.join(test_builds) + '); runOnlyForDeploymentPostprocessing = 0; };',
        'A00000000000000000000022 = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ','.join(host_builds) + '); runOnlyForDeploymentPostprocessing = 0; };',
        'A00000000000000000000005 = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };',
        'A00000000000000000000023 = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };',
        f'A00000000000000000000006 = {{isa = PBXNativeTarget; buildConfigurationList = A00000000000000000000009; buildPhases = (A00000000000000000000004,A00000000000000000000005); buildRules = (); dependencies = (A00000000000000000000026); name = {NAME}; productName = {NAME}; productReference = A00000000000000000000003; productType = "com.apple.product-type.bundle.unit-test"; }};',
        f'A00000000000000000000020 = {{isa = PBXNativeTarget; buildConfigurationList = A00000000000000000000024; buildPhases = (A00000000000000000000022,A00000000000000000000023); buildRules = (); dependencies = (); name = {HOST_NAME}; productName = {HOST_NAME}; productReference = A00000000000000000000021; productType = "com.apple.product-type.application"; }};',
        'A00000000000000000000026 = {isa = PBXTargetDependency; target = A00000000000000000000020; targetProxy = A00000000000000000000027; };',
        f'A00000000000000000000027 = {{isa = PBXContainerItemProxy; containerPortal = A00000000000000000000007; proxyType = 1; remoteGlobalIDString = A00000000000000000000020; remoteInfo = {HOST_NAME}; }};',
        'A00000000000000000000007 = {isa = PBXProject; attributes = {LastUpgradeCheck = 2700; TargetAttributes = {A00000000000000000000006 = {TestTargetID = A00000000000000000000020; }; }; }; buildConfigurationList = A00000000000000000000008; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en,Base); mainGroup = A00000000000000000000001; productRefGroup = A00000000000000000000002; projectDirPath = ""; projectRoot = ""; targets = (A00000000000000000000020,A00000000000000000000006); };',
        'A00000000000000000000008 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000010); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };',
        'A00000000000000000000009 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000011); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };',
        'A00000000000000000000024 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000025); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };',
        'A00000000000000000000010 = {isa = XCBuildConfiguration; buildSettings = {}; name = Release; };']
    common = 'ARCHS = arm64; ONLY_ACTIVE_ARCH = YES; SDKROOT = iphonesimulator; SUPPORTED_PLATFORMS = iphonesimulator; IPHONEOS_DEPLOYMENT_TARGET = 27.0; SWIFT_VERSION = 5.0; SWIFT_OPTIMIZATION_LEVEL = "-O"; DEVELOPMENT_TEAM = ""; CODE_SIGNING_ALLOWED = NO; GENERATE_INFOPLIST_FILE = YES;'
    objects += [f'''A00000000000000000000011 = {{isa = XCBuildConfiguration; buildSettings = {{
{common}
PRODUCT_NAME = {NAME}; PRODUCT_MODULE_NAME = {NAME}; PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
TEST_HOST = "$(BUILT_PRODUCTS_DIR)/{HOST_NAME}.app/{HOST_NAME}"; BUNDLE_LOADER = "$(TEST_HOST)";
}}; name = Release; }};''', f'''A00000000000000000000025 = {{isa = XCBuildConfiguration; buildSettings = {{
{common}
PRODUCT_NAME = {HOST_NAME}; PRODUCT_MODULE_NAME = {HOST_NAME}; PRODUCT_BUNDLE_IDENTIFIER = {HOST_BUNDLE_ID};
ENABLE_DEBUG_DYLIB = NO; TARGETED_DEVICE_FAMILY = 1;
INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES;
}}; name = Release; }};''']
    return '// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n' + '\n'.join(objects) + '\n}; rootObject = A00000000000000000000007; }\n', sources, host_sources


def prepare(root, scratch):
    root = Path(root).resolve()
    check_reuse(root)
    head = subprocess.check_output(['git', '--no-replace-objects', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    return generate_project(root, scratch, head)


def generate_project(root, scratch, head, synthetic_fixture=False):
    root, scratch = Path(root).resolve(), Path(scratch).resolve()
    require(not scratch.exists(), 'scratch already exists; no overwrite')
    stamps = file_hashes(root, SOURCE_PATHS)
    scratch.mkdir(parents=True)
    entry = scratch / 'GeneratedEntry.swift'
    entry.write_text(entry_text(stamps))
    project = scratch / (NAME + '.xcodeproj')
    project.mkdir()
    host_entry = scratch / 'GeneratedHostApp.swift'
    host_entry.write_text((TOOL / 'HostApp.swift.txt').read_text())
    text, sources, host_sources = project_text(root, entry)
    (project / 'project.pbxproj').write_text(text)
    scheme = project / 'xcshareddata/xcschemes' / (NAME + '.xcscheme')
    scheme.parent.mkdir(parents=True)
    scheme.write_text(scheme_text())
    # Xcode 27.1 created exactly these four empty directories in the first real build.
    for relative in ['project.xcworkspace', 'project.xcworkspace/xcshareddata',
                     'project.xcworkspace/xcshareddata/swiftpm', 'project.xcworkspace/xcshareddata/swiftpm/configuration']:
        directory = project / relative
        directory.mkdir()
        directory.chmod(0o777)
    ET.parse(scheme)
    profile = {'version': 1, 'source_root': str(root), 'scratch': str(scratch),
               'source_head': head, 'source_list_baseline': BASE, 'source_sha256': stamps,
               'inputs_sha256': file_hashes(root, CORPUS + GOLDEN),
               'compiled_inputs': sources, 'host_compiled_inputs': host_sources,
               'host_entry_sha256': digest(host_entry.read_bytes()), 'entry_sha256': digest(entry.read_bytes()),
               'host_identity': {'target': HOST_NAME, 'module': HOST_NAME, 'bundle_id': HOST_BUNDLE_ID, 'source_count': 1},
               'project_tree': tree(project), 'host': None, 'build': None,
               'synthetic_fixture': synthetic_fixture,
               'identity': {'project': NAME, 'target': NAME, 'module': NAME, 'scheme': NAME,
                            'bundle_id': BUNDLE_ID, 'team': '', 'code_signing_allowed': 'NO',
                            'sdk': 'iphonesimulator', 'arch': 'arm64', 'deployment': '27.0', 'optimization': '-O'},
               'warning': 'UNBUILT; real one-source host target; generation/identity audit is not host/model acceptance'}
    write(scratch / 'profile.json', profile)
    return profile


def verify_fixed_source(profile):
    # Git identity and the approved mechanical baseline are independent of profile stamps.
    head = subprocess.check_output(['git', '--no-replace-objects', 'rev-parse', 'HEAD'], cwd=TRUSTED_ROOT, text=True).strip()
    require(profile['source_head'] == head, 'source_head does not match the executing tool Git commit')
    root = Path(profile['source_root'])
    proof = check_reuse(root, git_root=TRUSTED_ROOT)
    for relative in SOURCE_PATHS:
        approved = subprocess.check_output(['git', '--no-replace-objects', 'show', head + ':' + relative], cwd=TRUSTED_ROOT)
        require((TRUSTED_ROOT / relative).read_bytes() == approved, 'executing tool/source tree is not frozen: ' + relative)
        require((root / relative).read_bytes() == approved, 'source does not equal approved Git bytes: ' + relative)
    return {'head': head, 'source_list_baseline': BASE, 'inverse_files': len(proof['files'])}


def verify_profile(profile):
    root, scratch = Path(profile['source_root']), Path(profile['scratch'])
    verify_fixed_source(profile)
    require(profile['source_list_baseline'] == BASE, 'source-list baseline drift; explicit refreeze required')
    require(set(profile['source_sha256']) == set(SOURCE_PATHS), 'source whitelist changed')
    verify_files(root, profile['source_sha256'])
    require(profile['inputs_sha256'] == file_hashes(root, CORPUS + GOLDEN), 'input whitelist or identity changed')
    require((scratch / 'GeneratedEntry.swift').read_text() == entry_text(profile['source_sha256']), 'generated entry is not current template/identity')
    project = scratch / (NAME + '.xcodeproj')
    require((project / 'project.pbxproj').read_text() == project_text(root, scratch / 'GeneratedEntry.swift')[0], 'project is not exact approved generator output')
    require((project / 'xcshareddata/xcschemes' / (NAME + '.xcscheme')).read_text() == scheme_text(), 'scheme changed')
    require(digest((scratch / 'GeneratedEntry.swift').read_bytes()) == profile['entry_sha256'], 'generated entry changed')
    require(tree(scratch / (NAME + '.xcodeproj')) == profile['project_tree'], 'external project changed')
    expected = [str(root / p) for p in CANONICAL + PRODUCTION] + [str(scratch / 'GeneratedEntry.swift')]
    require(profile['compiled_inputs'] == expected, 'compile membership changed')
    host_entry = scratch / 'GeneratedHostApp.swift'
    require(profile['host_compiled_inputs'] == [str(host_entry)], 'host must compile exactly its one approved source')
    require(host_entry.read_text() == (TOOL / 'HostApp.swift.txt').read_text() and digest(host_entry.read_bytes()) == profile['host_entry_sha256'], 'generated host source changed')
    require(profile['host_identity'] == {'target': HOST_NAME, 'module': HOST_NAME, 'bundle_id': HOST_BUNDLE_ID, 'source_count': 1}, 'native host identity changed')
    require(profile['identity'] == {'project': NAME, 'target': NAME, 'module': NAME, 'scheme': NAME,
            'bundle_id': BUNDLE_ID, 'team': '', 'code_signing_allowed': 'NO', 'sdk': 'iphonesimulator',
            'arch': 'arm64', 'deployment': '27.0', 'optimization': '-O'}, 'scratch identity changed')


def native_host_path(profile):
    return Path(profile['scratch']) / 'DerivedData/Build/Products/Release-iphonesimulator' / (HOST_NAME + '.app')


def exact_defined_symbols(symbols, demangled, architectures, module, expected):
    require(architectures == ['arm64'], 'executable is not arm64-only')
    raw, pretty = symbols.splitlines(), demangled.splitlines()
    require(len(raw) == len(pretty), 'demangle output does not pair with defined symbols')
    prefix = '_$s' + str(len(module)) + module
    matches = [value for original, value in zip(raw, pretty) if original.startswith(prefix) and value in expected]
    require(len(matches) == len(expected) and set(matches) == set(expected), 'defined exact module/type/entry symbols missing or duplicated: ' + module)
    return {'architectures': architectures, 'symbol_sha256': digest(symbols.encode()),
            'demangled_sha256': digest(demangled.encode()), 'exact_defined_symbols': sorted(set(matches))}


def validate_host_symbols(symbols, architectures, demangled=''):
    qualified = HOST_NAME + '.' + HOST_NAME + 'App'
    value = exact_defined_symbols(symbols, demangled, architectures, HOST_NAME,
        ['nominal type descriptor for ' + qualified,
         'protocol conformance descriptor for ' + qualified + ' : SwiftUI.App in ' + HOST_NAME])
    return {**value, 'module': HOST_NAME, 'application_type': HOST_NAME + 'App'}


def inspect_defined_symbols(executable, validator):
    symbols = subprocess.check_output(['/usr/bin/nm', '-jU', str(executable)], text=True)
    demangled = subprocess.check_output(['/usr/bin/xcrun', 'swift-demangle'], input=symbols, text=True)
    architectures = subprocess.check_output(['/usr/bin/lipo', '-archs', str(executable)], text=True).split()
    tool = Path(subprocess.check_output(['/usr/bin/xcrun', '--find', 'swift-demangle'], text=True).strip()).resolve()
    return {**validator(symbols, architectures, demangled),
            'demangler': {'path': str(tool), 'sha256': digest(tool.read_bytes())}}


def inspect_host_executable(executable):
    return inspect_defined_symbols(executable, validate_host_symbols)


def capture_built_host(profile, slot):
    app = native_host_path(profile).resolve()
    require(app.is_relative_to(Path(profile['scratch']).resolve()), 'native host build escapes scratch')
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == HOST_BUNDLE_ID and info.get('CFBundleExecutable') == HOST_NAME
            and info.get('CFBundlePackageType') == 'APPL', 'actual native host identity differs')
    module = inspect_host_executable(app / HOST_NAME)
    return {'allocation': slot, 'kind': 'built-native', 'app': str(app), 'bundle_id': HOST_BUNDLE_ID,
            'executable': HOST_NAME, 'executable_sha256': digest((app / HOST_NAME).read_bytes()),
            'info_sha256': digest((app / 'Info.plist').read_bytes()), 'tree': tree(app), 'module': module}


def verify_host(profile):
    host = profile['host']
    require(host is not None and host['kind'] == 'built-native', 'no verified native host build')
    app = native_host_path(profile).resolve()
    require(app.is_relative_to(Path(profile['scratch']).resolve()) and Path(host['app']).resolve() == app, 'host escapes the exact native Products location')
    require(host['bundle_id'] == HOST_BUNDLE_ID and host['executable'] == HOST_NAME, 'host identity changed')
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == HOST_BUNDLE_ID and info.get('CFBundleExecutable') == HOST_NAME and info.get('CFBundlePackageType') == 'APPL', 'actual native host Info identity changed')
    require(digest((app / HOST_NAME).read_bytes()) == host['executable_sha256'], 'host executable changed')
    require(digest((app / 'Info.plist').read_bytes()) == host['info_sha256'], 'host Info changed')
    require(tree(app) == host['tree'], 'native host Products changed')
    require(inspect_host_executable(app / HOST_NAME) == host['module'], 'actual native host module changed')


def compilation_inputs(profile, log_text):
    intermediate = Path(profile['scratch']) / 'DerivedData/Build/Intermediates.noindex'
    result = {}
    for module, expected in [(NAME, profile['compiled_inputs']), (HOST_NAME, profile['host_compiled_inputs'])]:
        files = list(intermediate.rglob(module + '.SwiftFileList'))
        require(len(files) == 1 and files[0].resolve().is_relative_to(intermediate.resolve()), 'missing/ambiguous actual Swift input list for ' + module)
        actual = [str(Path(value).resolve()) for value in shlex.split(files[0].read_text())]
        approved = [str(Path(value).resolve()) for value in expected]
        require(len(actual) == len(set(actual)) and sorted(actual) == sorted(approved), 'actual compiler input membership differs for ' + module)
        matches, invocations = [], []
        for line in log_text.splitlines():
            try: tokens = shlex.split(line)
            except ValueError: continue
            if '-module-name' not in tokens: continue
            index = tokens.index('-module-name')
            if index + 1 >= len(tokens) or tokens[index + 1] != module: continue
            require(not any(value in ('-filelist', '-primary-filelist') or value.startswith(('-filelist=', '-primary-filelist='))
                            for value in tokens), 'unverified compiler source-list input for ' + module)
            used = [Path(value[1:]).resolve() for value in tokens if value.startswith('@')]
            direct = [str(Path(value).resolve()) for value in tokens if value.endswith('.swift')]
            if not used and not direct: continue
            # Inspect every source-bearing invocation, including jobs without our expected filelist.
            require(all(value in approved for value in direct), 'additional direct compiler source for ' + module)
            require(not used or used == [files[0].resolve()], 'additional compiler response input for ' + module)
            role = tokens[0]
            if role in ('builtin-SwiftDriver', 'builtin-Swift-Compilation-Requirements', 'builtin-Swift-Compilation'):
                require(len(tokens) > 2 and tokens[1] == '--' and Path(tokens[2]).name == 'swiftc', 'malformed known Swift wrapper for ' + module)
                require(used and not direct, 'known Swift wrapper must consume only the approved response for ' + module)
                compiler = str(Path(tokens[2]).resolve())
            else:
                require(Path(role).name == 'swift-frontend' and direct and not used, 'unknown source-bearing compiler wrapper for ' + module)
                role, compiler = 'swift-frontend', str(Path(tokens[0]).resolve())
            command_sha = digest(line.encode())
            invocations.append({'command_sha256': command_sha, 'direct_sources': direct,
                                'response_files': [str(value) for value in used], 'role': role, 'compiler': compiler})
            if role == 'builtin-SwiftDriver': matches.append(command_sha)
        require(len(matches) == 1, 'actual module compiler invocation not uniquely bound to input list: ' + module)
        driver = next(value for value in invocations if value['role'] == 'builtin-SwiftDriver')
        wrapped = [value for value in invocations if value['role'] != 'swift-frontend']
        require(len({value['role'] for value in wrapped}) == len(wrapped), 'duplicate compiler wrapper role for ' + module)
        require(all(value['compiler'] == driver['compiler'] for value in wrapped), 'compiler child differs from canonical swiftc for ' + module)
        result[module] = {'source_paths': actual, 'file_list': str(files[0]), 'file_list_sha256': digest(files[0].read_bytes()),
                          'compiler_command_sha256': matches[0], 'source_invocations': invocations}
    return result


def execute(command, log, env=None):
    started = time.time()
    record = {'command': command, 'exit': None, 'started_utc': datetime.datetime.now(datetime.timezone.utc).isoformat()}
    log = Path(log)
    active_error = None
    require(not log.exists(), 'command log exists; no overwrite')
    try:
        with log.open('xb') as handle:
            record['exit'] = subprocess.run(command, stdout=handle, stderr=subprocess.STDOUT, env=env).returncode
    except BaseException as error:
        active_error = error
        record['exception'] = type(error).__name__
        raise
    finally:
        log_hash, hash_failure = None, None
        try:
            if log.exists(): log_hash = digest(log.read_bytes())
        except BaseException as error:
            hash_failure = error
            record['log_sha256_error'] = type(error).__name__
        record.update({'seconds': time.time() - started, 'log': str(log), 'log_sha256': log_hash})
        try:
            write(log.with_suffix(log.suffix + '.command.json'), record)
        except BaseException as error:
            if active_error is None and hash_failure is None: raise
            print('command record write failed: ' + type(error).__name__ + ' at ' + str(log), file=sys.stderr)
        if active_error is None and hash_failure is not None: raise hash_failure
    return record


def validate_module_symbols(symbols, architectures, demangled=''):
    qualified = NAME + '.CanonicalAilabTests'
    return exact_defined_symbols(symbols, demangled, architectures, NAME,
        ['nominal type descriptor for ' + qualified, qualified + '.runCanonical() async throws -> ()'])


def inspect_test_executable(executable):
    return inspect_defined_symbols(executable, validate_module_symbols)


def capture_platform_binding(log_text=None):
    platform = Path(subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-platform-path'], text=True).strip()).resolve()
    sdk = Path(subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()).resolve()
    compiler = Path(subprocess.check_output(['xcrun', '--find', 'swiftc'], text=True).strip()).resolve()
    require(platform.name == 'iPhoneSimulator.platform' and sdk.is_relative_to(platform / 'Developer/SDKs'), 'selected SDK/platform relationship differs')
    developer = platform.parent.parent
    require(compiler.is_relative_to(developer / 'Toolchains'), 'selected compiler escapes chosen Xcode')
    def record(path, optional=False):
        path = Path(path)
        if optional and not path.is_file(): return {'path': str(path), 'kind': 'logical_system_reference', 'sha256': None}
        require(path.is_file(), 'required selected Xcode reference missing: ' + str(path))
        return {'path': str(path.resolve()), 'kind': 'physical_file', 'sha256': digest(path.read_bytes()), 'bytes': path.stat().st_size}
    binding = {'platform': str(platform), 'sdk': str(sdk), 'compiler': record(compiler),
               'xcode': record(developer.parent / 'version.plist'), 'platform_info': record(platform / 'Info.plist'),
               'sdk_settings': record(sdk / 'SDKSettings.plist'),
               'xctest_inject': record(platform / 'Developer/usr/lib/libXCTestBundleInject.dylib'),
               'rpac': record('/usr/lib/libRPAC.dylib', True),
               'host_system': record('/System/Library/CoreServices/SystemVersion.plist'),
               'runtime_loading': 'not proven by build; requires actual preflight'}
    require(Path(binding['xctest_inject']['path']).is_relative_to(platform), 'injection source escapes selected Xcode platform')
    if log_text is not None:
        drivers = []
        for line in log_text.splitlines():
            try: tokens = shlex.split(line)
            except ValueError: continue
            if not tokens or tokens[0] != 'builtin-SwiftDriver' or '-module-name' not in tokens: continue
            module = tokens[tokens.index('-module-name') + 1]
            if module not in (NAME, HOST_NAME): continue
            require(len(tokens) > 2 and tokens[1] == '--' and Path(tokens[2]).resolve() == compiler, 'actual driver differs from selected Xcode compiler')
            require(tokens.count('-sdk') == 1 and Path(tokens[tokens.index('-sdk') + 1]).resolve() == sdk, 'actual driver SDK differs from selected Xcode')
            drivers.append(module)
        require(sorted(drivers) == sorted([NAME, HOST_NAME]), 'selected SDK is not bound to both canonical drivers')
    return binding


def sdk_loader_reference(environment, key, component, binding, host):
    require(binding is not None and binding == capture_platform_binding(), 'SDK/system loader reference needs stable selected Xcode/OS binding')
    if component == '/usr/lib/libRPAC.dylib':
        return {'kind': 'system_reference', 'source': binding['rpac'], 'host_system': binding['host_system'],
                'runtime_loading': 'unproven; host-file hash does not prove simulator resolution'}
    if component == '__TESTHOST__/Frameworks/libXCTestBundleInject.dylib':
        logical = host / 'Frameworks/libXCTestBundleInject.dylib'
        require(logical.resolve().is_relative_to(host.resolve()), 'logical injection target escapes verified host')
        require(not logical.is_file() or digest(logical.read_bytes()) == binding['xctest_inject']['sha256'], 'present injection library differs from selected Xcode source')
        return {'kind': 'xcode_logical_injection', 'logical_target': str(host / 'Frameworks/libXCTestBundleInject.dylib'),
                'present_in_products': (host / 'Frameworks/libXCTestBundleInject.dylib').is_file(),
                'source': binding['xctest_inject'], 'runtime_loading': 'unproven; not asserted embedded'}
    suffixes = {'DYLD_FRAMEWORK_PATH': 'Developer/Library/Frameworks', 'DYLD_LIBRARY_PATH': 'Developer/usr/lib'}
    require(environment == 'TestingEnvironmentVariables' and key in suffixes
            and component == '__PLATFORMS__/iPhoneSimulator.platform/' + suffixes[key], 'unapproved platform loader literal')
    directory = Path(binding['platform']) / suffixes[key]
    require(directory.is_dir() and directory.resolve().is_relative_to(Path(binding['platform']).resolve()), 'selected Xcode platform reference directory missing or escaped')
    return {'kind': 'selected_xcode_platform_directory', 'path': str(directory), 'platform_info': binding['platform_info'],
            'sdk_settings': binding['sdk_settings']}


def validate_xctestrun(path, host, platform_binding=None):
    path, host = Path(path).resolve(), Path(host).resolve()
    products = path.parent
    document = plistlib.loads(path.read_bytes())
    metadata = document.get('__xctestrun_metadata__', {})
    require(type(metadata.get('FormatVersion')) is int, 'xctestrun format version must be an integer')
    if metadata.get('FormatVersion') == 2:
        configurations = document.get('TestConfigurations')
        require(isinstance(configurations, list) and len(configurations) == 1, 'exactly one test configuration required')
        configuration = configurations[0]
        require(configuration.get('IsEnabled') is True, 'canonical configuration is disabled or unspecified')
        targets = configuration.get('TestTargets')
    else:
        require(metadata.get('FormatVersion') == 1, 'unsupported/unspecified xctestrun format')
        names = [key for key in document if not key.startswith('__')]
        require(names == [NAME], 'legacy xctestrun target set differs')
        targets = [document[NAME]]
    require(isinstance(targets, list) and len(targets) == 1, 'exactly one canonical target required')
    target = targets[0]
    require(target.get('BlueprintName') == NAME and target.get('IsEnabled', True) is True, 'wrong/disabled test target')
    require(target.get('IsUITestBundle', False) is False and target.get('IsAppHostedTestBundle') is True, 'not the approved hosted unit-test bundle')
    require(target.get('SkipTestIdentifiers', []) == [], 'skip set is forbidden')
    selected = target.get('OnlyTestIdentifiers')
    entry = 'CanonicalAilabTests/runCanonical()'
    require(selected in ([entry], [NAME + '/' + entry]), 'actual selected test set is not the unique canonical entry')

    def resolve(value):
        require(isinstance(value, str) and value, 'missing executable/bundle path')
        result = value.replace('__TESTROOT__', str(products)).replace('__TESTHOST__', str(host))
        require(re.search(r'__[A-Z][A-Z0-9_]*__', result) is None, 'unresolved/unapproved xctestrun path macro')
        return Path(result).resolve(strict=True)

    host_info = plistlib.loads((host / 'Info.plist').read_bytes())
    actual_host = resolve(target.get('TestHostPath'))
    require(actual_host in (host, (host / host_info['CFBundleExecutable']).resolve()), 'actual xctestrun host does not bind the verified native App')
    bundle = resolve(target.get('TestBundlePath'))
    require(bundle.is_relative_to(products) and bundle.name == NAME + '.xctest' and bundle.is_dir(), 'test bundle is outside frozen Products or wrong target')
    info = plistlib.loads((bundle / 'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == BUNDLE_ID and info.get('CFBundleName') == NAME
            and info.get('CFBundleExecutable') == NAME, 'actual test bundle identity/module executable differs')
    for key, expected in [('TestBundleIdentifier', BUNDLE_ID), ('ProductModuleName', NAME),
                          ('TestHostBundleIdentifier', host_info['CFBundleIdentifier'])]:
        require(key not in target or target[key] == expected, 'xctestrun identity differs: ' + key)
    require('UITargetAppPath' not in target, 'UI application path is forbidden')
    roots = (products, host)
    dependencies = target.get('DependentProductPaths', [])
    require(isinstance(dependencies, list), 'invalid dependent product list')
    for value in dependencies:
        resolved = resolve(value)
        require(any(resolved.is_relative_to(root) for root in roots), 'dependent product escapes frozen roots')
    loader_references = []
    product_literal = '__TESTROOT__/Release-iphonesimulator'
    allowed = {('EnvironmentVariables', 'DYLD_INSERT_LIBRARIES'): ['/usr/lib/libRPAC.dylib'],
               ('TestingEnvironmentVariables', 'DYLD_INSERT_LIBRARIES'): ['__TESTHOST__/Frameworks/libXCTestBundleInject.dylib', '/usr/lib/libRPAC.dylib'],
               ('TestingEnvironmentVariables', 'DYLD_FRAMEWORK_PATH'): [product_literal, '__PLATFORMS__/iPhoneSimulator.platform/Developer/Library/Frameworks'],
               ('TestingEnvironmentVariables', 'DYLD_LIBRARY_PATH'): [product_literal, '__PLATFORMS__/iPhoneSimulator.platform/Developer/usr/lib'],
               ('TestingEnvironmentVariables', '__XPC_DYLD_FRAMEWORK_PATH'): [product_literal],
               ('TestingEnvironmentVariables', '__XPC_DYLD_LIBRARY_PATH'): [product_literal]}
    for environment_key in ('EnvironmentVariables', 'TestingEnvironmentVariables'):
        environment = target.get(environment_key, {})
        require(isinstance(environment, dict), 'invalid test environment')
        for key, value in environment.items():
            if key.startswith(('DYLD_', '__XPC_DYLD_')):
                require((environment_key, key) in allowed and isinstance(value, str), 'unapproved dynamic loader key/type')
                components = value.split(':')
                require(len(components) == len(set(components)) and sorted(components) == sorted(allowed[(environment_key, key)]), 'loader components differ from confirmed Xcode metadata')
                for component in components:
                    if component == product_literal:
                        resolved = resolve(component)
                        require(any(resolved.is_relative_to(root) for root in roots), 'loader reference escapes frozen products')
                    else:
                        loader_references.append({'environment': environment_key, 'key': key, 'component': component,
                                                  **sdk_loader_reference(environment_key, key, component, platform_binding, host)})
    executable = bundle / NAME
    require(executable.is_file(), 'actual test executable missing')
    # Reject out-of-tree referents even when the symlink text itself remains unchanged.
    bundle_tree = tree(bundle)
    module = inspect_test_executable(executable)
    return {'host': str(actual_host), 'test_bundle': str(bundle), 'bundle_tree': bundle_tree,
            'test_executable_sha256': digest(executable.read_bytes()), 'module': module,
            'target': NAME, 'only': [entry], 'skip': [], 'format': metadata['FormatVersion'], 'loader_references': loader_references}


def validate_linker_binding(log_text, host_executable, test_executable):
    matches = []
    for line in log_text.splitlines():
        if '-bundle_loader' not in line: continue
        try: tokens = [value for value in shlex.split(line) if value != '-Xlinker']
        except ValueError: continue
        if '-o' not in tokens or tokens.index('-o') + 1 >= len(tokens): continue
        output = Path(tokens[tokens.index('-o') + 1]).resolve()
        if output != Path(test_executable).resolve(): continue
        loaders = [tokens[i + 1] for i, value in enumerate(tokens[:-1]) if value == '-bundle_loader']
        require(len(loaders) == 1 and Path(loaders[0]).resolve() == Path(host_executable).resolve(), 'actual linker BUNDLE_LOADER differs from allocated host executable')
        matches.append({'command_sha256': digest(line.encode()), 'bundle_loader': str(Path(loaders[0]).resolve()), 'output': str(output)})
    require(len(matches) == 1, 'missing/ambiguous actual test linker command; TEST_HOST/BUNDLE_LOADER binding unproven')
    return matches[0]


def build(profile, slot):
    require(slot, 'explicit root build slot label required')
    require(not profile['synthetic_fixture'], 'synthetic profile cannot build')
    verify_profile(profile)
    require(profile['host'] is None and profile['build'] is None, 'native build needs a fresh unbuilt profile')
    scratch = Path(profile['scratch'])
    require(not (scratch / 'DerivedData/Build/Products').exists(), 'fresh native build cannot reuse Products')
    require_disk(scratch)
    cmd = ['xcodebuild', '-project', str(scratch / (NAME + '.xcodeproj')), '-scheme', NAME,
           '-configuration', 'Release', '-destination', 'generic/platform=iOS Simulator',
           '-derivedDataPath', str(scratch / 'DerivedData'), 'ARCHS=arm64', 'ONLY_ACTIVE_ARCH=YES',
           'CODE_SIGNING_ALLOWED=NO', 'build-for-testing']
    record = execute(cmd, scratch / 'build.log')
    write(scratch / 'build-command.json', record)
    verify_profile(profile)
    require(record['exit'] == 0, 'build failed; actual exit retained')
    profile['host'] = capture_built_host(profile, slot)
    write(scratch / 'native-host-binding.json', profile['host'])
    verify_host(profile)
    inputs = compilation_inputs(profile, Path(record['log']).read_text())
    write(scratch / 'actual-compilation-inputs.json', inputs)
    products = scratch / 'DerivedData/Build/Products'
    xctestruns = list(products.glob('*.xctestrun'))
    require(len(xctestruns) == 1, 'expected exactly one actual xctestrun')
    platform = capture_platform_binding(Path(record['log']).read_text())
    binding = validate_xctestrun(xctestruns[0], profile['host']['app'], platform)
    linker_binding = validate_linker_binding(Path(record['log']).read_text(), Path(profile['host']['app']) / HOST_NAME, Path(binding['test_bundle']) / NAME)
    metadata = {'sdkVersion': subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version'], text=True).strip(),
                'swiftVersion': subprocess.check_output(['xcrun', 'swiftc', '--version'], text=True).splitlines()[0],
                'architecture': 'arm64'}
    profile['build'] = {'record': record, 'source_sha256': profile['source_sha256'],
                        'products': str(products), 'products_tree': tree(products), 'compilation_inputs': inputs,
                        'xctestrun': str(xctestruns[0]), 'xctestrun_binding': binding, 'linker_binding': linker_binding,
                        'host_app_tree': tree(profile['host']['app']), 'metadata': metadata, 'platform_binding': platform, 'slot': slot}


def verify_build(profile):
    verify_profile(profile); verify_host(profile)
    b = profile['build']
    require(b is not None and b['record']['exit'] == 0, 'no successful build record')
    products = (Path(profile['scratch']).resolve() / 'DerivedData/Build/Products').resolve()
    require(products.is_relative_to(Path(profile['scratch']).resolve()) and Path(b['products']).resolve() == products, 'actual Products escape allocated scratch build root')
    require(Path(b['xctestrun']).resolve().parent == products and Path(b['xctestrun']).suffix == '.xctestrun', 'xctestrun is not the allocated Products file')
    require(validate_xctestrun(b['xctestrun'], profile['host']['app'], b.get('platform_binding')) == b['xctestrun_binding'], 'xctestrun host binding changed')
    require(digest(Path(b['record']['log']).read_bytes()) == b['record']['log_sha256'], 'actual build log changed')
    require(validate_linker_binding(Path(b['record']['log']).read_text(), Path(profile['host']['app']) / profile['host']['executable'], Path(b['xctestrun_binding']['test_bundle']) / NAME) == b['linker_binding'], 'actual linker binding changed')
    require(b['source_sha256'] == profile['source_sha256'], 'build/source identity changed')
    require(compilation_inputs(profile, Path(b['record']['log']).read_text()) == b['compilation_inputs'], 'actual two-module compiler inputs changed')
    require(tree(b['products']) == b['products_tree'], 'actual Products changed')
    require(tree(profile['host']['app']) == b['host_app_tree'], 'built native host App changed')


def check_result(report, check_mode, only):
    require(type(report['runner_status']) is int and report['runner_status'] == 0, 'canonical runner status nonzero/invalid')
    ids = report['ordered_ids']
    expected = [only] if only is not None else ['P%d' % i for i in range(1, 11)]
    require(ids == expected and len(set(ids)) == len(ids), 'incomplete/duplicate/out-of-order probes')
    require(set(report['bodies']) == set(expected), 'missing actual probe body')
    require(all(isinstance(b, list) and b and all(isinstance(line, str) for line in b)
                for b in report['bodies'].values()), 'empty or malformed body')
    if check_mode:
        require(set(report['comparisons']) == set(expected), 'missing canonical comparison')
        require(all(c['matched'] is True and c['missing_golden'] is False
                    for c in report['comparisons'].values()), 'canonical golden mismatch')


def parse_run_args(args):
    require('--update-golden' not in args, 'simulator golden update forbidden')
    require('--root' not in args and '--backend' not in args, 'root/backend cannot override verified payload')
    mode, only = 'report', None
    iterator = iter(args)
    for arg in iterator:
        if arg == '--check': mode = 'check'
        elif arg == '--only': only = next(iterator, None)
        elif arg in ('-h', '--help'): return {'check': False, 'only': None, 'help': True}
        else: raise ValueError('unknown canonical argument: ' + arg)
    return {'check': mode == 'check', 'only': only, 'help': False}


class RunFailure(ValueError):
    def __init__(self, message, code):
        super().__init__(message)
        self.code = code if code > 0 else 128 - code


def validate_execution(record, report, request, preflight):
    require(record['exit'] == 0, 'test/transport nonzero')
    require(report.get('backend') == 'ios-simulator' and report.get('run_id') == request['run_id'], 'stale/wrong-backend output')
    require(report.get('actual_source_sha256') == request['source_sha256'], 'runtime actual source differs')
    require(report.get('actual_input_sha256') == request['inputs_sha256'], 'runtime actual input differs')
    require(report.get('arguments') == request['arguments'], 'runtime arguments differ')
    require(report.get('test_module_type') == NAME + '.CanonicalAilabTests', 'runtime module/entry type differs')
    if preflight:
        require(report.get('preflight_only') is True and type(report.get('model_requests')) is int and report.get('model_requests') == 0
                and report.get('ordered_ids') == [] and 'bodies' not in report, 'invalid zero-model preflight')
    else:
        require(report.get('preflight_only') is not True, 'preflight cannot count as model run')
        parsed = parse_run_args(request['arguments'])
        check_result(report, parsed['check'], parsed['only'])


def run(profile, arguments, udid, build_slot, model_slot, preflight=False):
    parsed = parse_run_args(arguments)
    check_mode, only = parsed['check'], parsed['only']
    require(not profile['synthetic_fixture'], 'synthetic profile cannot run')
    require_device(udid)
    require(udid and build_slot and (preflight or model_slot), 'explicit device/build slot and model slot required')
    verify_build(profile)
    scratch = Path(profile['scratch'])
    require_disk(scratch)
    run_id = safe_id(datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S') + '-' + os.urandom(5).hex())
    run_dir = scratch / 'runs' / run_id
    run_dir.mkdir(parents=True)
    host = profile['host']
    container_cmd = ['xcrun', 'simctl', 'get_app_container', udid, host['bundle_id'], 'data']
    summary = {'xcode_exit': None, 'accepted': False, 'interrupted': False,
               'preflight_only': preflight, 'full_10_of_10': False, 'export_status': 'unknown',
               'scope': 'preflight' if preflight else ('partial' if only else ('full-check' if check_mode else 'report'))}
    record, report, request, container = {'exit': None}, {}, None, None
    pending, pending_traceback = None, None
    write(run_dir / 'run-state.json', {'run_id': run_id, 'udid': udid, 'source_head': profile['source_head'],
                                      'host_bundle_id': host['bundle_id'], 'state': 'allocated'})
    try:
        install = execute(['xcrun', 'simctl', 'install', udid, host['app']], run_dir / 'install.log')
        require(install['exit'] == 0, 'host install failed; actual exit retained')
        require_disk(scratch)
        container = Path(subprocess.check_output(container_cmd, text=True).strip())
        payload = container / 'Documents/PayLogAilabSimulator' / run_id
        payload.mkdir(parents=True)
        for rel in CORPUS + GOLDEN:
            destination = payload / rel.removeprefix('scripts/ailab/')
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(Path(profile['source_root']) / rel, destination)
        request = {'run_id': run_id, 'source_root': profile['source_root'], 'source_sha256': profile['source_sha256'],
                   'inputs_sha256': {p.removeprefix('scripts/ailab/'): h for p, h in profile['inputs_sha256'].items()},
                   'host': host, 'metadata': profile['build']['metadata'], 'arguments': arguments}
        write(payload / 'request.json', request)
        write(run_dir / 'request.json', request)
        write(run_dir / 'run-state.json', {'run_id': run_id, 'udid': udid, 'source_head': profile['source_head'],
                                          'host_bundle_id': host['bundle_id'], 'state': 'invoking-xcode',
                                          'initial_container': str(container)})
        env = dict(os.environ, TEST_RUNNER_TZ='Europe/London', TEST_RUNNER_PAYLOG_AILAB_SIM='1',
                   TEST_RUNNER_PAYLOG_AILAB_RUN_ID=run_id,
                   TEST_RUNNER_PAYLOG_AILAB_PREFLIGHT='1' if preflight else '0')
        cmd = ['xcodebuild', 'test-without-building', '-xctestrun', profile['build']['xctestrun'],
               '-destination', 'id=' + udid, '-parallel-testing-enabled', 'NO',
               '-only-testing:' + NAME + '/CanonicalAilabTests/runCanonical()',
               '-resultBundlePath', str(run_dir / 'result.xcresult')]
        require_disk(scratch)
        record = execute(cmd, run_dir / 'xcodebuild.log', env)
        write(run_dir / 'command.json', record)
    except BaseException as error:
        # Preserve the original KeyboardInterrupt/SystemExit object and traceback.
        pending, pending_traceback = error, error.__traceback__
    finally:
        sidecar = run_dir / 'xcodebuild.log.command.json'
        if sidecar.exists():
            try: record = load(sidecar)
            except Exception as error: summary['command_record_error'] = type(error).__name__
        summary['xcode_exit'] = record.get('exit')
        candidates = []
        try:
            candidates.append(Path(subprocess.check_output(container_cmd, text=True, timeout=30).strip()))
        except BaseException as error:
            summary['container_query_error'] = type(error).__name__
            if pending is None and isinstance(error, (KeyboardInterrupt, SystemExit)):
                pending, pending_traceback = error, error.__traceback__
        if container is not None and container not in candidates: candidates.append(container)
        for candidate in candidates:
            output = candidate / 'Documents/PayLogAilabSimulator' / run_id / 'output'
            try:
                if output.is_dir():
                    summary['export_tree'] = tree(output)
                    shutil.copytree(output, run_dir / 'export', symlinks=True)
                    summary.update({'export_status': 'exported', 'export_container': str(candidate)})
                    report_path = run_dir / 'export/report.json'
                    if report_path.exists(): report = load(report_path)
                    break
            except BaseException as error:
                summary.setdefault('export_errors', []).append(type(error).__name__ + ': ' + str(error))
                if pending is None and isinstance(error, (KeyboardInterrupt, SystemExit)):
                    pending, pending_traceback = error, error.__traceback__
        if summary['export_status'] != 'exported':
            summary['export_status'] = 'failed' if summary.get('export_errors') else ('unknown' if 'container_query_error' in summary else 'not_found_at_observation')
        summary['runner_status'] = report.get('runner_status')
        try:
            verify_build(profile)
            summary['source_products_stable'] = True
            if pending is None:
                require(request is not None, 'request staging incomplete')
                validate_execution(record, report, request, preflight)
                summary['accepted'] = True
                summary['full_10_of_10'] = not preflight and only is None and check_mode
        except BaseException as error:
            summary['verification_failure'] = type(error).__name__ + ': ' + str(error)
            if pending is None:
                if isinstance(error, (KeyboardInterrupt, SystemExit)):
                    pending, pending_traceback = error, error.__traceback__
                else:
                    canonical = report.get('runner_status')
                    code = canonical if type(canonical) is int and canonical in (1, 2, 3) else (record.get('exit') or 2)
                    pending = RunFailure(str(error), code)
                    pending.__cause__ = error
        if pending is not None:
            summary.update({'accepted': False, 'full_10_of_10': False,
                            'interrupted': isinstance(pending, (KeyboardInterrupt, SystemExit)),
                            'exception': type(pending).__name__, 'failure': str(pending)})
        try:
            write(run_dir / 'acceptance.json', summary)
        except BaseException as error:
            print('acceptance write failed: ' + type(error).__name__ + ' at ' + str(run_dir), file=sys.stderr)
            if pending is None: pending, pending_traceback = error, error.__traceback__
    if pending is not None:
        raise pending.with_traceback(pending_traceback)
    return run_dir


def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest='command', required=True)
    a = sub.add_parser('prepare'); a.add_argument('--source-root', type=Path, required=True); a.add_argument('--scratch', type=Path, required=True)
    a = sub.add_parser('audit'); a.add_argument('--profile', type=Path, required=True)
    a = sub.add_parser('build'); a.add_argument('--profile', type=Path, required=True); a.add_argument('--build-slot', required=True)
    a = sub.add_parser('run'); a.add_argument('--profile', type=Path, default=os.environ.get('AILAB_SIM_PROFILE')); a.add_argument('--udid', default=os.environ.get('AILAB_SIM_UDID')); a.add_argument('--build-slot', default=os.environ.get('AILAB_BUILD_SLOT')); a.add_argument('--model-slot', default=os.environ.get('AILAB_MODEL_SLOT')); a.add_argument('--preflight-only', action='store_true'); a.add_argument('arguments', nargs=argparse.REMAINDER)
    args = p.parse_args()
    if args.command == 'prepare':
        result = prepare(args.source_root, args.scratch)
        print('generated external native host+test project; UNBUILT; verified host=None; source files=' + str(len(result['source_sha256'])))
        return 0
    run_args = args.arguments[1:] if args.command == 'run' and args.arguments[:1] == ['--'] else (args.arguments if args.command == 'run' else [])
    if args.command == 'run' and parse_run_args(run_args)['help']:
        print('Simulator backend: set verified AILAB_SIM_PROFILE, AILAB_SIM_UDID, AILAB_BUILD_SLOT, AILAB_MODEL_SLOT; --check/--only supported; --update-golden forbidden. No model called.')
        return 0
    require(args.profile is not None, 'AILAB_SIM_PROFILE or --profile required; no automatic backend fallback')
    profile = load(args.profile)
    if args.command == 'audit': verify_profile(profile)
    elif args.command == 'build': build(profile, args.build_slot); write(args.profile, profile)
    elif args.command == 'run':
        arguments = args.arguments[1:] if args.arguments[:1] == ['--'] else args.arguments
        print(run(profile, arguments, args.udid, args.build_slot, args.model_slot, args.preflight_only))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        print('ailab simulator backend: ' + str(error), file=sys.stderr)
        sys.exit(error.code if isinstance(error, RunFailure) else 2)
