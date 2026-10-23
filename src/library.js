async function downloadMovie(item,stream,id=item.id,episode){try{const jobId=await api['download-start']({name:downloadName(item,episode),stream,itemId:item.id,episodeId:id});if(jobId){toast('Download queued. Check Downloads for progress.');await refreshDownloadBadges();}}catch(e){toast(e.message);}}
let downloadsTimer;
async function renderDownloads(host){
 clearTimeout(downloadsTimer);const token=generation;
 try{const jobs=await api['downloads-list']();if(page!=='downloads'||token!==generation)return;
 host.replaceChildren(heading('Downloads','Save a source to watch offline. Keep the app open until it finishes.'));
 if(!jobs.length)host.append(empty('Take your movies with you','Open a title, choose a source, then select Download. Completed videos appear in Local library.'));
 for(const job of jobs){const row=el('section','panel');const active=['Queued','Preparing','Downloading'].includes(job.status);row.append(el('h3','',job.name),el('p','',job.status+' · '+(job.received/1048576).toFixed(1)+' MB'+(job.total?' / '+(job.total/1048576).toFixed(1)+' MB':'')));if(active){const progress=el('progress');progress.max=job.total||1;if(job.total)progress.value=job.received;progress.setAttribute('aria-label',job.name+' download progress');row.append(progress,button('Cancel','secondary',()=>api['download-cancel'](job.id).catch(e=>toast(e.message))));}if(job.error)row.append(el('p','error',job.error));if(job.status==='Complete')row.append(button('Show in folder','secondary',()=>api['download-reveal'](job.id)),button('Open local library','primary',()=>navigate('local')));host.append(row);}
 downloadsTimer=setTimeout(()=>{if(page==='downloads'&&token===generation)renderDownloads(host);},1500);
 }catch(e){if(page==='downloads')host.replaceChildren(empty('Could not load downloads',e.message));}
}
function downloadable(s){return !!s.infoHash||s.url?.startsWith('magnet:')||(/^https?:\/\//i.test(s.url||'')&&!/\.(m3u8|mpd)(?:[?#]|$)/i.test(s.url));}
function downloadName(item,episode){return item.name+(episode?' - S'+String(episode.season??1).padStart(2,'0')+'E'+String(episode.episode??1).padStart(2,'0'):'');}
async function refreshDownloadBadges(){const rows=[...document.querySelectorAll('.download-source-row')].filter(r=>r.downloadStream);if(!rows.length)return;try{const history=await api['download-history'](rows.map(r=>r.downloadStream));rows.forEach((row,i)=>{if(!row.isConnected)return;const job=history[i];row.classList.toggle('downloaded-source',job?.status==='Complete');row.querySelector('.download-badge')?.remove();if(job){row.append(el('span','download-badge',job.status==='Complete'?'✓ Downloaded from this source':job.status));row.downloadButton.disabled=true;}else row.downloadButton.disabled=!downloadable(row.downloadStream);});}catch(e){toast(e.message);}}
async function downloadEpisodes(item,episodes){
 if(!episodes.length)return;const host=$('#sources');if(!host)return;
 const mode=isAnime(item)?animeAudio:undefined,provider=item.animeProvider;
 const panel=el('section','panel'),status=el('p'),errors=el('div');let cancelled=false;const cancel=button('Cancel','secondary',()=>{cancelled=true;status.textContent='Cancelled';});panel.append(heading('Download episodes','Uses your selected source and Sub/Dub preference. Previously downloaded sources are preferred.'),status,cancel,errors);host.replaceChildren(panel);host.scrollIntoView({behavior:'smooth',block:'start'});
 const entries=[],failed=[];
 for(const [index,episode] of episodes.entries()){
  if(cancelled||!panel.isConnected)return;status.textContent='Finding sources · '+(index+1)+' / '+episodes.length;
  try{const result=await api.streams(item.type,episode.id,mode,provider);const candidates=result.streams.filter(downloadable);if(!candidates.length)throw Error('No downloadable source');const history=await api['download-history'](candidates);const previous=history.findIndex(j=>j?.status==='Complete');const stream=candidates[previous>=0?previous:0];entries.push({name:downloadName(item,episode),stream,itemId:item.id,episodeId:episode.id});}catch(e){failed.push(downloadName(item,episode)+': '+e.message);}
 }
 if(cancelled||!panel.isConnected)return;cancel.remove();status.textContent=entries.length+' episodes ready'+(failed.length?' · '+failed.length+' unavailable':'');for(const error of failed)errors.append(el('p','error',error));
 if(entries.length){const start=button('Choose folder & download '+entries.length+' episodes','primary',async()=>{start.disabled=true;try{const ids=await api['download-batch'](entries);if(ids){status.textContent=ids.length+' episodes queued. Two download at a time; completed files are skipped.';start.remove();panel.append(button('View downloads','secondary',()=>{$('#details').close();navigate('downloads');}));}}catch(e){toast(e.message);}finally{start.disabled=false;}});panel.append(start);}
}
