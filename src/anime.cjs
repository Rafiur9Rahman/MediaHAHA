const core=require('./core.cjs');
const CATALOG='https://animestream-addon.keypop3750.workers.dev/manifest.json';
const providers=require('./providers.json');
const choices=providers.map(p=>({id:p.manifest.id,name:p.manifest.name,url:p.url}));
function provider(id){const p=choices.find(p=>p.id===id)||(!id?choices[0]:null);if(!p)throw new Error('Unknown anime source.');return p;}
function matchesAudio(s,mode){
 const text=[s.name,s.title,s.description,s.behaviorHints?.filename].join(' ');
 if(/\braws?\b/i.test(text)&&!/dual|multi.audio|Erai.Raws|SubsPlease|\bsub/i.test(text))return false;
 const dual=/dual[ ._-]*audio|multi[ ._-]*audio/i.test(text);
 const dub=/\bdub(?:bed)?\b|english[ ._-]*audio/i.test(text);
 const japanese=/japanese|\bJPN\b|🇯🇵/i.test(text);
 const sub=/\bsub(?:bed|s)?\b|SubsPlease|Erai.Raws/i.test(text);
 return mode==='dub'?(dual||dub):(dual||japanese||(sub&&!dub));
}
async function streams(type,id,source,mode){const p=provider(source);id=id.replace(/^(kitsu:\d+):1:(\d+)$/,'$1:$2');const d=await core.json(core.resourceUrl(p.url,'stream',type,id));return {streams:core.rankAudio((d.streams||[]).filter(s=>matchesAudio(s,mode)).map(s=>({...s,provider:p.name})),mode),errors:[],providers:1};}
function clean(m,source,mode){const id=m.kitsu_id?'kitsu:'+m.kitsu_id:m.id;return {...core.cleanMeta({...m,id,type:m.type==='movie'?'movie':'series'},CATALOG),animePlayback:true,animeProvider:provider(source).id,animeMode:mode};}
async function meta(item){const d=await core.json(core.resourceUrl(CATALOG,'meta',item.id.startsWith('kitsu:')?'anime':item.type,item.id));if(!d.meta)throw Error('No anime episodes were returned.');return {...core.cleanMeta(d.meta,CATALOG),animePlayback:true,animeProvider:item.animeProvider,animeMode:item.animeMode};}
async function browse(source,search,mode='sub',skip=0){
 provider(source);if(!['sub','dub'].includes(mode))throw Error('Choose Sub or Dub.');
 const d=await core.json(core.resourceUrl(CATALOG,'catalog',search?'series':'anime',search?'anime-series-search':'anime-top-rated',{search,skip}));
 let items=(d.metas||[]).filter(m=>!(m.genres||[]).some(g=>/^(hentai|erotica)$/i.test(g))).map(m=>clean(m,source,mode));
 // A search is scoped to the chosen source and audio lane, using its first regular episode.
 {const checked=await Promise.all(items.slice(0,8).map(async item=>{try{const m=await meta(item);const first=(m.videos||[]).find(v=>(v.season??1)>0);const result=await streams(m.type,first?.id||m.id,source,mode);return result.streams.length?{...item,availability:'First episode has '+mode+' releases'}:null;}catch(e){return {error:e.message};}}));const errors=checked.filter(x=>x?.error);if(errors.length===checked.length&&checked.length)throw Error(errors[0].error);items=checked.filter(x=>x&&!x.error);}
 return items;
}
module.exports={choices,streams,meta,browse,matchesAudio};
