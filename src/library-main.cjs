const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {NativePlayback}=require('./native.cjs');
module.exports=({app,dialog,shell,handle,state,save,registerFile,runtime,getWindow})=>{
 state.downloads=state.downloads||[];
 for(const job of state.downloads)if(['Queued','Preparing','Downloading'].includes(job.status))job.status='Interrupted';
 const jobs=new Map(),queue=[];
 let quitting=false;
 const sourceKey=stream=>crypto.createHash('sha256').update(JSON.stringify([stream.infoHash||stream.url||'',stream.fileIdx??null,stream.behaviorHints?.filename||''])).digest('hex');
 const safeName=name=>String(name||'Video').replace(/[<>:"/\\|?*\x00-\x1f]/g,'_').replace(/[. ]+$/,'').slice(0,140)||'Video';
 const supported=s=>!!s.infoHash||s.url?.startsWith('magnet:')||(/^https?:/.test(s.url||'')&&!/\.(m3u8|mpd)(?:[?#]|$)/i.test(s.url));
 function pump(){if(quitting)return;while(jobs.size<2&&queue.length){const task=queue.shift();if(task.job.status==='Queued')run(task);}}
 function enqueue({name,stream,itemId,episodeId},destination){
  if(!supported(stream))throw Error('Choose a direct video file or torrent.');
  const key=sourceKey(stream);
  const duplicate=state.downloads.find(j=>j.sourceKey===key&&j.episodeId===episodeId&&(['Queued','Preparing','Downloading'].includes(j.status)||(j.status==='Complete'&&fs.existsSync(j.path))));
  if(duplicate)return duplicate.id;
  const job={id:crypto.randomUUID(),name:String(name||'Movie'),path:destination,status:'Queued',received:0,total:0,sourceKey:key,sourceName:stream.name||stream.provider||'Source',itemId,episodeId};
  state.downloads.unshift(job);queue.push({job,stream});save();pump();return job.id;
 }
 handle('download-history',streams=>streams.map(s=>{const matches=state.downloads.filter(j=>j.sourceKey===sourceKey(s));return matches.find(j=>j.status==='Complete'&&fs.existsSync(j.path))||matches.find(j=>['Queued','Preparing','Downloading'].includes(j.status))||null;}));
 handle('download-batch',async entries=>{
  if(!Array.isArray(entries)||!entries.length||entries.length>1000)throw Error('Select between 1 and 1000 episodes.');
  if(entries.some(e=>!e?.stream||!supported(e.stream)))throw Error('One or more episodes has no downloadable source.');
  const chosen=await dialog.showOpenDialog(getWindow(),{title:'Choose episode download folder',properties:['openDirectory','createDirectory']});if(chosen.canceled)return null;
  const ids=[];for(const entry of entries){
   const ext=entry.stream.behaviorHints?.filename?.match(/\.(mp4|mkv|webm|avi|mov)$/i)?.[0]||entry.stream.url?.split('?')[0].match(/\.(mp4|mkv|webm|avi|mov)$/i)?.[0]||'.mkv';
   let destination=path.join(chosen.filePaths[0],safeName(entry.name)+ext),n=1;
   while(fs.existsSync(destination)||state.downloads.some(j=>j.path===destination))destination=path.join(chosen.filePaths[0],safeName(entry.name)+' ('+(n++)+')'+ext);
   ids.push(enqueue(entry,destination));
  }return ids;
 });
 handle('downloads-list',()=>state.downloads);
 handle('download-cancel',id=>{const j=state.downloads.find(j=>j.id===id);if(j?.status==='Queued'){j.status='Cancelled';save();}jobs.get(id)?.abort();return true;});
 handle('download-reveal',id=>{const j=state.downloads.find(j=>j.id===id);if(j?.status==='Complete')shell.showItemInFolder(j.path);});
 handle('download-start',async({name,stream,itemId,episodeId})=>{
  const torrent=!!(stream.infoHash||stream.url?.startsWith('magnet:'));
  if(!torrent){require('./core.cjs').httpUrl(stream.url);if(/\.(m3u8|mpd)(?:[?#]|$)/i.test(stream.url))throw Error('Choose a direct video file or torrent to download.');}
  const filename=String(stream.behaviorHints?.filename||name||'Movie').replace(/[<>:"/\\|?*\x00-\x1f]/g,'_').slice(0,160);
  const ext=torrent?'.mkv':(new URL(stream.url).pathname.match(/\.(mp4|mkv|webm|mov|avi|m4v)$/i)?.[0]||'.mp4');
  const r=await dialog.showSaveDialog(getWindow(),{title:'Save movie',defaultPath:path.join(app.getPath('downloads'),/\.(mp4|mkv|webm|mov|avi|m4v)$/i.test(filename)?filename:filename+ext)});
  if(r.canceled)return null;
  if(fs.existsSync(r.filePath))throw Error('Choose a new filename; existing files are kept.');
  return enqueue({name,stream,itemId,episodeId},r.filePath);
 });
 function run({job,stream}){
  const torrent=!!(stream.infoHash||stream.url?.startsWith('magnet:'));
  job.status='Preparing';const controller=new AbortController();jobs.set(job.id,controller);save();
  (async()=>{let engine;try{
   let url=stream.url,headers=stream.behaviorHints?.proxyHeaders?.request||{};
   if(torrent){engine=new NativePlayback(runtime,path.join(app.getPath('userData'),'download-cache',job.id),()=>{});controller.signal.addEventListener('abort',()=>engine.stop(),{once:true});const p=await engine.prepare(stream);if(p.selected==null)throw Error('This torrent contains multiple videos. Choose a source identifying a specific file.');url=engine.torrentUrl(p.sessionId,p.selected);headers={Authorization:engine.auth};}
   controller.signal.throwIfAborted();job.status='Downloading';
   await require('./downloads.cjs').transfer(url,job.path,{signal:controller.signal,headers,progress:(received,total)=>{job.received=received;job.total=total;}});
   job.status='Complete';state.local.push(registerFile(job.path));
  }catch(e){job.status=controller.signal.aborted?'Cancelled':'Failed';job.error=controller.signal.aborted?'':e.message;}
  finally{await engine?.stop();if(engine)await fs.promises.rm(engine.data,{recursive:true,force:true}).catch(()=>{});jobs.delete(job.id);save();pump();}})();
 }
 app.on('before-quit',()=>{quitting=true;for(const c of jobs.values())c.abort();});
};
