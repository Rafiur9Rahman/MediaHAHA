const fs=require('node:fs');
async function run(){
 const names=process.argv.slice(2);
 await Promise.all(names.map(async name=>{try{
  const url=name.startsWith('http')?name:'https://stremio-addons.net/addons/'+name;
  const response=await fetch(url,{signal:AbortSignal.timeout(25000)});const text=await response.text();
  const file='artifacts/probe-'+new URL(url).hostname+'-'+new URL(url).pathname.replace(/[^a-z0-9]/gi,'_')+'.txt';fs.writeFileSync(file,text);
  let content;try{content=JSON.parse(text);if(content.streams)content={count:content.streams.length,streams:content.streams.slice(0,8).map(s=>({name:s.name,description:s.description||s.title,host:s.url?new URL(s.url).hostname:undefined,headers:s.behaviorHints?.proxyHeaders,external:!!s.externalUrl}))};}catch{}
  console.log(JSON.stringify({url,status:response.status,file,content,links:[...new Set(text.match(/https?:[^\s<>"\\]+(?:manifest\.json|configure)/g))].slice(0,20)}));
 }catch(e){console.log(name,e.message)}}));
}run();
