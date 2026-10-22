const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {NativePlayback}=require('./native.cjs');
module.exports=({app,dialog,shell,handle,state,save,registerFile,runtime,getWindow})=>{
 state.music=(state.music||[]).map(f=>registerFile(f.path,f.id));state.downloads=state.downloads||[];
 for(const job of state.downloads)if(['Preparing','Downloading'].includes(job.status))job.status='Interrupted';
 const jobs=new Map();
 handle('music-import',async()=>{const r=await dialog.showOpenDialog(getWindow(),{title:'Add music',properties:['openFile','multiSelections'],filters:[{name:'Audio',extensions:['mp3','m4a','aac','flac','wav','ogg','opus','webm']}]});if(!r.canceled)for(const file of r.filePaths)if(!state.music.some(f=>f.path===file))state.music.push(registerFile(file));save();return state.music;});
 handle('music-remove',id=>{state.music=state.music.filter(f=>f.id!==id);save();return state.music;});
 handle('downloads-list',()=>state.downloads);
 handle('download-cancel',id=>{jobs.get(id)?.abort();return true;});
 handle('download-reveal',id=>{const j=state.downloads.find(j=>j.id===id);if(j?.status==='Complete')shell.showItemInFolder(j.path);});
 handle('download-start',async({name,stream})=>{
  if(jobs.size>=2)throw Error('Two downloads are already running. Wait or cancel one first.');
  const torrent=!!(stream.infoHash||stream.url?.startsWith('magnet:'));
  if(!torrent){require('./core.cjs').httpUrl(stream.url);if(/\.(m3u8|mpd)(?:[?#]|$)/i.test(stream.url))throw Error('Choose a direct video file or torrent to download.');}
  const filename=String(stream.behaviorHints?.filename||name||'Movie').replace(/[<>:"/\\|?*\x00-\x1f]/g,'_').slice(0,160);
  const ext=torrent?'.mkv':(new URL(stream.url).pathname.match(/\.(mp4|mkv|webm|mov|avi|m4v)$/i)?.[0]||'.mp4');
  const r=await dialog.showSaveDialog(getWindow(),{title:'Save movie',defaultPath:path.join(app.getPath('downloads'),/\.(mp4|mkv|webm|mov|avi|m4v)$/i.test(filename)?filename:filename+ext)});
  if(r.canceled)return null;
  if(fs.existsSync(r.filePath))throw Error('Choose a new filename; existing files are kept.');
  if(jobs.size>=2)throw Error('Two downloads are already running.');
  const job={id:crypto.randomUUID(),name:String(name||'Movie'),path:r.filePath,status:'Preparing',received:0,total:0};
  const controller=new AbortController();jobs.set(job.id,controller);state.downloads.unshift(job);save();
  (async()=>{let engine;try{
   let url=stream.url,headers=stream.behaviorHints?.proxyHeaders?.request||{};
   if(torrent){engine=new NativePlayback(runtime,path.join(app.getPath('userData'),'download-cache',job.id),()=>{});controller.signal.addEventListener('abort',()=>engine.stop(),{once:true});const p=await engine.prepare(stream);if(p.selected==null)throw Error('This torrent contains multiple videos. Choose a source identifying a specific file.');url=engine.torrentUrl(p.sessionId,p.selected);headers={Authorization:engine.auth};}
   controller.signal.throwIfAborted();job.status='Downloading';
   await require('./downloads.cjs').transfer(url,job.path,{signal:controller.signal,headers,progress:(received,total)=>{job.received=received;job.total=total;}});
   job.status='Complete';state.local.push(registerFile(job.path));
  }catch(e){job.status=controller.signal.aborted?'Cancelled':'Failed';job.error=controller.signal.aborted?'':e.message;}
  finally{await engine?.stop();if(engine)await fs.promises.rm(engine.data,{recursive:true,force:true}).catch(()=>{});jobs.delete(job.id);save();}})();
  return job.id;
 });
 app.on('before-quit',()=>{for(const c of jobs.values())c.abort();});
};
