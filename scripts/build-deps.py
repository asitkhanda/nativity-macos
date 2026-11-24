#!/usr/bin/env python3
"""Keeps a complete, self-hosted copy of everything the Mac app's build pulls from other people, and builds from it.

Every Swift package the build fetches from GitHub, and every prebuilt binary it downloads, can disappear (Microsoft's ONNX Runtime
package already has). This script packs each one, at exactly the version the app pins, into an archive named by its SHA-256, stores
them in our Cloudflare R2 bucket under build-deps/, and can rebuild the app from those archives alone, with nothing fetched from
anyone else.

  scripts/build-deps.py archive              pack every dependency into build-rel/deps-backup/ (+ manifest.json)
  scripts/build-deps.py upload               copy the archives to R2 (needs R2_ACCOUNT_ID, R2_BUCKET, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY)
  scripts/build-deps.py restore [--from DIR] make a copy of the project in build-rel/from-backup/ that uses only the archives
                                             (from DIR, or downloaded from the mirror), ready to build

Run `archive` and `upload` again whenever a dependency version changes. Run `restore` to prove the backups are complete, or when
an upstream source is gone for good.
"""
import glob, hashlib, json, os, re, shutil, subprocess, sys, tarfile, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESOLVED = os.path.join(ROOT, 'Nativity.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved')
CHECKOUTS = os.path.join(ROOT, 'build/SourcePackages/checkouts')
OUT = os.path.join(ROOT, 'build-rel/deps-backup')
WORK = os.path.join(ROOT, 'build-rel/from-backup')
MIRROR = 'https://nativity-models.asit.space/build-deps'
HEADERS = {'User-Agent': 'Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Safari/605.1.15'}

# Prebuilt binaries the build downloads, with where we serve them from today and the folder name the build expects.
BINARIES = [
    ('onnxruntime', 'https://github.com/asitkhanda/nativity-macos-releases/releases/download/deps-2026-11/onnxruntime-c-1.24.2.zip', 'onnxruntime-c-1.24.2.zip'),
    ('onnxruntime_extensions', 'https://github.com/asitkhanda/nativity-macos-releases/releases/download/deps-2026-11/onnxruntime-extensions-c-0.13.0.zip', 'onnxruntime-extensions-c-0.13.0.zip'),
    ('CTranscribe', 'https://github.com/asitkhanda/nativity-macos-releases/releases/download/deps-2026-11/CTranscribe-0.4.2.xcframework.zip', 'CTranscribe-0.4.2.xcframework.zip'),
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def repo_name(url):
    return url.rstrip('/').split('/')[-1].removesuffix('.git')


def all_pins():
    """The packages the normal build pins, plus any extra ones a build from the archives had to fetch.

    Once a package is a local copy, Swift also resolves the optional extras it declares (an HTTP client, networking, logging...),
    which a normal build skips. Those are archived too, so a build from the backup needs nothing from anyone else."""
    pins = [(p['location'], p['state']['revision'], CHECKOUTS) for p in json.load(open(RESOLVED))['pins']]
    state = os.path.join(WORK, 'dd/SourcePackages/workspace-state.json')
    if os.path.exists(state):
        known = {repo_name(u).lower() for u, _, _ in pins}
        for d in json.load(open(state))['object']['dependencies']:
            ref = d['packageRef']
            if ref['kind'] != 'remoteSourceControl' or repo_name(ref['location']).lower() in known:
                continue
            pins.append((ref['location'], d['state']['checkoutState']['revision'], os.path.join(WORK, 'dd/SourcePackages/checkouts')))
            known.add(repo_name(ref['location']).lower())
    # A package Swift only had to read to settle versions (say one behind an optional feature) is fetched but never checked out.
    # Its newest release is exported from the fetched copy.
    repos = os.path.join(WORK, 'dd/SourcePackages/repositories')
    if os.path.isdir(repos):
        known = {repo_name(u).lower() for u, _, _ in pins}
        for d in sorted(os.listdir(repos)):
            name, git = d.rsplit('-', 1)[0], os.path.join(repos, d)
            if name.lower() in known:
                continue
            run = lambda *a: subprocess.run(['git', '-C', git, *a], capture_output=True, text=True).stdout.strip()
            tags = [t for t in run('tag', '--sort=-v:refname').split() if re.fullmatch(r'v?\d+\.\d+\.\d+', t)]
            if not tags:
                continue
            rev, dest = run('rev-list', '-n1', tags[0]), os.path.join(WORK, 'extra', name)
            shutil.rmtree(dest, ignore_errors=True)
            os.makedirs(dest)
            subprocess.run(f'git -C "{git}" archive {rev} | tar -x -C "{dest}"', shell=True, check=True)
            pins.append((run('config', 'remote.origin.url') or f'https://github.com/unknown/{name}.git', rev, os.path.join(WORK, 'extra')))
            known.add(name.lower())
    # Keep what an earlier archive already holds: once restored, those show up as local folders, not as fetches.
    manifest = os.path.join(OUT, 'manifest.json')
    if os.path.exists(manifest):
        known = {repo_name(u).lower() for u, _, _ in pins}
        for e in json.load(open(manifest))['entries']:
            if e['kind'] == 'source' and e['name'].lower() not in known:
                pins.append((e['url'], e['revision'], os.path.join(WORK, 'deps')))
                known.add(e['name'].lower())
    return pins


def archive():
    os.makedirs(OUT, exist_ok=True)
    manifest = os.path.join(OUT, 'manifest.json')
    previous = {e['name']: e for e in json.load(open(manifest))['entries']} if os.path.exists(manifest) else {}
    entries = []
    for location, rev, checkouts in all_pins():
        name = repo_name(location)
        old = previous.get(name)
        if old and old.get('revision') == rev and os.path.exists(os.path.join(OUT, old['sha256'])):
            entries.append(old)   # already archived from the untouched source; never re-pack a restored (edited) copy
            continue
        src = os.path.join(checkouts, name)
        head = rev if checkouts in (os.path.join(WORK, 'deps'), os.path.join(WORK, 'extra')) else \
            subprocess.run(['git', '-C', src, 'rev-parse', 'HEAD'], capture_output=True, text=True).stdout.strip()
        if head != rev:
            sys.exit(f'{name}: the checkout is at {head[:10]}, but the app pins {rev[:10]}. Build once in Xcode, then run this again.')
        tmp = os.path.join(OUT, f'{name}.tar.gz')
        with tarfile.open(tmp, 'w:gz') as tar:
            tar.add(src, arcname=name, filter=lambda t: None if '/.git' in t.name or t.name.endswith('.git') else t)
        digest = sha256(tmp)
        os.replace(tmp, os.path.join(OUT, digest))
        entries.append({'kind': 'source', 'name': name, 'url': location, 'revision': rev, 'sha256': digest,
                        'size': os.path.getsize(os.path.join(OUT, digest))})
        print(f'  {name:36} {digest[:12]}  {entries[-1]["size"] / 1e6:6.1f} MB')
    for target, url, filename in BINARIES:
        tmp = os.path.join(OUT, filename)
        if not os.path.exists(tmp):
            urllib.request.urlretrieve(url, tmp)
        digest = sha256(tmp)
        os.replace(tmp, os.path.join(OUT, digest))
        entries.append({'kind': 'binary', 'name': target, 'url': url, 'file': filename, 'sha256': digest,
                        'size': os.path.getsize(os.path.join(OUT, digest))})
        print(f'  {target:36} {digest[:12]}  {entries[-1]["size"] / 1e6:6.1f} MB  (binary)')
    json.dump({'about': 'Everything the Nativity Mac build fetches from others, at the pinned versions. Files are named by SHA-256.',
               'entries': entries}, open(os.path.join(OUT, 'manifest.json'), 'w'), indent=1)
    print(f'{len(entries)} archives in {OUT}, {sum(e["size"] for e in entries) / 1e6:.0f} MB in all')


def upload():
    for var in ('R2_ACCOUNT_ID', 'R2_BUCKET', 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY'):
        if not os.environ.get(var):
            sys.exit(f'set {var} first (the same values upload-to-r2.sh uses)')
    endpoint = f'https://{os.environ["R2_ACCOUNT_ID"]}.r2.cloudflarestorage.com'
    bucket = os.environ['R2_BUCKET']
    manifest = json.load(open(os.path.join(OUT, 'manifest.json')))
    def aws(*args):
        return subprocess.run(['aws', *args, '--endpoint-url', endpoint, '--region', 'auto'], capture_output=True, text=True)
    for e in manifest['entries']:
        key = f'build-deps/{e["sha256"]}'
        there = aws('s3api', 'head-object', '--bucket', bucket, '--key', key, '--query', 'ContentLength', '--output', 'text')
        if there.returncode == 0 and there.stdout.strip() == str(e['size']):
            continue
        print(f'uploading {e["name"]} ({e["size"] / 1e6:.0f} MB)')
        r = aws('s3', 'cp', os.path.join(OUT, e['sha256']), f's3://{bucket}/{key}', '--content-type', 'application/octet-stream',
                '--cache-control', 'public, max-age=31536000, immutable')
        if r.returncode != 0:
            sys.exit(r.stderr)
    r = aws('s3', 'cp', os.path.join(OUT, 'manifest.json'), f's3://{bucket}/build-deps/manifest.json', '--content-type', 'application/json',
            '--cache-control', 'public, max-age=300')
    if r.returncode != 0:
        sys.exit(r.stderr)
    print('build-deps uploaded')


def fetch(entry, source_dir):
    """The verified path of one archive, taken from a local folder or downloaded from the mirror."""
    os.makedirs(os.path.join(WORK, '.cache'), exist_ok=True)
    path = os.path.join(source_dir, entry['sha256']) if source_dir else os.path.join(WORK, '.cache', entry['sha256'])
    if not os.path.exists(path):
        req = urllib.request.Request(f'{MIRROR}/{entry["sha256"]}', headers=HEADERS)
        with urllib.request.urlopen(req) as r, open(path, 'wb') as f:
            shutil.copyfileobj(r, f)
    if sha256(path) != entry['sha256']:
        sys.exit(f'{entry["name"]}: the archive does not match its checksum')
    return path


def call_end(text, start):
    """Index just past the parenthesis that closes the call opening at text[start] == '('."""
    depth, i, in_str = 0, start, False
    while i < len(text):
        c = text[i]
        if in_str:
            if c == '\\': i += 1
            elif c == '"': in_str = False
        elif c == '"': in_str = True
        elif c == '(': depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0: return i + 1
        i += 1
    raise ValueError('unbalanced call')


def localise_manifest(path, folder_of):
    """Points every `.package(url: ...)` in a Package.swift at the unpacked copy next to it."""
    text = open(path).read()
    out, i = [], 0
    for m in re.finditer(r'\.package\(', text):
        if m.start() < i: continue
        end = call_end(text, m.end() - 1)
        call = text[m.start():end]
        url = re.search(r'url:\s*"([^"]+)"', call)
        name = folder_of.get(repo_name(url.group(1)).lower()) if url else None
        if name:
            out.append(text[i:m.start()])
            out.append(f'.package(path: "../{name}")')
            i = end
    out.append(text[i:])
    new = ''.join(out)
    if new != text:
        open(path, 'w').write(new)


def restore(source_dir):
    manifest = json.load(open(os.path.join(source_dir, 'manifest.json'))) if source_dir else \
        json.load(urllib.request.urlopen(urllib.request.Request(f'{MIRROR}/manifest.json', headers=HEADERS)))
    for old in ('project', 'deps'):
        shutil.rmtree(os.path.join(WORK, old), ignore_errors=True)
    # A copy of the project to change, so the real one keeps building the normal way.
    subprocess.run(['rsync', '-a', '--exclude', 'build', '--exclude', 'build-rel', '--exclude', '.git', '--exclude', '*.xcodeproj',
                    ROOT + '/', WORK + '/project/'], check=True)
    deps = os.path.join(WORK, 'deps')
    os.makedirs(deps, exist_ok=True)
    folder_of = {}
    for e in manifest['entries']:
        archive_path = fetch(e, source_dir)
        if e['kind'] == 'source':
            with tarfile.open(archive_path) as tar:
                tar.extractall(deps, filter='data')
            folder_of[e['name'].lower()] = e['name']
        else:
            target_dir = os.path.join(deps, '_binaries', e['name'])
            os.makedirs(target_dir, exist_ok=True)
            # ditto keeps the symbolic links inside Apple frameworks, which Python's zip reader would flatten into files.
            subprocess.run(['ditto', '-x', '-k', archive_path, target_dir], check=True)
    # Every package's own dependencies point at the unpacked copies.
    # Swift picks a versioned manifest (Package@swift-6.1.swift) over the plain one when it matches, so all of them are changed.
    for name in folder_of.values():
        for manifest_path in glob.glob(os.path.join(deps, name, 'Package*.swift')):
            localise_manifest(manifest_path, folder_of)
        # A package's own pin list would send Swift off to fetch those versions from the internet anyway.
        for resolved in glob.glob(os.path.join(deps, name, 'Package.resolved')):
            os.remove(resolved)
    # Binary downloads become local files.
    project = os.path.join(WORK, 'project')
    def xcframework(target, package):
        """Copies a binary into its package's own folder (Swift wants it there) and returns its path relative to that package."""
        base = os.path.join(deps, '_binaries', target)
        found = [d for d in os.listdir(base) if d.endswith('.xcframework')][0]
        dest = os.path.join(project, 'Packages', package, 'LocalBinaries', found)
        if not os.path.exists(dest):
            shutil.copytree(os.path.join(base, found), dest, symlinks=True)
        return f'LocalBinaries/{found}'
    ort = os.path.join(project, 'Packages/onnxruntime-swift-package-manager/Package.swift')
    text = open(ort).read()
    for target in ('onnxruntime', 'onnxruntime_extensions'):
        text, n = re.subn(r'Target\.binaryTarget\(name:\s*"%s",\s*url:.*?checksum:\s*"[0-9a-f]+"\)' % target,
                          f'Target.binaryTarget(name: "{target}", path: "{xcframework(target, "onnxruntime-swift-package-manager")}")', text, flags=re.S)
        if n != 1: sys.exit(f'could not point {target} at its local copy')
    open(ort, 'w').write(text)
    tc = os.path.join(project, 'Packages/TranscribeCpp/Package.swift')
    text = open(tc).read()
    text, n = re.subn(r'\.binaryTarget\(\s*name:\s*"CTranscribe",.*?checksum:\s*"[0-9a-f]+"\s*\)',
                      f'.binaryTarget(name: "CTranscribe", path: "{xcframework("CTranscribe", "TranscribeCpp")}")', text, flags=re.S)
    if n != 1: sys.exit('could not point CTranscribe at its local copy')
    open(tc, 'w').write(text)
    # The app's own package list points at the unpacked copies too.
    spec = os.path.join(project, 'project.yml')
    text = open(spec).read()
    for key in re.findall(r'^  ([A-Za-z0-9._-]+):\n    url: ', text, flags=re.M):
        block = re.search(r'^  %s:\n((?:    .*\n)+)' % re.escape(key), text, flags=re.M)
        url = re.search(r'url: (\S+)', block.group(1)).group(1)
        name = folder_of[repo_name(url).lower()]
        text = text.replace(block.group(0), f'  {key}:\n    path: {os.path.join(deps, name)}\n')
    open(spec, 'w').write(text)
    subprocess.run(['xcodegen', 'generate'], cwd=project, check=True, capture_output=True)
    print(f'Ready: {project}\nBuild it with:\n  cd "{project}" && xcodebuild -project Nativity.xcodeproj -scheme Nativity -configuration Direct '
          f'-destination "platform=macOS" -derivedDataPath ../dd -skipMacroValidation -skipPackagePluginValidation build')


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'archive': archive()
    elif cmd == 'upload': upload()
    elif cmd == 'restore':
        src = sys.argv[sys.argv.index('--from') + 1] if '--from' in sys.argv else None
        restore(os.path.abspath(src) if src else None)
    else: print(__doc__)
