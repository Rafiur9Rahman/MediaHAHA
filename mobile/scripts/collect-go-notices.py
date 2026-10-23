#!/usr/bin/env python3
"""Collect dependency notices after go list -m -json all (input on stdin)."""
import json,sys
from pathlib import Path
text=sys.stdin.read(); decoder=json.JSONDecoder(); modules=[]
while text.strip():
    text=text.lstrip(); item,end=decoder.raw_decode(text); modules.append(item); text=text[end:]
result=['MediaHAHA embedded torrent engine: dependency notices\n','Go runtime: see Go-BSD.txt. Torrent engine: see anacrolix-torrent-MPL-2.0.txt.\n']
for module in modules:
    if module.get('Main'):continue
    result.append('\n'+'='*72+'\n'+module['Path']+' '+module.get('Version','')+'\n')
    folder=Path(module.get('Dir','/nonexistent'))
    notices=sorted(p for p in folder.glob('*') if p.is_file() and p.name.upper().split('.')[0] in ['LICENSE','COPYING','NOTICE','COPYRIGHT'])
    if not notices:result.append('Source and license: https://pkg.go.dev/'+module['Path']+'@'+module.get('Version','')+'\n')
    for notice in notices:result.append('\n'+notice.name+'\n'+notice.read_text(errors='replace')+'\n')
root=Path(__file__).resolve().parents[1]
(root/'Licenses/Go-dependency-notices.txt').write_text('\n'.join(line.rstrip() for line in ''.join(result).splitlines()).rstrip() + '\n')
