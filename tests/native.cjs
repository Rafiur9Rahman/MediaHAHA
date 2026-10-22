const {NativePlayback,selectFile,magnetFor}=require('../src/native.cjs');const assert=require('node:assert/strict');const fs=require('node:fs');const path=require('node:path');
const wait=ms=>new Promise(r=>setTimeout(r,ms));
process.env.MEDIAHAHA_TEST_MUTE='1';
(async()=>{
 const saved=[];const player=new NativePlayback(path.resolve('runtime'),path.resolve('artifacts/native-profile'),r=>saved.push(r));
 try{
  assert.equal(selectFile([{index:0,name:'S01E01.mkv'},{index:1,name:'S01E02.mkv'}],{fileIdx:1}).index,1);
  assert.equal(selectFile([{index:0,name:'S01E01.mkv'},{index:1,name:'S01E02.mkv'}],{}),null);
  assert.throws(()=>magnetFor({infoHash:'bad'}));
  await player.play(path.resolve('artifacts/flower.mp4'),{key:'test',item:{name:'MediaHAHA native test'}});
  for(let i=0;i<100&&player.status.time<1.5;i++)await wait(100);
  assert.ok(player.status.time>=1.5,JSON.stringify(player.status));
  assert.ok(player.status.tracks.some(t=>t.type==='video'));await player.stop();assert.ok(saved.length);console.log('PASS: native MP4 playback and watch progress');
  if(process.argv.includes('--mkv')){
   const name=fs.readdirSync('artifacts').find(n=>n.startsWith('probe-hdhub.')&&n.endsWith('_stream_movie_tt0111161_json.txt'));
   const s=JSON.parse(fs.readFileSync(path.join('artifacts',name))).streams.find(s=>s.url&&s.description?.includes('[FSL]'));
   await player.play(s.url,{key:'mkv',item:{name:'MKV playback test'}},s);
   for(let i=0;i<100&&player.status.time<2;i++)await wait(200);
   assert.ok(player.status.time>=2,JSON.stringify(player.status));
   const audio=await player.command(['get_property','audio-codec-name']);assert.ok(audio);
   console.log('PASS: MKV picture + audio',JSON.stringify({time:player.status.time,audio,tracks:player.status.tracks.map(t=>({type:t.type,codec:t.codec,language:t.lang,selected:t.selected}))}));await player.stop();
  }
  if(process.argv.includes('--torrent')||process.argv.includes('--webseed')){
   const data=JSON.parse(fs.readFileSync('artifacts/probe-torrentio.strem.fun-_stream_movie_tt1254207_json.txt'));
   let stream=data.streams.find(s=>s.title.includes('NhaNc3'));
   if(process.argv.includes('--webseed')){const r=await fetch('https://webtorrent.io/torrents/sintel.torrent');assert.ok(r.ok);stream={torrentData:Buffer.from(await r.arrayBuffer()).toString('base64')};}
   console.log('Testing Creative Commons Big Buck Bunny torrent metadata…');
   const prepared=await player.prepare(stream);console.log('Torrent metadata ready:',prepared.files.map(f=>({name:f.name,index:f.index})));assert.ok(prepared.files.length);
   const index=prepared.selected??prepared.files[0].index;
   await player.play(player.torrentUrl(prepared.sessionId,index),{key:'bbb',item:{name:'Big Buck Bunny torrent test'}},stream);
   for(let i=0;i<120&&player.status.time<2;i++){await wait(500);if(i%20===19)console.log('Buffering:',JSON.stringify(await player.request('/sessions')));}
   assert.ok(player.status.time>=2,JSON.stringify(player.status));
   console.log('PASS: real torrent playback',JSON.stringify({time:player.status.time,duration:player.status.duration,tracks:player.status.tracks.map(t=>({type:t.type,codec:t.codec,lang:t.lang}))}));
   await player.stop();
  }
 }finally{await player.stop();}
})().catch(e=>{console.error(e);process.exitCode=1;});
