const musicFormat=s=>Math.floor(s/60)+':'+String(Math.floor(s%60)).padStart(2,'0');
const musicAudio=new Audio();let musicQueue=[],musicIndex=-1,musicRepeat=false,musicShuffle=false;
const musicDock=el('section','music-dock');musicDock.hidden=true;
const musicTitle=el('strong','','Choose a track'),musicTime=el('small'),musicSeek=el('input'),musicVolume=el('input');
musicSeek.type=musicVolume.type='range';musicSeek.min=0;musicSeek.max=100;musicSeek.value=0;musicSeek.setAttribute('aria-label','Music position');musicVolume.min=0;musicVolume.max=1;musicVolume.step=.01;musicVolume.value=1;musicVolume.setAttribute('aria-label','Music volume');
const musicPause=button('Pause','secondary',()=>musicAudio.paused?musicAudio.play().catch(e=>toast(e.message)):musicAudio.pause());
const shuffleButton=button('Shuffle off','secondary',()=>{musicShuffle=!musicShuffle;shuffleButton.textContent='Shuffle '+(musicShuffle?'on':'off');});
const repeatButton=button('Repeat off','secondary',()=>{musicRepeat=!musicRepeat;repeatButton.textContent='Repeat '+(musicRepeat?'on':'off');});
musicDock.append(musicTitle,button('Previous','secondary',()=>stepMusic(-1)),musicPause,button('Next','secondary',()=>stepMusic(1)),shuffleButton,repeatButton,musicSeek,musicTime,musicVolume,button('×','secondary',()=>{musicAudio.pause();musicDock.hidden=true;document.body.classList.remove('music-playing');}));document.body.append(musicDock);
musicSeek.oninput=()=>{if(Number.isFinite(musicAudio.duration))musicAudio.currentTime=Number(musicSeek.value);};musicVolume.oninput=()=>musicAudio.volume=Number(musicVolume.value);
musicAudio.onplay=()=>musicPause.textContent='Pause';musicAudio.onpause=()=>musicPause.textContent='Play';
musicAudio.ontimeupdate=()=>{musicSeek.max=Number.isFinite(musicAudio.duration)?musicAudio.duration:100;musicSeek.value=musicAudio.currentTime;musicTime.textContent=musicFormat(musicAudio.currentTime)+' / '+musicFormat(Number.isFinite(musicAudio.duration)?musicAudio.duration:0);};
musicAudio.onerror=()=>toast('This audio file could not play. It may be missing or use an unsupported codec.');
musicAudio.onended=()=>{if(musicRepeat){musicAudio.currentTime=0;musicAudio.play().catch(e=>toast(e.message));}else stepMusic(1,true);};
async function playMusic(index){if(!musicQueue[index])return;await stopPlayer();musicIndex=index;const track=musicQueue[index];musicTitle.textContent=track.name;musicAudio.src=track.url;musicDock.hidden=false;document.body.classList.add('music-playing');musicAudio.play().catch(e=>toast(e.message));}
function stepMusic(direction,ended=false){if(!musicQueue.length)return;let next=musicIndex+direction;if(musicShuffle&&musicQueue.length>1){const others=musicQueue.map((_,i)=>i).filter(i=>i!==musicIndex);next=others[Math.floor(Math.random()*others.length)];}if(ended&&next>=musicQueue.length)return;playMusic((next+musicQueue.length)%musicQueue.length);}
function renderMusic(host){
 host.replaceChildren(heading('Your music','Your favourites. Your queue. Keep listening while you browse.',button('+ Add music','primary',async()=>{try{state.music=await api['music-import']();render();}catch(e){toast(e.message);}})));
 const tracks=(state.music||[]).filter(f=>f.name.toLowerCase().includes(query.toLowerCase()));
 if(!tracks.length){host.append(empty('Make room for your soundtrack','Import MP3, M4A, FLAC, WAV, Ogg or Opus files from your computer.'));return;}
 host.append(button('▶ Play all','primary',()=>{musicQueue=[...tracks];playMusic(0);}));
 tracks.forEach((track,index)=>{const row=el('div','local-row');const copy=el('div','file-copy');copy.append(el('strong','',track.name),el('small','',track.path));row.append(el('span','file-icon','♫'),copy,button('Play','secondary',()=>{musicQueue=[...tracks];playMusic(index);}),button('Remove','text-button',async()=>{try{state.music=await api['music-remove'](track.id);if(musicQueue[musicIndex]?.id===track.id){musicAudio.pause();musicDock.hidden=true;document.body.classList.remove('music-playing');}const activeId=musicQueue[musicIndex]?.id;musicQueue=musicQueue.filter(f=>f.id!==track.id);musicIndex=musicQueue.findIndex(f=>f.id===activeId);render();}catch(e){toast(e.message);}}));host.append(row);});
}
async function downloadMovie(item,stream){try{const id=await api['download-start']({name:item.name,stream});if(id)toast('Download started. Check Downloads for progress.');}catch(e){toast(e.message);}}
let downloadsTimer;
async function renderDownloads(host){
 clearTimeout(downloadsTimer);const token=generation;
 try{const jobs=await api['downloads-list']();if(page!=='downloads'||token!==generation)return;
 host.replaceChildren(heading('Downloads','Save a source to watch offline. Keep the app open until it finishes.'));
 if(!jobs.length)host.append(empty('Take your movies with you','Open a title, choose a source, then select Download. Completed videos appear in Local library.'));
 for(const job of jobs){const row=el('section','panel');const active=['Preparing','Downloading'].includes(job.status);row.append(el('h3','',job.name),el('p','',job.status+' · '+(job.received/1048576).toFixed(1)+' MB'+(job.total?' / '+(job.total/1048576).toFixed(1)+' MB':'')));if(active){const progress=el('progress');progress.max=job.total||1;if(job.total)progress.value=job.received;progress.setAttribute('aria-label',job.name+' download progress');row.append(progress,button('Cancel','secondary',()=>api['download-cancel'](job.id).catch(e=>toast(e.message))));}if(job.error)row.append(el('p','error',job.error));if(job.status==='Complete')row.append(button('Show in folder','secondary',()=>api['download-reveal'](job.id)),button('Open local library','primary',()=>navigate('local')));host.append(row);}
 downloadsTimer=setTimeout(()=>{if(page==='downloads'&&token===generation)renderDownloads(host);},1500);
 }catch(e){if(page==='downloads')host.replaceChildren(empty('Could not load downloads',e.message));}
}
