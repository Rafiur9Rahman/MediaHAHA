const {spawn}=require('node:child_process');
const net=require('node:net');
const fs=require('node:fs');
const path=require('node:path');
const crypto=require('node:crypto');
const delay=ms=>new Promise(r=>setTimeout(r,ms));
const VIDEO=/\.(mkv|mp4|m4v|webm|avi|mov|ts|m2ts|mpeg|mpg|wmv|flv|ogv)$/i;
function magnetFor(stream){
 if(stream.url?.startsWith('magnet:?'))return stream.url;
 if(!/^[a-f\d]{40}$/i.test(stream.infoHash||''))throw new Error('Invalid torrent info hash.');
 const u=new URL('magnet:?xt=urn:btih:'+stream.infoHash);
 for(const s of stream.sources||[]){if(s.startsWith('tracker:'))u.searchParams.append('tr',s.slice(8));}
 for(const tr of ['udp://tracker.opentrackr.org:1337/announce','udp://open.stealth.si:80/announce'])u.searchParams.append('tr',tr);
 return u.href;
}
function selectFile(files,stream){
 const videos=files.filter(f=>VIDEO.test(f.name));
 if(Number.isInteger(stream.fileIdx)){const f=videos.find(f=>f.index===stream.fileIdx);if(f)return f;}
 const wanted=stream.behaviorHints?.filename;
 if(wanted){const matched=videos.filter(f=>f.name.replaceAll('\\','/').endsWith(wanted.replaceAll('\\','/')));if(matched.length===1)return matched[0];}
 return videos.length===1?videos[0]:null;
}
class NativePlayback{
 constructor(runtime,data,onProgress){this.runtime=runtime;this.data=data;this.onProgress=onProgress;this.serial=0;this.pending=new Map();this.status={active:false};this.token=0;}
 available(){return fs.existsSync(path.join(this.runtime,'mpv','mpv.exe'))&&fs.existsSync(path.join(this.runtime,'video-host.exe'))&&process.env.MEDIAHAHA_BROWSER_PLAYER!=='1';}
 async backend(){
  if(this.backendReady)return;
  if(this.startingBackend)return this.startingBackend;
  this.startingBackend=(async()=>{
   if(!fs.existsSync(path.join(this.runtime,'bitplay.exe')))throw new Error('The torrent runtime is missing. Rebuild the desktop package.');
   this.port=await new Promise((resolve,reject)=>{const s=net.createServer();s.on('error',reject);s.listen(0,'127.0.0.1',()=>{const p=s.address().port;s.close(()=>resolve(p));});});
   const secret=crypto.randomBytes(24).toString('hex');this.auth='Basic '+Buffer.from('mediahaha:'+secret).toString('base64');
   const cwd=path.join(this.data,'bitplay');fs.mkdirSync(cwd,{recursive:true});
   this.backendProcess=spawn(path.join(this.runtime,'bitplay.exe'),[],{cwd,windowsHide:true,stdio:'ignore',env:{...process.env,BITPLAY_PORT:String(this.port),BITPLAY_AUTH_USERNAME:'mediahaha',BITPLAY_AUTH_PASSWORD:secret}});
   let failure;this.backendProcess.on('error',e=>failure=e);this.backendProcess.on('exit',()=>this.backendReady=false);
   for(let i=0;i<80;i++){if(failure)throw failure;try{await this.request('/capabilities');this.backendReady=true;return;}catch{}await delay(100);}
   throw new Error('The torrent engine could not start.');
  })();
  try{await this.startingBackend;}finally{this.startingBackend=null;}
 }
 async request(route,options={}){const r=await fetch(`http://127.0.0.1:${this.port}/api/v1${route}`,{...options,headers:{Authorization:this.auth,'Content-Type':'application/json'},signal:options.signal||AbortSignal.timeout(10000)});const value=await r.json();if(!r.ok)throw new Error(value.error||'Torrent engine request failed');return value;}
 async prepare(stream){
  await this.stop();const token=this.token;
  this.status={active:true,phase:'Connecting to torrent peers…'};
  await this.backend();if(token!==this.token)throw new Error('Playback canceled.');
  this.abort=new AbortController();
  try{
   const added=await this.request('/torrent/add',{method:'POST',body:JSON.stringify(stream.torrentData?{torrent:stream.torrentData}:{magnet:magnetFor(stream)}),signal:AbortSignal.any([this.abort.signal,AbortSignal.timeout(190000)])});
   if(token!==this.token)throw new Error('Playback canceled.');
   const files=await this.request(`/torrent/${added.sessionId}`);this.sessionId=added.sessionId;this.files=files;
   const selected=selectFile(files,stream);this.status={active:true,phase:selected?'Ready to play':'Choose a video file'};
   return {sessionId:added.sessionId,files:files.filter(f=>VIDEO.test(f.name)),selected:selected?.index};
  }catch(e){this.status={active:false,error:e.name==='TimeoutError'?'No peers responded in time. Try another source.':e.message};throw new Error(this.status.error);}
 }
 torrentUrl(sessionId,index){if(sessionId!==this.sessionId||!this.files?.some(f=>f.index===index&&VIDEO.test(f.name)))throw new Error('Choose a video from the active torrent.');return `http://127.0.0.1:${this.port}/api/v1/torrent/${sessionId}/stream/${index}`;}
 async play(url,record,stream={},windowId){
  this.closePlayer();this.record=record;this.audioMode=stream.audioMode;this.status={active:true,phase:'Buffering video…',time:0,duration:0,tracks:[]};
  const pipe='\\\\.\\pipe\\mediahaha-'+crypto.randomUUID();
  const args=['--no-config','--load-scripts=no','--ytdl=no','--input-default-bindings=yes','--force-window=yes','--keep-open=no','--osc=yes','--hwdec=auto-safe','--cache=yes','--demuxer-max-bytes=134217728','--demuxer-max-back-bytes=33554432','--alang=eng,en,jpn,ja','--slang=eng,en','--force-media-title='+record.item.name,'--title=MediaHAHA · '+record.item.name,'--input-ipc-server='+pipe];
  if(windowId){
   fs.mkdirSync(this.data,{recursive:true});const input=path.join(this.data,'embedded-input.conf');
   fs.writeFileSync(input,'ESC script-message app-escape\nF11 script-message app-fullscreen\nf script-message app-fullscreen\nq script-message app-close\nSPACE cycle pause\nLEFT seek -5\nRIGHT seek 5\nMBTN_LEFT_DBL script-message app-fullscreen\n');
   args.push('--wid='+windowId,'--window-dragging=no','--input-builtin-dragging=no','--osc=no','--input-default-bindings=no','--input-cursor=yes','--input-vo-keyboard=yes','--input-conf='+input,'--script='+path.join(this.runtime,'embedded-controls.lua'));
  }
  if(record.resumeAt>0)args.push('--start='+record.resumeAt);
  args.push('--volume-max=300','--volume='+(this.volume??100));
  if(stream.audioUrl){const u=new URL(stream.audioUrl);if(!['http:','https:'].includes(u.protocol))throw Error('Invalid audio stream.');args.push('--audio-file='+u.href);}
  if(stream.audioMode==='sub')args.push('--alang=jpn,ja','--slang=eng,en','--subs-with-matching-audio=yes');
  if(stream.audioMode==='dub')args.push('--alang=eng,en','--sid=no');
  if(process.env.MEDIAHAHA_TEST_MUTE==='1')args.push('--mute=yes');
  const headers=stream.behaviorHints?.proxyHeaders?.request||{};
  if(this.sessionId&&url.startsWith(`http://127.0.0.1:${this.port}/`))args.push('--http-header-fields=Authorization: '+this.auth);
  else for(const [key,value] of Object.entries(headers)){if(/^(referer|origin|user-agent|cookie|authorization)$/i.test(key)&&!/[\r\n]/.test(String(value)))args.push(`--http-header-fields-append=${key}: ${value}`);}
  args.push('--',url);
  const proc=spawn(path.join(this.runtime,'mpv','mpv.exe'),args,{windowsHide:true,stdio:'ignore'});this.player=proc;
  let failure;proc.on('error',e=>failure=e);
  proc.on('exit',()=>{if(this.player!==proc)return;this.flush();this.status.active=false;this.status.phase=this.status.error?'Playback failed':'Player closed';this.socket?.destroy();this.socket=null;this.player=null;this.stopBackend();});
  for(let i=0;i<80;i++){
   if(failure)throw failure;
   if(proc.exitCode!==null)throw new Error('The native player could not open this source. Try another source.');
   try{this.socket=await new Promise((resolve,reject)=>{const s=net.connect(pipe);s.once('connect',()=>{s.removeListener('error',reject);resolve(s);});s.once('error',reject);});break;}catch{await delay(100);}
  }
  if(!this.socket)throw new Error('Could not connect to the native player.');
  let buffer='';this.socket.on('error',()=>{});this.socket.on('data',data=>{buffer+=data;let p;while((p=buffer.indexOf('\n'))>=0){const line=buffer.slice(0,p);buffer=buffer.slice(p+1);try{this.event(JSON.parse(line));}catch{}}});
  for(const [i,name] of ['time-pos','duration','track-list','pause','demuxer-cache-state','mouse-pos','volume'].entries())this.command(['observe_property',i+1,name]).catch(()=>{});
  if(windowId)await this.command(['script-message','embedded-native-volume','yes']);
  return true;
 }
 event(e){
  if(e.event==='end-file'&&e.reason==='eof')this.onAction?.('ended');
  if(e.event==='client-message'&&['app-escape','app-fullscreen','app-close','app-episodes','app-tracks','app-source','app-next'].includes(e.args?.[0]))this.onAction?.(e.args[0].slice(4));
  if(e.event==='property-change'&&e.name==='mouse-pos'&&e.data?.hover)this.onAction?.('controls');
  if(e.request_id){const p=this.pending.get(e.request_id);if(p){this.pending.delete(e.request_id);clearTimeout(p.timer);e.error==='success'?p.resolve(e.data):p.reject(new Error(e.error));}}
  if(e.event==='file-loaded')this.status.phase='Playing · Progress is saved automatically';
  if(e.event==='end-file'&&e.reason==='error')this.status.error='This source failed to play. Try another stream.';
  if(e.event==='property-change'){
   if(e.name==='time-pos'&&Number.isFinite(e.data)){this.status.time=e.data;if(Date.now()-(this.lastSave||0)>5000){this.flush();this.lastSave=Date.now();}}
   if(e.name==='duration'&&Number.isFinite(e.data))this.status.duration=e.data;
   if(e.name==='track-list'){
    this.status.tracks=(e.data||[]).map(t=>this.record?.item.type==='youtube'&&t.external?{...t,title:'YouTube audio'}:t);this.status.audioNotice='';
    const tracks=this.status.tracks,has=(type,pattern)=>tracks.some(t=>t.type===type&&pattern.test(t.lang||''));
    if(tracks.length&&this.audioMode==='dub'&&!has('audio',/^(eng|en)$/i))this.status.audioNotice='English dub is not identified in this release. Choose another source or check Audio tracks.';
    if(tracks.length&&this.audioMode==='sub'&&(!has('audio',/^(jpn|ja)$/i)||!has('sub',/^(eng|en)$/i)))this.status.audioNotice='Japanese audio or English subtitles are not identified. Check tracks or choose another source; subtitles may be burned in.';
   }
   if(e.name==='pause')this.status.paused=e.data;
   if(e.name==='volume'&&Number.isFinite(e.data)){this.volume=e.data;this.status.volume=e.data;}
   if(e.name==='demuxer-cache-state')this.status.buffering=e.data?.['underrun']||false;
  }
 }
 command(command){if(!this.socket)return Promise.reject(new Error('No active player'));const id=++this.serial;return new Promise((resolve,reject)=>{const timer=setTimeout(()=>{this.pending.delete(id);reject(new Error('Player command timed out'));},5000);this.pending.set(id,{resolve,reject,timer});this.socket.write(JSON.stringify({command,request_id:id})+'\n');});}
 flush(){if(this.record&&this.status.time>1)this.onProgress({...this.record,time:this.status.time,duration:this.status.duration||0,updatedAt:Date.now(),resumeAt:undefined});}
 closePlayer(){this.flush();if(this.player){const p=this.player;this.player=null;p.kill();}this.socket?.destroy();this.socket=null;for(const p of this.pending.values()){clearTimeout(p.timer);p.reject(new Error('Player closed'));}this.pending.clear();}
 stopBackend(){this.abort?.abort();this.backendProcess?.kill();this.backendProcess=null;this.backendReady=false;this.sessionId=null;this.files=null;}
 async stop(){this.token++;this.closePlayer();this.stopBackend();this.status={active:false};}
 async purge(){await this.stop();await this.backend();try{return await this.request('/cache/purge',{method:'POST'});}finally{this.stopBackend();}}
 async snapshot(){
  if(this.sessionId&&Date.now()-(this.lastStats||0)>2000){this.lastStats=Date.now();try{const stats=await this.request('/sessions');const list=Array.isArray(stats)?stats:stats.sessions||[];const current=list.find(s=>s.id===this.sessionId||s.sessionId===this.sessionId)||list[0];if(current)this.status.torrent={peers:current.peers,downloaded:current.complete};}catch{}}
  return this.status;
 }
}
module.exports={NativePlayback,magnetFor,selectFile};


