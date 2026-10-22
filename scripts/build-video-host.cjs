const {execFileSync}=require('node:child_process');
const path=require('node:path');
const fs=require('node:fs');
const root=path.resolve(__dirname,'..');
const bundled=path.join(root,'tools/go/bin/go.exe');
const go=process.env.GO_BIN||(fs.existsSync(bundled)?bundled:'go');
execFileSync(go,['build','-trimpath','-ldflags','-s -w -H windowsgui','-o','runtime/video-host.exe','scripts/video-host.go'],{cwd:root,stdio:'inherit',env:{...process.env,CGO_ENABLED:'0',GOTOOLCHAIN:'local',GOCACHE:path.join(root,'tools/gocache')}});
fs.copyFileSync(path.join(root,'scripts/video-host.go'),path.join(root,'runtime/video-host.go'));
