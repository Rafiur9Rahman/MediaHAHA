const {execFile}=require('node:child_process');
const path=require('node:path');
function youtubeId(value){
 if(/^[\w-]{11}$/.test(value))return value;
 try{const u=new URL(value);if(!['youtube.com','www.youtube.com','m.youtube.com','youtu.be'].includes(u.hostname))throw Error();const id=u.hostname==='youtu.be'?u.pathname.slice(1):u.searchParams.get('v')||u.pathname.match(/^\/(?:shorts|live|embed)\/([\w-]{11})/)?.[1];if(/^[\w-]{11}$/.test(id||''))return id;}catch{}
 throw new Error('Use a YouTube video link or video ID.');
}
function run(runtime,args){return new Promise((resolve,reject)=>execFile(path.join(runtime,'yt-dlp.exe'),['--ignore-config','--no-warnings','--socket-timeout','15','--retries','1','--js-runtimes','node:'+path.join(runtime,'node.exe'),...args],{windowsHide:true,timeout:65000,maxBuffer:20*1024*1024},(err,out,stderr)=>{if(err)return reject(new Error(stderr.trim().slice(-700)||'YouTube could not respond. Please retry.'));try{resolve(JSON.parse(out));}catch{reject(new Error('YouTube returned an unreadable response.'));}}));}
function item(v){return {id:youtubeId(v.id),type:'youtube',name:v.title||'YouTube video',poster:v.thumbnail||v.thumbnails?.at(-1)?.url||'',background:v.thumbnail||v.thumbnails?.at(-1)?.url||'',description:v.description||'',channel:v.channel||v.uploader||'',runtime:v.duration?Math.ceil(v.duration/60)+' min':'',duration:v.duration};}
async function search(runtime,query){
 query=String(query||'Blender open movies').trim().slice(0,200);
 if(/^https?:/.test(query)){const id=youtubeId(query);const data=await run(runtime,['--skip-download','--dump-single-json','--no-playlist','--ignore-no-formats-error','https://www.youtube.com/watch?v='+id]);return [item(data)];}
 const data=await run(runtime,['--flat-playlist','--dump-single-json','--playlist-end','18','ytsearch18:'+query]);return (data.entries||[]).filter(v=>v.id).map(item);
}
async function resolve(runtime,id){
 id=youtubeId(id);const data=await run(runtime,['--no-playlist','--skip-download','--dump-single-json','--format','bv*[height<=1080]+ba/b','https://www.youtube.com/watch?v='+id]);
 const formats=data.requested_formats||[data];const video=formats.find(f=>f.vcodec&&f.vcodec!=='none')||formats[0];const audio=formats.find(f=>f.vcodec==='none');
 if(!video?.url)throw new Error('No playable YouTube stream was returned.');
 return {url:video.url,audioUrl:audio?.url,behaviorHints:{proxyHeaders:{request:video.http_headers||data.http_headers||{}}}};
}
module.exports={youtubeId,search,resolve};
