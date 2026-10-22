const fs=require('node:fs');const path=require('node:path');const crypto=require('node:crypto');
async function get(url){const r=await fetch(url,{headers:{'User-Agent':'MediaHAHA-development'},signal:AbortSignal.timeout(120000)});if(!r.ok)throw new Error(`Download returned ${r.status}`);return r;}
async function download(url,file,sha){const buffer=Buffer.from(await(await get(url)).arrayBuffer());const actual=crypto.createHash('sha256').update(buffer).digest('hex');if(sha&&sha.replace(/^sha256:/,'')!==actual)throw new Error('Checksum mismatch: '+file);fs.writeFileSync(file,buffer);console.log(path.basename(file),buffer.length,'bytes, SHA256',actual);}
(async()=>{
 fs.mkdirSync('tools',{recursive:true});fs.mkdirSync('runtime/mpv',{recursive:true});
 const [go,releases]=await Promise.all([(await get('https://go.dev/dl/?mode=json')).json(),(await get('https://api.github.com/repos/shinchiro/mpv-winbuild-cmake/releases/latest')).json()]);
 const g=go[0].files.find(f=>f.os==='windows'&&f.arch==='amd64'&&f.kind==='archive');
 const m=releases.assets.find(a=>/^mpv-x86_64-\d.*\.7z$/.test(a.name));if(!m)throw new Error('Could not identify x64 mpv release');
 fs.writeFileSync('runtime/sources.json',JSON.stringify({go:g,mpv:{tag:releases.tag_name,url:m.browser_download_url,digest:m.digest},bitplay:{repository:'https://github.com/aculix/bitplay',commit:'bb366d5102085477b7270d7982e60712cc23fb41'}},null,2));
 await Promise.all([download('https://go.dev/dl/'+g.filename,'tools/go.zip',g.sha256),download(m.browser_download_url,'tools/mpv.7z',m.digest)]);
})().catch(e=>{console.error(e);process.exitCode=1;});
