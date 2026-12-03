#!/usr/bin/env python3
"""Check fresh local CocoaPods sources and static/dynamic Release FFI linkage."""
import json
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

from test_swiftpm_package import PROBE

ROOT = Path(__file__).resolve().parents[1]

POD_SOURCES = '''require 'cocoapods'
require 'json'
path = Pathname.new(ARGV.fetch(0))
spec = Pod::Specification.from_file(path)
accessor = Pod::Sandbox::FileAccessor.new(path.dirname, spec.consumer(ARGV.fetch(1).to_sym))
puts JSON.generate({
  sources: accessor.source_files.select { |file| file.extname == '.c' }.map(&:to_s),
  headers: accessor.public_headers.map { |file| file.basename.to_s }
})
'''


def run(*command, cwd):
    subprocess.run(command, cwd=cwd, check=True, timeout=300)


def check_pod(root, platform_name, external):
    package = 'zstandard_' + platform_name
    plugin = root / package
    (plugin / platform_name).mkdir(parents=True)
    shutil.copyfile(ROOT / package / platform_name / (package + '.podspec'),
                    plugin / platform_name / (package + '.podspec'))
    shutil.copytree(ROOT / package / platform_name / package,
                    plugin / platform_name / package)
    shutil.copytree(ROOT / package / 'scripts', plugin / 'scripts')
    native = root / ('selected-native' if external else 'zstandard_native')
    shutil.copytree(ROOT / 'zstandard_native/src', native / 'src')
    if external:
        (plugin / '.dart_tool').mkdir()
        (plugin / '.dart_tool/package_config.json').write_text(json.dumps({
            'configVersion': 2,
            'packages': [{'name': 'zstandard_native', 'rootUri': native.as_uri() + '/'}],
        }, indent=2))

    # No generated tree and no prepare_command: Flutter uses development pods.
    generated = plugin / platform_name / 'Classes/zstd'
    assert not generated.exists()
    result = subprocess.run([
        'ruby', '-e', POD_SOURCES,
        str(plugin / platform_name / (package + '.podspec')),
        'ios' if platform_name == 'ios' else 'osx',
    ], text=True, capture_output=True, timeout=60)
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    files = json.loads(result.stdout)
    assert files['sources'], 'CocoaPods did not discover the native sources'
    assert 'zstandard_ffi.c' in [Path(file).name for file in files['sources']]
    assert 'zstandard_ffi.h' in files['headers'], 'Swift registration needs the public shim header'

    build = root / 'build'
    build.mkdir()
    run('clang', '-O2', '-fPIC', '-fvisibility=default', '-DZSTD_DISABLE_ASM',
        '-I', str(generated), '-c', *files['sources'], cwd=build)
    objects = sorted(str(path) for path in build.glob('*.o'))
    archive = build / 'libzstandard.a'
    run('ar', 'rcs', str(archive), *objects, cwd=build)
    library = build / 'libzstandard.dylib'
    run('clang', '-dynamiclib', '-Wl,-dead_strip', *objects, '-o', str(library), cwd=build)
    probe = build / 'probe.c'
    probe.write_text(PROBE)
    for mode, dependency in [('static', archive), ('dynamic', library)]:
        executable = build / ('probe-' + mode)
        run('clang', '-O2', '-Wl,-dead_strip', '-I', str(generated),
            str(probe), str(dependency), '-o', str(executable), cwd=build)
        run(str(executable), cwd=build)
        print(f'{package}: {"package-config" if external else "workspace"}, {mode} passed', flush=True)


def main():
    if platform.system() != 'Darwin':
        raise SystemExit('This CocoaPods linker regression test requires macOS and CocoaPods.')
    for platform_name in ['ios', 'macos']:
        for external in [False, True]:
            with tempfile.TemporaryDirectory(prefix='zstandard-cocoapods-') as folder:
                check_pod(Path(folder), platform_name, external)


if __name__ == '__main__':
    main()
