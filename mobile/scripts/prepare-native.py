#!/usr/bin/env python3
"""Prepare pinned native build dependencies; run from any directory on the Mac."""
from pathlib import Path
import hashlib,json,os,subprocess,tarfile,urllib.request
root=Path(__file__).resolve().parents[2]
manifest=json.loads((root/'mobile/dependencies.json').read_text())
tools=root/'tools'
tools.mkdir(exist_ok=True)
def archive(component,name):
    config=manifest[component]
    destination=tools/name
    if not destination.exists():
        print('Downloading',config['url'],flush=True)
        urllib.request.urlretrieve(config['url'],destination)
    digest=hashlib.file_digest(destination.open('rb'),'sha256').hexdigest() if hasattr(hashlib,'file_digest') else hashlib.sha256(destination.read_bytes()).hexdigest()
    if digest != config['sha256']:raise RuntimeError('Checksum mismatch: '+str(destination))
    return destination
if not (tools/'go/bin/go').exists():
    with tarfile.open(archive('go','go1.27.3.darwin-arm64.tar.gz')) as bundle: bundle.extractall(tools)
env=os.environ.copy()
env.update(PATH=str(tools/'go/bin')+':'+str(tools/'bin')+':'+env['PATH'],GOPATH=str(tools/'gopath'),GOCACHE=str(tools/'go-cache'),GOBIN=str(tools/'bin'))
(tools/'bin').mkdir(exist_ok=True)
version=manifest['gomobile']['version']
for name in ['gomobile','gobind']:
    subprocess.run([str(tools/'go/bin/go'),'install','golang.org/x/mobile/cmd/'+name+'@'+version],env=env,check=True)
vendor=root/'mobile/Vendor'
vendor.mkdir(exist_ok=True)
if not (vendor/'MobileVLCKit.xcframework').exists():
    import shutil
    with tarfile.open(archive('vlc','MobileVLCKit-3.7.3.tar.xz')) as bundle:
        members=[m for m in bundle if m.name.startswith('MobileVLCKit-binary/MobileVLCKit.xcframework/')]
        bundle.extractall(tools,members=members)
    shutil.move(str(tools/'MobileVLCKit-binary/MobileVLCKit.xcframework'),vendor/'MobileVLCKit.xcframework')
subprocess.run([str(root/'mobile/scripts/build-torrent.sh')],env=env,check=True)
print('Native dependencies ready; open mobile/MediaHAHA.xcodeproj')
