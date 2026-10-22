// Provider-scoped anime browsing, YouTube discovery and episode continuation.
let selectedAnimeSource=localStorage.getItem('animeSource')||'';
let nextEpisode=null,nextTimer=null,nextCancelled=false;
function prepareNextEpisode(item,id){
 clearInterval(nextTimer);nextTimer=null;nextCancelled=false;$('#next-up').close();
 const videos=(item.videos||[]).filter(v=>v.id&&(v.season??1)>0).sort((a,b)=>(a.season??1)-(b.season??1)||(a.episode??0)-(b.episode??0));
 const at=videos.findIndex(v=>v.id===id);nextEpisode=at>=0&&videos[at+1]?{item,episode:videos[at+1]}:null;
}
function cancelNextEpisode(){clearInterval(nextTimer);nextTimer=null;nextCancelled=true;$('#next-up').close();}
async function playNextEpisode(){const next=nextEpisode;if(!next)return;cancelNextEpisode();stopPlayer();await openDetails(next.item);if(currentItem?.id===next.item.id)findStreams(currentItem,next.episode.id,next.episode);}
function showNextEpisode(){
 if(sourceRun){clearTimeout(sourceRun.timer);sourceRun=null;}
 if(!nextEpisode){stopPlayer();toast('Finished watching.');return;}
 if(nextCancelled||nextTimer)return;
 let left=10;$('#next-up-title').textContent=nextEpisode.episode.title||nextEpisode.episode.name||'Episode '+nextEpisode.episode.episode;
 const draw=()=>$('#next-up-time').textContent='Playing the next episode in '+left+' seconds';draw();$('#next-up').showModal();
 nextTimer=setInterval(()=>{left--;if(left<=0)playNextEpisode();else draw();},1000);
}
function dismissNextEpisode(){cancelNextEpisode();stopPlayer();$('#details').close();}
$('#cancel-next').onclick=dismissNextEpisode;$('#play-next').onclick=playNextEpisode;
$('#next-up').addEventListener('cancel',e=>{e.preventDefault();dismissNextEpisode();});
async function renderAnimeLibrary(host,token){
 const sources=await api['anime-sources']();if(token!==generation)return;
 if(!sources.some(s=>s.id===selectedAnimeSource))selectedAnimeSource=sources[0]?.id||'';
 const source=el('select','source-selector');source.setAttribute('aria-label','Anime source');for(const s of sources){const o=el('option','',s.name);o.value=s.id;source.append(o);}source.value=selectedAnimeSource;
 source.onchange=()=>{selectedAnimeSource=source.value;localStorage.setItem('animeSource',source.value);render();};
 const toolbar=el('div','anime-toolbar');const lanes=el('div','chips');for(const [value,label] of [['sub','Sub · Japanese'],['dub','Dub · English']])lanes.append(button(label,'chip '+(animeAudio===value?'selected':''),()=>{animeAudio=value;localStorage.setItem('animeAudio',value);render();}));toolbar.append(lanes,source);
 host.replaceChildren(heading('Anime',query?'Search results checked against your selected source and audio choice.':'Choose Sub or Dub, then search within your selected source.'),toolbar);
 const results=el('div');host.append(results);results.append(loading('Searching '+(sources.find(s=>s.id===selectedAnimeSource)?.name||'anime')+'…'));
 try{const items=await api['anime-library'](selectedAnimeSource,query,animeAudio,0);if(token!==generation)return;results.replaceChildren(items.length?grid(items):empty('No matching '+animeAudio+' releases','Try the other source in the top-right menu, another title, or the other audio option.'));results.prepend(el('p','subtle','Matching releases found for the first regular episode. Availability can vary by episode.'));let offset=0;const seen=new Set(items.map(i=>i.id));const more=button('Check more titles','secondary load-more',async()=>{more.disabled=true;try{offset+=8;const batch=await api['anime-library'](selectedAnimeSource,query,animeAudio,offset);if(token!==generation)return;const fresh=batch.filter(i=>!seen.has(i.id));fresh.forEach(i=>seen.add(i.id));if(fresh.length){const list=results.querySelector('.grid');if(list)fresh.forEach(i=>list.append(card(i)));else results.prepend(grid(fresh));}more.textContent=fresh.length?'Check more titles':'No matches in this batch · Check more';}catch(e){offset-=8;toast(e.message);}finally{more.disabled=false;}});results.append(more);}catch(e){if(token===generation)results.replaceChildren(empty('This source could not respond',e.message,button('Retry','secondary',render)));}
}
async function renderYouTube(host,token){
 host.replaceChildren(heading('YouTube','Search videos or paste a YouTube link. Playback stays inside MediaHAHA.'));
 if(!query){host.append(el('div','notice','Search above to find videos. No YouTube account or paid player is required.'));return;}
 const results=el('div');results.append(loading('Searching YouTube…'));host.append(results);
 try{const items=await api['youtube-search'](query);if(token!==generation)return;const list=el('div','grid youtube-grid');for(const item of items){const b=card(item,()=>openDetails(item));b.querySelector('p').textContent=[item.channel,item.runtime].filter(Boolean).join(' · ');list.append(b);}results.replaceChildren(items.length?list:empty('No videos found','Try another search.'));}catch(e){if(token===generation)results.replaceChildren(empty('YouTube is unavailable',e.message,button('Retry','secondary',render)));}
}
navigate('home');
