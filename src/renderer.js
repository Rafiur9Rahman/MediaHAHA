const $ = s => document.querySelector(s);
const api = window.media;
let state, page = 'home', query = '', genre = '', generation = 0, currentItem, playback, hls, subtitleUrl, saveTime = 0;
let nativeMode=false,nativePoll,nativeGeneration=0,nativeLayoutFrame;
function syncNativeSurface(force=false){
 const surface=$('#native-surface');if(!nativeMode||!surface)return;
 const r=surface.getBoundingClientRect();const bounds={x:r.x,y:r.y,width:r.width,height:r.height,scale:window.devicePixelRatio,visible:$('#player-dialog').open&&!document.hidden&&!$('#playback-options').open&&!$('#next-up').open};
 const signature=JSON.stringify(bounds);if(force||surface.dataset.bounds!==signature){surface.dataset.bounds=signature;api['native-bounds'](bounds).catch(()=>{});}
 nativeLayoutFrame=requestAnimationFrame(()=>syncNativeSurface());
}
let controlsTimer;
function revealControls(){if(!nativeMode)return;const d=$('#player-dialog');d.classList.toggle('controls-hidden',d.classList.contains('native-fullscreen'));}
function clearNativeLayout(){cancelAnimationFrame(nativeLayoutFrame);clearTimeout(controlsTimer);$('#player-dialog').classList.remove('native-fullscreen','controls-hidden','native-active','video-ready');}
async function toggleNativeFullscreen(){const full=await api['native-fullscreen']();$('#player-dialog').classList.toggle('native-fullscreen',full);const b=$('#native-fullscreen');if(b)b.textContent=full?'Exit fullscreen':'Fullscreen';revealControls();}

const labels = { downloads:'Downloads', youtube:'YouTube', home:'Explore', movie:'Movies', series:'TV shows', anime:'Anime', watchlist:'Your watchlist', history:'Continue watching', local:'Local library', addons:'Addons & sources' };
function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
function button(text, cls, action) { const b = el('button', cls, text); b.type = 'button'; b.addEventListener('click', action); return b; }
function safeImage(url) { try { return ['https:', 'http:'].includes(new URL(url).protocol) ? url : ''; } catch { return ''; } }
function picture(url, alt = '') { const img = el('img'); img.src = safeImage(url); img.alt = alt; img.loading = 'lazy'; img.addEventListener('error', () => img.remove()); return img; }
function toast(message) { $('#toast').textContent = message; $('#toast').hidden = false; clearTimeout(toast.timer); toast.timer = setTimeout(() => $('#toast').hidden = true, 4500); }
function plain(text) { return String(text || '').replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&#039;/g,"'").replace(/&quot;/g,'"'); }
function heading(title, sub, action) { const box = el('div','section-heading'); const copy = el('div'); copy.append(el('h2','',title)); if(sub) copy.append(el('p','',sub)); box.append(copy); if(action) box.append(action); return box; }
function empty(title, text, action) { const box = el('div','empty'); box.append(el('h2','',title),el('p','',text)); if(action) box.append(action); return box; }
function loading(text='Finding your next watch…') { return el('div','loading',text); }
function card(item, action, progress) {
  const b = button('', 'card', action || (() => openDetails(item)));
  const art = el('div','poster'); art.append(el('span','placeholder','▷'));
  if(item.poster) art.append(picture(item.poster,item.name));
  if(item.rating) art.append(el('span','score',`★ ${item.rating}`));
  art.append(el('span','card-reveal','Explore title  ↗'));
  if(progress) { const bar = el('div','progress-bar'); bar.style.width = `${Math.min(100, progress)}%`; art.append(bar); }
  b.append(art,el('h3','',item.name),el('p','',[item.year, item.type==='series'?'TV show':item.type==='anime'?'Anime':'Movie'].filter(Boolean).join(' · ')));
  return b;
}
function grid(items) { const box = el('div','grid'); items.forEach(i => box.append(card(i))); return box; }
async function toggleWatch(item, b) { try { state = await api.watchlist(item); b.textContent = isSaved(item) ? '✓ In watchlist' : '+ Watchlist'; toast(isSaved(item)?'Added to your watchlist':'Removed from watchlist'); } catch(e){toast(e.message);} }
function isSaved(item) { return state.watchlist.some(m => m.id===item.id && m.type===item.type); }
function hero(item) {
  const box = el('section','hero');
  if(item.background) box.append(picture(item.background));
  box.append(el('div','hero-shade'));
  const copy = el('div','hero-copy'); copy.append(el('div','eyebrow','THE SPOTLIGHT · MAKE A NIGHT OF IT'),el('h1','',item.name),el('div','meta-line',[item.year,item.rating ? `★ ${item.rating}` : '',...(item.genres||[]).slice(0,2)].filter(Boolean).join('   ·   ')),el('p','',plain(item.description)||'Discover your next favourite. Explore the story, choose a source, and settle in.'));
  const actions=el('div','hero-actions'); const watch=button(isSaved(item)?'✓ In watchlist':'+ Watchlist','secondary',()=>toggleWatch(item,watch));
  actions.append(button('▶  Explore title','primary',()=>openDetails(item)),watch);copy.append(actions);box.append(copy);return box;
}
async function navigate(next, search = '') {
  page=next;query=search;genre='';$('#search').value=search;
  document.querySelectorAll('[data-page]').forEach(b=>b.classList.toggle('active',b.dataset.page===page));
  $('#breadcrumb').textContent=labels[page]||'Addon catalog';
  await render();
}
async function render() {
  const token=++generation; const host=$('#content');host.replaceChildren(loading());
  try {
    state=await api.state(); if(token!==generation)return;
    if(page==='anime'){await renderAnimeLibrary(host,token);return;}
    if(page==='youtube'){await renderYouTube(host,token);return;}
    if(page==='downloads'){renderDownloads(host);return;}
    if(page==='addons'){renderAddons(host);return;}
    if(page==='local'){renderLocal(host);return;}
    if(page==='watchlist'){host.replaceChildren(heading('Your watchlist','A little something for later.'));const items=state.watchlist.filter(m=>m.name.toLowerCase().includes(query.toLowerCase()));host.append(items.length?grid(items):empty('Your next favourites live here','Save a title from its detail page to find it here.',button('Explore titles','primary',()=>navigate('home'))));return;}
    if(page==='history'){renderHistory(host);return;}
    if(page==='home' && !query){
      const [movies,shows]=await Promise.allSettled([api.catalog('movie','',0,''),api.catalog('series','',0,'')]); if(token!==generation)return;
      host.replaceChildren();
      const movieItems=movies.status==='fulfilled'?movies.value:[];
      if(movieItems.length){host.append(hero(movieItems[0]));}
      else host.append(empty('Your cinema, all in one place','Browse movies, discover anime, and play your own library. The movie catalog is temporarily unavailable.',button('Open local library','primary',()=>navigate('local'))));
      if(!state.addons.some(a=>(a.manifest.resources||[]).some(r=>(r.name||r)==='stream'))){const notice=el('div','notice');notice.append(el('span','','Ready to watch? Connect a streaming addon, open a video link, or bring your own files.'),button('Connect sources →','text-button',()=>navigate('addons')));host.append(notice);}
      if(state.history.length){host.append(heading('Pick up where you left off')); const row=el('div','grid');state.history.slice(0,6).forEach(r=>row.append(card(r.item,()=>resume(r),r.duration?r.time/r.duration*100:0)));host.append(row);}
      host.append(heading('Popular movies','Big stories. Small screen. Your choice.',button('View all →','text-button',()=>navigate('movie'))));
      host.append(movieItems.length?grid(movieItems.slice(0,12)):empty('Couldn’t load movies',movies.reason?.message||'Please try again.',button('Retry','secondary',render)));
      host.append(heading('Series worth staying in for','Find your next one-more-episode obsession.',button('View all →','text-button',()=>navigate('series'))));
      host.append(shows.status==='fulfilled'?grid(shows.value.slice(0,12)):empty('Couldn’t load TV shows',shows.reason.message));
      return;
    }
    if(page==='home' && query){
      const results=await Promise.allSettled([api.catalog('movie',query,0,''),api.catalog('series',query,0,''),api.anime(query,1)]);if(token!==generation)return;
      host.replaceChildren(heading(`Results for “${query}”`,'Search across movies, television, and anime.'));
      results.forEach((r,i)=>{host.append(heading(['Movies','TV shows','Anime'][i]));host.append(r.status==='fulfilled'&&r.value.length?grid(r.value.slice(0,18)):empty(r.status==='rejected'?'Service unavailable':'No matches',r.status==='rejected'?r.reason.message:'Try another title or spelling.'));});return;
    }
    const isAnime=page==='anime';let offset=0;
    const load=()=>isAnime?api.anime(query,offset/40+1):api.catalog(page,query,offset,genre);
    const items=await load();if(token!==generation)return;
    host.replaceChildren(heading(query?`Results for “${query}”`:labels[page],isAnime?'Discover animation from Japan. Powered by AniList.':'Find something worth your evening. Powered by Cinemeta.'));
    if(!isAnime){const chips=el('div','chips');['','Action','Comedy','Drama','Sci-Fi','Animation','Thriller'].forEach(g=>chips.append(button(g||'All titles',`chip ${genre===g?'selected':''}`,()=>{genre=g;render();})));host.append(chips);}
    if(!items.length){host.append(empty('No titles found','Try a different search or genre.'));return;}
    if(!query&&!genre)host.append(hero(items[0]));
    const list=grid(items);host.append(list);const seen=new Set(items.map(m=>m.id));
    const more=button('Load more','secondary load-more',async()=>{more.disabled=true;try{offset+=isAnime?40:100;const batch=await load();if(token!==generation)return;const fresh=batch.filter(m=>!seen.has(m.id));fresh.forEach(m=>{seen.add(m.id);list.append(card(m));});more.hidden=!fresh.length;}catch(e){offset-=isAnime?40:100;toast(e.message);}finally{more.disabled=false;}});host.append(more);
  }catch(e){if(token===generation)host.replaceChildren(empty('Couldn’t load this page',e.message,button('Try again','primary',render)));}
}
function renderHistory(host){host.replaceChildren(heading('Continue watching','Your place is saved on this computer.',button('Clear history','text-button',async()=>{state=await api['clear-history']();render();})));if(!state.history.length){host.append(empty('A fresh start','Start watching a video and it will appear here.'));return;}const list=el('div','grid');state.history.filter(r=>r.item.name.toLowerCase().includes(query.toLowerCase())).forEach(r=>list.append(card(r.item,()=>resume(r),r.duration?r.time/r.duration*100:0)));host.append(list);}
function renderLocal(host){host.replaceChildren(heading('Your local library','Your files, with room to breathe.',button('+ Add videos','primary',async()=>{state=await api['open-files']();render();})));const items=state.local.filter(f=>f.name.toLowerCase().includes(query.toLowerCase()));if(!items.length)host.append(empty('Bring your collection home','Add videos from your computer, including MKV, MP4, AVI and WebM.',button('Choose video files','primary',async()=>{state=await api['open-files']();render();})));
  items.forEach(f=>{const row=el('div','local-row');const copy=el('div','file-copy');copy.append(el('strong','',f.name),el('small','',f.path));row.append(el('span','file-icon','▷'),copy,button('▶ Play','primary',()=>startPlayer({id:f.id,type:'local',name:f.name}, {url:f.url}, f.id)),button('Remove','text-button',async()=>{state=await api['remove-local'](f.id);render();}));host.append(row);});}
function renderAddons(host){
  host.replaceChildren(heading('Make it your cinema','Connect sources once. Keep everything together.'));
  const panel=el('section','panel');panel.append(el('h3','','Add a Stremio-compatible addon'),el('p','','Paste its manifest URL to connect catalogs and direct streaming sources. Your configured URLs stay on this computer.'));
  const form=el('form','input-row');const input=el('input');input.type='text';input.placeholder='https://your-addon.example/manifest.json';input.setAttribute('aria-label','Addon manifest URL');input.required=true;const submit=el('button','primary','Connect addon');form.append(input,submit);form.addEventListener('submit',async e=>{e.preventDefault();submit.disabled=true;submit.textContent='Connecting…';try{state=await api.install(input.value);render();toast('Addon connected');}catch(err){toast(err.message);}finally{submit.disabled=false;submit.textContent='Connect addon';}});panel.append(form);host.append(panel);
  const connected=el('section','panel');connected.append(el('h3','','Connected services'));
  for(const [name,desc] of [['Cinemeta','Built in · Movie and TV discovery · No key required'],['AniList','Built in · Anime discovery · No key required']]){const row=el('div','addon');const info=el('div');info.append(el('strong','',name),el('p','',desc));row.append(info,el('span','eyebrow','READY'));connected.append(row);}
  state.addons.forEach(a=>{const row=el('div','addon');const info=el('div');info.append(el('strong','',a.manifest.name),el('p','',plain(a.manifest.description).slice(0,200)));row.append(info,button('Remove','text-button',async()=>{state=await api['remove-addon'](a.url);render();}));connected.append(row);
    for(const cat of a.manifest.catalogs||[]){if((cat.extra||[]).some(e=>e.isRequired))continue;connected.append(button(`Browse ${cat.name||cat.id} →`,'text-button',()=>addonCatalog(a,cat)));}});host.append(connected);
  const playbackPanel=el('section','panel');playbackPanel.append(el('h3','','Playback options'),el('p','','Play direct MP4, WebM, and HLS streams, or videos from your computer. Addons that return torrents, DRM-protected video, or streams requiring custom request headers need an external playback engine and are marked as unsupported in this version.'));
  playbackPanel.querySelector('p').textContent=state.nativeAvailable?'Native playback supports MKV, MP4, AVI, HEVC/AV1, multiple audio tracks, and embedded subtitles. Torrentio and Pipe provide free torrent sources; BitPlay streams the selected file from peers. Availability and buffering depend on seeders.':'Browser playback supports MP4, WebM and HLS. Install the native runtime for additional codecs and torrents.';
  playbackPanel.append(button('Open video or magnet link','secondary',()=>$('#url-dialog').showModal()),document.createTextNode(' '),button('Try a sample film','primary',()=>startPlayer({id:'sample-bbb',name:'Big Buck Bunny',type:'movie',year:'2008'},{url:'https://storage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4'},'sample-bbb')));
  if(state.nativeAvailable){playbackPanel.append(document.createTextNode(' '),button('Open .torrent file','secondary',openTorrentFile),document.createTextNode(' '),button('Clear torrent cache','text-button',async()=>{try{await api['native-purge']();toast('Torrent cache cleared.');}catch(e){toast(e.message);}}),el('p','subtle','Torrents use peer-to-peer connections and temporary disk space. Closing the player stops the torrent session. The cache can be cleared here. Use the playback panel for audio, subtitles, seeking, pause and fullscreen.'));}host.append(playbackPanel);
  host.append(el('p','subtle','Catalogs provide title information. Playback depends on your connected providers and the titles they make available.'));
}
async function addonCatalog(addon,cat){const token=++generation;const host=$('#content');host.replaceChildren(loading());try{const items=await api['addon-catalog'](addon.url,cat.type,cat.id);if(token!==generation)return;host.replaceChildren(heading(cat.name||cat.id,addon.manifest.name,button('Back to sources','secondary',()=>navigate('addons'))),items.length?grid(items):empty('Nothing here yet','This addon returned no titles.'));}catch(e){if(token===generation)host.replaceChildren(empty('Catalog unavailable',e.message,button('Back to sources','secondary',()=>navigate('addons'))));}}
let detailGeneration=0;
let animeAudio=localStorage.getItem('animeAudio')==='dub'?'dub':'sub';
function isAnime(item){return item.type==='anime'||item.animePlayback||(item.genres||[]).some(g=>/^anime$/i.test(g));}
function playable(s){return (!!s.url&&/^https?:\/\//i.test(s.url)&&(!s.behaviorHints?.proxyHeaders||state.nativeAvailable))||(/^[a-f\d]{40}$/i.test(s.infoHash||'')&&state.nativeAvailable);}

async function openDetails(item){
  streamGeneration++;
  if(item.animeMode)animeAudio=item.animeMode;
  const token=++detailGeneration;currentItem=item;$('#detail-content').replaceChildren(loading('Loading title details…'));if(!$('#details').open)$('#details').showModal();
  try{const meta=await api.meta(item);if(token!==detailGeneration)return;meta.animePlayback=item.animePlayback;currentItem=meta;drawDetails(meta);}catch(e){if(token!==detailGeneration)return;drawDetails(item);toast(e.message);}
}
function drawDetails(item){
  const host=$('#detail-content');host.replaceChildren();host.scrollTop=0;const art=el('div','detail-art');if(item.background||item.poster)art.append(picture(item.background||item.poster));const body=el('div','detail-body');body.append(el('div','eyebrow',item.type==='anime'?'ANIME SPOTLIGHT':item.type==='series'?'THE NEXT EPISODE AWAITS':'MOVIE NIGHT'),el('h1','',item.name),el('div','meta-line',[item.year,item.rating?`★ ${item.rating}`:'',item.runtime,...(item.genres||[]).slice(0,3)].filter(Boolean).join(' · ')),el('p','description',plain(item.description)||'No description is available for this title.'));
  const actions=el('div','detail-actions');const watch=button(isSaved(item)?'✓ In watchlist':'+ Watchlist','secondary',()=>toggleWatch(item,watch));actions.append(watch);body.append(actions);host.append(art,body);
  if(isAnime(item)){const choice=el('select');choice.setAttribute('aria-label','Anime audio');for(const [value,label] of [['sub','Sub · Japanese audio + English subtitles'],['dub','Dub · English audio']]){const option=el('option','',label);option.value=value;choice.append(option);}choice.value=animeAudio;choice.onchange=()=>{animeAudio=choice.value;item.animeMode=animeAudio;localStorage.setItem('animeAudio',animeAudio);streamGeneration++;$('#sources')?.replaceChildren();};actions.append(choice);body.append(el('p','subtle','Sub/Dub prefers matching sources and audio tracks. Availability depends on the release; you can change tracks in the player.'));}
  const sources=el('div');sources.id='sources';
  if(item.type==='youtube'){
    actions.prepend(button('▶ Play','primary',()=>startPlayer(item,{url:'https://www.youtube.com/watch?v='+item.id},item.id)));
  }else if(item.type==='anime'){
    body.append(el('p','subtle','Find the matching movie or TV listing to choose episodes and streaming sources. Anime and TV catalogs can use different season numbering.'));
    actions.prepend(button('Find playback listing','primary',async()=>{sources.replaceChildren(loading('Finding matching listings…'));const token=detailGeneration;try{const type=item.format==='MOVIE'?'movie':'series';const matches=await api.catalog(type,item.name,0,'');if(token!==detailGeneration)return;sources.replaceChildren(heading('Choose the matching title','Check the name and year before selecting episodes.'));sources.append(matches.length?grid(matches.slice(0,8).map(m=>({...m,animePlayback:true}))):empty('No matching listing','Try the original title in Explore search.',button(`Search ${item.originalName||item.name}`,'primary',()=>{$('#details').close();navigate('home',item.originalName||item.name);})));}catch(e){if(token===detailGeneration)sources.replaceChildren(empty('Search unavailable',e.message));}}));
  }else if((item.videos||[]).length){
    const episodes=episodeList(item,v=>findStreams(item,v.id,v,false),v=>findStreams(item,v.id,v));body.append(episodes);
    const first=item.videos.find(v=>v.id&&(v.season??1)>0);if(first)actions.prepend(button('▶ Play','primary',()=>findStreams(item,first.id,first)));
  }else if(item.type==='series'){body.append(el('p','subtle','No episode list is available from this catalog.'));}
  else actions.prepend(button('▶ Play','primary',()=>findStreams(item,item.id)),button('Choose source','secondary',()=>findStreams(item,item.id,undefined,false)));
  const saved=state.history.find(r=>r.item.id===item.id&&r.item.type===item.type);if(saved)actions.prepend(button('▶ Resume','primary',()=>playSaved(saved)));
  body.append(sources);
  const related=el('section','related-section');related.append(heading('You may like','More to explore'));if(item.type!=='youtube'){body.append(related);loadRelated(item,related);}
}
function episodeList(item,onSelect,onPlay){
 const box=el('section','episode-section'),videos=(item.videos||[]).filter(v=>v.id),bar=el('div','episode-bar'),select=el('select');select.setAttribute('aria-label','Season');
 const seasons=[...new Set(videos.map(v=>v.season??1))].sort((a,b)=>a-b);for(const season of seasons){const o=el('option','',season===0?'Specials':'Season '+season);o.value=season;select.append(o);}if(seasons.includes(1))select.value=1;
 const count=el('span','subtle'),list=el('div','episodes');bar.append(el('h3','','Episodes'),count,select);if(onPlay){bar.append(button('↓ Download season','secondary',()=>downloadEpisodes(item,videos.filter(v=>(v.season??1)===Number(select.value)))),button('↓ Download all episodes','primary',()=>downloadEpisodes(item,videos)));}box.append(bar,list);
 const fill=()=>{const entries=videos.filter(v=>(v.season??1)===Number(select.value)).sort((a,b)=>(a.episode||0)-(b.episode||0));count.textContent=entries.length+' episodes';list.replaceChildren();for(const v of entries){const row=el('div','episode');row.tabIndex=0;row.setAttribute('role','button');const selectEpisode=()=>{list.querySelectorAll('.episode').forEach(e=>e.classList.remove('selected'));row.classList.add('selected');onSelect(v);};row.onclick=selectEpisode;row.onkeydown=e=>{if(e.target===row&&['Enter',' '].includes(e.key)){e.preventDefault();selectEpisode();}};const art=el('div','episode-art');if(v.thumbnail||item.background||item.poster)art.append(picture(v.thumbnail||item.background||item.poster));else art.append(el('span','','▶'));const copy=el('div','episode-copy');copy.append(el('strong','',v.title||v.name||'Episode '+v.episode),el('small','subtle',['S'+(v.season??1)+' · E'+(v.episode??''),v.runtime||'',v.released?String(v.released).slice(0,10):''].filter(Boolean).join(' · ')),el('p','',plain(v.overview||v.description)||'Select this episode to see playback options.'));row.append(el('span','episode-number',String(v.episode??'')),art,copy,el('span','episode-arrow','›'));if(onPlay){const play=button('▶ Play','secondary',e=>{e.stopPropagation();onPlay(v);});play.setAttribute('aria-label','Play episode '+v.episode);row.append(play,button('↓ Download','secondary',e=>{e.stopPropagation();findStreams(item,v.id,v,false);}));}list.append(row);}};
 select.onchange=fill;fill();return box;
}
async function loadRelated(item,host){try{const type=item.type==='movie'?'movie':'series';const items=item.type==='anime'?await api.anime('',1):await api.catalog(type,'',0,item.genres?.[0]||'');if(!host.isConnected)return;const related=items.filter(m=>m.id!==item.id).slice(0,8);if(related.length)host.append(grid(related));else host.append(el('p','subtle','No recommendations available for this title.'));}catch{if(host.isConnected)host.append(el('p','subtle','Recommendations are temporarily unavailable.'));}}

let streamGeneration=0;
async function findStreams(item,id,episode,autoplay=true){
  const host=$('#sources');if(!host)return;const token=++streamGeneration;const detailToken=detailGeneration;host.replaceChildren(loading('Checking connected sources…'));
  try{const result=await api.streams(item.type,id,isAnime(item)?animeAudio:undefined,item.animeProvider);if(token!==streamGeneration||detailToken!==detailGeneration)return;host.replaceChildren(heading(episode?`Episode ${episode.episode??''} · Available sources`:'Available sources'));
    if(!result.streams.length){host.append(empty(result.providers?'No streams returned':'Connect a playback source',result.providers?'Your providers do not have a stream for this title, or are temporarily unavailable.':'Add a Stremio-compatible streaming addon in Addons & sources to watch this title.',button('Manage sources','primary',()=>{$('#details').close();navigate('addons');})));}
    const list=el('div','source-list');result.streams.forEach(s=>{const torrent=/^[a-f\d]{40}$/i.test(s.infoHash||'');const supported=(!!s.url&&/^https?:\/\//i.test(s.url)&&(!s.behaviorHints?.proxyHeaders||state.nativeAvailable))||(torrent&&state.nativeAvailable);const external=!!s.externalUrl&&/^https?:\/\//i.test(s.externalUrl);const b=button('','source',()=>external&&!supported?api.external(s.externalUrl).catch(e=>toast(e.message)):startPlayer(item,s,id,episode));const copy=el('div');copy.append(el('strong','',s.name||s.provider),el('span','',s.title||s.description||s.provider));b.append(copy,el('em','',supported?(torrent?'Stream torrent →':'Play →'):external?'Open website ↗':s.infoHash?'Needs torrent engine':'Unsupported stream'));b.disabled=!supported&&!external;const row=el('div','download-source-row');row.append(b);const download=button('↓ Download','secondary',()=>downloadMovie(item,s,id,episode));download.disabled=!downloadable(s);download.title=download.disabled?'This source cannot be saved as a video file':'Save this source for offline playback';row.downloadStream=s;row.downloadButton=download;row.append(download);list.append(row);});host.append(list);refreshDownloadBadges();if(!autoplay)host.scrollIntoView({behavior:'smooth',block:'start'});result.errors.forEach(e=>host.append(el('p','subtle error',e)));if(autoplay){const first=result.streams.find(playable);if(first)startRecommended(item,result.streams.filter(playable),id,episode);}
  }catch(e){if(token===streamGeneration&&detailToken===detailGeneration)host.replaceChildren(empty('Couldn’t fetch sources',e.message,button('Try again','secondary',()=>findStreams(item,id,episode))));}
}
async function resume(record){await openDetails(record.item);return;}
async function playSaved(record){
  if(record.item.type==='youtube'){startPlayer(record.item,{url:'https://www.youtube.com/watch?v='+record.item.id},record.id);return;}
  if(currentItem?.id===record.item.id)record={...record,item:{...record.item,...currentItem}};
  if(record.torrentStream){startPlayer(record.item,record.torrentStream,record.id,record.episode);return;}
  if(record.item.type==='local'){const local=state.local.find(f=>f.id===record.item.id);if(!local){toast('This file has been removed. Add it again from Local library.');return;}startPlayer(record.item,{url:local.url},record.id,record.episode);return;}
  if(record.directUrl){startPlayer(record.item,{url:record.directUrl},record.id,record.episode);return;}
  await openDetails(record.item);await findStreams(currentItem,record.id,record.episode);
}
let sourceRun=null;
function startRecommended(item,streams,id,episode){sourceRun={item,streams,id,episode,index:-1,started:Date.now(),lastProgress:Date.now(),lastTime:0};tryNextSource();}
async function tryNextSource(){
 const run=sourceRun;if(!run)return;clearTimeout(run.timer);run.index++;nativeGeneration++;clearInterval(nativePoll);
 await api['native-stop']();if(sourceRun!==run)return;
 if(run.index>=run.streams.length){sourceRun=null;$('#player-dialog').classList.remove('video-ready');$('#player-status').textContent='All available sources failed or stalled. Choose another source or try again later.';$('#native-body')?.replaceChildren(empty('No working source found','All recommended sources were tried.'));return;}
 run.started=run.lastProgress=Date.now();run.lastTime=0;run.waitingForFile=false;
 toast('Trying source '+(run.index+1)+' of '+run.streams.length);
 startPlayer(run.item,run.streams[run.index],run.id,run.episode,true);
 run.timer=setTimeout(()=>{if(sourceRun===run&&!run.waitingForFile)tryNextSource();},45000);
}
function startPlayer(item,stream,id,episode,automatic=false){
  prepareNextEpisode(item,id);
  if(!automatic&&sourceRun){clearTimeout(sourceRun.timer);sourceRun=null;}

  stream={...stream,audioMode:isAnime(item)?animeAudio:undefined};
  if(state.nativeAvailable){const run=sourceRun,attempt=run?.index;startNative(item,stream,id,episode).catch(e=>{if(run&&(sourceRun!==run||run.index!==attempt))return;if(sourceRun){tryNextSource();return;}if(nativeMode){$('#player-dialog').classList.remove('video-ready');$('#player-status').textContent=e.message;$('#native-body')?.replaceChildren(empty('Couldn’t start this stream',e.message));}});return;}
  if(!/^(https?:|mediahaha:)/i.test(stream.url||'')){toast('This source does not contain a playable video URL.');return;}
  if(playback)saveProgress();if(hls){hls.destroy();hls=null;}const video=$('#video');video.pause();video.removeAttribute('src');video.load();video.querySelectorAll('track').forEach(t=>t.remove());if(subtitleUrl){URL.revokeObjectURL(subtitleUrl);subtitleUrl=null;}
  playback={key:`${item.type}:${id}`,item:{...item,videos:undefined},id,episode,time:0,duration:0,directUrl:(item.type==='direct'||item.id==='sample-bbb')?stream.url:undefined};
  const previous=state.history.find(r=>r.key===playback.key);const resumeAt=previous&&previous.time<previous.duration-10?previous.time:0;
  $('#player-title').textContent=`${item.name}${episode?` · S${episode.season??1} E${episode.episode??''}`:''}`;$('#player-status').textContent=resumeAt?`Resuming at ${Math.floor(resumeAt/60)}:${String(Math.floor(resumeAt%60)).padStart(2,'0')}`:'Loading video…';
  if(!$('#player-dialog').open)$('#player-dialog').showModal();
  const videos=(item.videos||[]).filter(v=>v.id&&(v.season??1)>0).sort((a,b)=>(a.season??1)-(b.season??1)||(a.episode??0)-(b.episode??0));const index=videos.findIndex(v=>v.id===id);const next=index>=0?videos[index+1]:null;$('#next-episode').hidden=!next;$('#next-episode').onclick=()=>{stopPlayer();findStreams(item,next.id,next);};
  video.onloadedmetadata=()=>{if(resumeAt&&Number.isFinite(video.duration))video.currentTime=Math.min(resumeAt,video.duration-1);};
  video.oncanplay=()=>{video.play().catch(()=>$('#player-status').textContent='Press play to begin.');};
  if(/\.m3u8(?:\?|$)/i.test(stream.url)&&window.Hls?.isSupported()){
    hls=new Hls();hls.loadSource(stream.url);hls.attachMedia(video);hls.on(Hls.Events.ERROR,(_event,data)=>{if(data.fatal)$('#player-status').textContent='This HLS stream could not load. Try another source; the provider may block embedded playback.';});
  }else video.src=stream.url;
}
function saveProgress(){const video=$('#video');if(!playback||!Number.isFinite(video.currentTime)||video.currentTime<1)return;const record={...playback,time:video.currentTime,duration:Number.isFinite(video.duration)?video.duration:0,updatedAt:Date.now()};state.history=[record,...state.history.filter(r=>r.key!==record.key)].slice(0,150);api.progress(record).catch(e=>toast(e.message));}
function stopPlayer(){cancelNextEpisode();closePlaybackOptions(false);if(sourceRun){clearTimeout(sourceRun.timer);sourceRun=null;}if(nativeMode){nativeMode=false;clearNativeLayout();nativeGeneration++;clearInterval(nativePoll);api['native-stop']().catch(e=>toast(e.message));$('#native-body')?.remove();$('#video').hidden=false;}saveProgress();$('#video').pause();if(hls){hls.destroy();hls=null;}$('#video').removeAttribute('src');$('#video').load();playback=null;$('#player-dialog').close();if(page==='history'||page==='home')render();}
$('#video').addEventListener('timeupdate',()=>{if(sourceRun&&!nativeMode){const run=sourceRun;clearTimeout(run.timer);run.timer=setTimeout(()=>{if(sourceRun===run&&!$('#video').paused&&!$('#video').ended)tryNextSource();},30000);}if(Date.now()-saveTime>5000){saveTime=Date.now();saveProgress();}});
$('#video').addEventListener('pause',saveProgress);
$('#video').addEventListener('ended',()=>{saveProgress();$('#player-status').textContent='Finished watching.';showNextEpisode();});
$('#video').addEventListener('playing',()=>$('#player-status').textContent='Playing · Progress is saved automatically');
$('#video').addEventListener('error',()=>{if(sourceRun&&!nativeMode){tryNextSource();return;}if(playback)$('#player-status').textContent='Unable to play this source. It may be expired, blocked, or use an unsupported codec. Try another source or MP4/WebM.';});
$('#close-player').addEventListener('click',stopPlayer);$('#player-dialog').addEventListener('cancel',e=>{e.preventDefault();if(nativeMode&&$('#player-dialog').classList.contains('native-fullscreen'))toggleNativeFullscreen();else stopPlayer();});
window.playerEvents.onAction(action=>{if(action==='ended'){showNextEpisode();return;}if(action==='fullscreen-enter'||action==='fullscreen-leave'){if(nativeMode){$('#player-dialog').classList.toggle('native-fullscreen',action==='fullscreen-enter');revealControls();}return;}if(['episodes','tracks','source','next'].includes(action)){openPlaybackOptions(action);return;}if(action==='controls'){revealControls();return;}if(action==='escape'){if($('#next-up').open){dismissNextEpisode();return;}if($('#playback-options').open){closePlaybackOptions();return;}if($('#url-dialog').open){$('#url-dialog').close();return;}if(nativeMode&&$('#player-dialog').classList.contains('native-fullscreen'))toggleNativeFullscreen();else if($('#player-dialog').open)stopPlayer();else if($('#details').open)$('#details').close();}else if(action==='close'&&nativeMode){stopPlayer();$('#details').close();}else if(action==='fullscreen'&&nativeMode)toggleNativeFullscreen();});
$('#player-dialog').addEventListener('mousemove',revealControls);
$('#close-details').addEventListener('click',()=>$('#details').close());$('#details').addEventListener('close',()=>{detailGeneration++;streamGeneration++;});
$('#add-subtitle').addEventListener('click',async()=>{try{const text=await api.subtitle();if(!text)return;if(subtitleUrl)URL.revokeObjectURL(subtitleUrl);$('#video').querySelectorAll('track').forEach(t=>t.remove());subtitleUrl=URL.createObjectURL(new Blob([text],{type:'text/vtt'}));const track=el('track');track.kind='subtitles';track.label='Loaded subtitles';track.srclang='en';track.src=subtitleUrl;track.default=true;$('#video').append(track);track.addEventListener('load',()=>track.track.mode='showing');toast('Subtitles loaded');}catch(e){toast(e.message);}});
$('#navigation').addEventListener('click',e=>{const b=e.target.closest('[data-page]');if(b)navigate(b.dataset.page);});
$('.brand').addEventListener('click',e=>{e.preventDefault();});
$('#search-form').addEventListener('submit',e=>{e.preventDefault();navigate(['movie','series','anime','youtube','watchlist','history','local'].includes(page)?page:'home',$('#search').value.trim());});
$('#open-link').addEventListener('click',()=>$('#url-dialog').showModal());$('#cancel-url').addEventListener('click',()=>$('#url-dialog').close());
$('#url-form').addEventListener('submit',e=>{e.preventDefault();const url=$('#video-url').value.trim();const torrent=url.startsWith('magnet:?');if(!/^https?:\/\//i.test(url)&&!torrent){toast('Use an HTTP(S) video URL or a magnet link.');return;}$('#url-dialog').close();let name;try{name=torrent?(new URL(url).searchParams.get('dn')||'Torrent video'):decodeURIComponent(new URL(url).pathname.split('/').pop())||'Online video';}catch{name='Online video';}startPlayer({id:url,type:torrent?'torrent':'direct',name}, {url},url);});
async function openTorrentFile(){try{const file=await api['torrent-open']();if(file)startPlayer({id:'torrent-file:'+file.name,type:'torrent',name:file.name},file,'torrent-file:'+file.name);}catch(e){toast(e.message);}}
let activeVideo=null;
async function startNative(item,stream,id,episode){
  activeVideo={item,stream,id,episode};
  clearNativeLayout();$('#player-dialog').classList.add('native-active');nativeMode=true;const token=++nativeGeneration;clearInterval(nativePoll);$('#video').pause();$('#video').hidden=true;$('#native-body')?.remove();
  const panel=el('div','native-panel');panel.id='native-body';if(safeImage(item.background||item.poster))panel.style.backgroundImage='linear-gradient(#0008,#000d),url('+JSON.stringify(safeImage(item.background||item.poster))+')';$('#video').before(panel);
  $('#player-title').textContent=item.name+(episode?` · S${episode.season??1} E${episode.episode??''}`:'');$('#player-status').textContent='Preparing playback…';
  panel.append(loading('Getting your video ready…'),el('p','subtle','Preparing playback. Your video will start as soon as it is ready.'));
  if(!$('#player-dialog').open)$('#player-dialog').showModal();
  const videos=(item.videos||[]).filter(v=>v.id).sort((a,b)=>(a.season??1)-(b.season??1)||(a.episode??0)-(b.episode??0));const index=videos.findIndex(v=>v.id===id);const next=index>=0?videos[index+1]:null;$('#next-episode').hidden=!next;$('#next-episode').onclick=()=>{stopPlayer();findStreams(item,next.id,next);};
  let torrent;
  if(stream.infoHash||stream.torrentData||stream.url?.startsWith('magnet:')){
    panel.replaceChildren(loading('Connecting to peers and loading the file list…'),el('p','subtle','This can take a little while. If there are no active seeders, close this player and try another source.'));
    const prepared=await api['torrent-prepare'](stream);if(token!==nativeGeneration)return;
    let selected=prepared.selected;
    if(selected==null){
      if(sourceRun){sourceRun.waitingForFile=true;clearTimeout(sourceRun.timer);}panel.replaceChildren(heading('Choose the file to watch','Check the season and episode number for torrent packs.'));
      if(!prepared.files.length)throw new Error('This torrent contains no supported video files.');
      selected=await new Promise(resolve=>prepared.files.forEach(f=>{const b=button(`${f.name} · ${(f.size/1024/1024).toFixed(0)} MB`,'source',()=>resolve(f.index));panel.append(b);}));
      if(token!==nativeGeneration)return;
    }
    if(sourceRun){sourceRun.waitingForFile=false;sourceRun.lastProgress=Date.now();}torrent={sessionId:prepared.sessionId,index:selected};
  }else await api['native-stop']();
  if(token!==nativeGeneration)return;
  await api['native-play']({item,stream,id,episode,torrent});if(token!==nativeGeneration)return;
  const surface=el('div','native-surface');surface.id='native-surface';surface.setAttribute('aria-label','Video');panel.replaceChildren(surface);$('#player-dialog').classList.add('video-ready');
  const controls=el('div','native-controls');const pause=button('Pause / resume','secondary',()=>api['native-command']('pause').catch(e=>toast(e.message)));const audio=el('select');audio.setAttribute('aria-label','Audio track');const subs=el('select');subs.setAttribute('aria-label','Subtitle track');const fullscreen=button('Fullscreen','secondary',()=>toggleNativeFullscreen().catch(e=>toast(e.message)));fullscreen.id='native-fullscreen';const mute=button('Mute / unmute','secondary',()=>api['native-command']('mute').catch(e=>toast(e.message)));controls.append(pause,mute,audio,subs,fullscreen,button('Choose source','secondary',stopPlayer));
  const seek=el('input');seek.type='range';seek.min=0;seek.max=100;seek.step=1;seek.setAttribute('aria-label','Playback position');const time=el('p','subtle');
  audio.onchange=()=>api['native-command']('aid',Number(audio.value)).catch(e=>toast(e.message));subs.onchange=()=>api['native-command']('sid',subs.value==='no'?'no':Number(subs.value)).catch(e=>toast(e.message));
  let dragging=false;seek.onpointerdown=()=>dragging=true;seek.onchange=()=>{dragging=false;api['native-command']('seek',Number(seek.value)).catch(e=>toast(e.message));};
  let trackSignature='';const format=s=>`${Math.floor(s/60)}:${String(Math.floor(s%60)).padStart(2,'0')}`;
  const refresh=async()=>{try{const status=await api['native-status']();if(token!==nativeGeneration)return;
    if(sourceRun){const run=sourceRun;clearTimeout(run.timer);const now=Date.now();if(status.paused||dragging||Math.abs((status.time||0)-run.lastTime)>.2){run.lastProgress=now;run.lastTime=status.time||0;}const ended=status.duration>0&&status.time>=status.duration-2;if(!ended&&(status.error||(!status.active)||now-run.lastProgress>30000)){tryNextSource();return;}}
    $('#player-status').textContent=status.error||status.audioNotice||(status.buffering?'Buffering from source…':status.phase)||'Opening player…';seek.max=status.duration||100;if(!dragging)seek.value=status.time||0;time.textContent=`${format(status.time||0)} / ${format(status.duration||0)}${status.torrent?` · ${status.torrent.peers||0} peers · ${((status.torrent.downloaded||0)/1048576).toFixed(1)} MB buffered`:''}`;
    const signature=JSON.stringify(status.tracks||[]);if(signature!==trackSignature){trackSignature=signature;audio.replaceChildren();subs.replaceChildren();const off=el('option','','Subtitles off');off.value='no';subs.append(off);for(const t of status.tracks||[]){if(!['audio','sub'].includes(t.type))continue;const o=el('option','',`${t.type==='audio'?'Audio':'Subtitles'} ${t.id} · ${t.lang||'unknown'}${t.title?' · '+t.title:''}`);o.value=t.id;o.selected=!!t.selected;(t.type==='audio'?audio:subs).append(o);}audio.hidden=!audio.options.length;subs.hidden=subs.options.length<2;}
    if(!status.active){clearInterval(nativePoll);state=await api.state();}
  }catch(e){$('#player-status').textContent=e.message;}};
  syncNativeSurface(true);await refresh();nativePoll=setInterval(refresh,1000);
}
$('#add-subtitle').addEventListener('click',async e=>{if(nativeMode){e.stopImmediatePropagation();try{await api['native-subtitle']();}catch(err){toast(err.message);}}},true);
for(const id of ['details','player-dialog']){const dialog=$('#'+id);let beganOutside=false;const outside=e=>{const r=dialog.getBoundingClientRect();return e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom;};dialog.addEventListener('pointerdown',e=>{beganOutside=e.target===dialog&&outside(e);});dialog.addEventListener('click',e=>{if(beganOutside&&e.target===dialog&&outside(e)){if(id==='player-dialog')stopPlayer();$('#details').close();}beganOutside=false;});}
let optionsResume=false;
async function openPlaybackOptions(kind){
 if(!nativeMode||!activeVideo)return;const d=$('#playback-options');if(!d.open){const status=await api['native-status']();optionsResume=!status.paused;if(optionsResume)await api['native-command']('pause');d.showModal();}const host=$('#playback-options-body');host.replaceChildren();
 if(kind==='source'){host.append(heading('Playback source',activeVideo.stream.name||activeVideo.stream.provider||'Current source'),button('Choose another source','primary',()=>{closePlaybackOptions(false);stopPlayer();}));return;}
 if(kind==='episodes'||kind==='next'){const item=activeVideo.item;if(!(item.videos||[]).length){host.append(empty('No episodes','This title has no episode list.'));return;}host.append(heading('Episodes',item.name),episodeList(item,v=>{host.querySelector('.episode-play')?.remove();const action=button('▶ Play '+(v.title||'episode '+v.episode),'primary episode-play',()=>{closePlaybackOptions(false);stopPlayer();findStreams(item,v.id,v);});host.append(action);}));return;}
 host.append(heading('Sound & subtitles','Make yourself comfortable.'));const status=await api['native-status']();
 const sound=el('section','sound-panel');const volume=el('input');volume.type='range';volume.min=0;volume.max=300;volume.step=5;volume.value=status.volume??100;volume.setAttribute('aria-label','Volume and sound boost');const readout=el('output','volume-readout',volume.value+'%');const soundHead=el('div','sound-heading');soundHead.append(el('strong','','Volume & sound boost'),readout);sound.append(soundHead,volume,el('p','subtle','100% is original volume. Boost quiet dialogue up to 300%; reduce it if the sound distorts.'));const presets=el('div','sound-presets');const setVolume=async value=>{try{await api['native-command']('volume',value);volume.value=value;readout.textContent=value+'%';}catch(e){toast(e.message);}};volume.oninput=()=>setVolume(Number(volume.value));for(const value of [50,100,150,200,250,300])presets.append(button(value===100?'Original · 100%':value+'%','secondary',()=>setVolume(value)));sound.append(presets);host.append(sound);
 for(const [type,key,label] of [['audio','aid','Audio track'],['sub','sid','Subtitle track']]){const select=el('select');select.setAttribute('aria-label',label);if(type==='sub'){const off=el('option','','Subtitles off');off.value='no';select.append(off);}for(const t of status.tracks||[]){if(t.type!==type)continue;const o=el('option','',t.title||t.lang||label+' '+t.id);o.value=t.id;o.selected=!!t.selected;select.append(o);}select.onchange=()=>api['native-command'](key,select.value==='no'?'no':Number(select.value));host.append(el('label','',label),select);}host.append(button('Load subtitles','secondary',()=>api['native-subtitle']()));
}
function closePlaybackOptions(resume=true){const d=$('#playback-options');if(!d?.open)return;d.close();if(resume&&optionsResume&&nativeMode)api['native-command']('pause').catch(()=>{});optionsResume=false;}
$('#close-playback-options').onclick=()=>closePlaybackOptions();$('#playback-options').addEventListener('cancel',e=>{e.preventDefault();closePlaybackOptions();});
window.addEventListener('beforeunload',saveProgress);
navigate('home');

