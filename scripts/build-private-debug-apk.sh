#!/bin/bash
# Keep local source paths out of the shareable Flutter Debug APK.
set -euo pipefail
cd "$(dirname "$0")/../mobile"
flutter pub get
virtual_root=$(mktemp -d "${TMPDIR:-/tmp}/budong-kernel.XXXXXX")
trap 'rm -rf "$virtual_root"' EXIT
mkdir "$virtual_root/packages"
python3 - "$virtual_root" <<'PY'
import json
from pathlib import Path
import sys
from urllib.parse import urljoin, urlsplit, unquote

original = Path('.dart_tool/package_config.json').resolve()
virtual_root = Path(sys.argv[1])
config = json.loads(original.read_text())
for package in config['packages']:
    uri = urlsplit(urljoin(original.as_uri(), package['rootUri']))
    if uri.scheme != 'file':
        raise SystemExit(f"Unexpected package root URI scheme: {uri.scheme}")
    (virtual_root / 'packages' / package['name']).symlink_to(unquote(uri.path), target_is_directory=True)
    package['rootUri'] = 'budong-src:///packages/' + package['name'] + '/'
(virtual_root / 'packages.json').write_text(json.dumps(config))
PY
# Flutter supplies its generated registrant as a file URI independently of package_config.
cat > "$virtual_root/frontend.dart" <<'DART'
import 'dart:io';

Future<void> main(List<String> args) async {
  const prefix = '-Dflutter.dart_plugin_registrant=';
  const virtual = 'budong-src:///.dart_tool/flutter_build/dart_plugin_registrant.dart';
  final mapped = args.map((arg) {
    if (!arg.endsWith('/dart_plugin_registrant.dart')) return arg;
    if (arg.startsWith(prefix + 'file:')) return prefix + virtual;
    if (arg.startsWith('file:')) return virtual;
    return arg;
  });
  final sdkBin = File(Platform.resolvedExecutable).parent.path;
  final process = await Process.start(
    '$sdkBin/dartaotruntime',
    ['$sdkBin/snapshots/frontend_server_aot.dart.snapshot', ...mapped],
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await process.exitCode);
}
DART
env "ORG_GRADLE_PROJECT_frontend-server-starter-path=$virtual_root/frontend.dart" \
  flutter build apk --debug --no-pub --no-track-widget-creation \
  "--extra-front-end-options=--no-embed-source-text,--packages=$virtual_root/packages.json,--filesystem-root=$virtual_root,--filesystem-root=$PWD,--filesystem-scheme=budong-src"
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile

apk = Path('build/app/outputs/flutter-apk/app-debug.apk')
with ZipFile(apk) as archive:
    kernel = archive.read('assets/flutter_assets/kernel_blob.bin')
    if b'file:///' in kernel or str(Path.cwd()).encode() in kernel or str(Path.home()).encode() in kernel:
        raise SystemExit('Flutter Debug kernel still contains a physical source URI.')
print(apk.resolve())
PY
