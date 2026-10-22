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
