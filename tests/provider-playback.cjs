const {_electron:electron}=require('playwright');const path=require('node:path');const fs=require('node:fs');
(async()=>{let app;try{
 app=await electron.launch({args:[path.resolve('.')],env:{...process.env,MEDIAHAHA_TEST_DATA:path.resolve('artifacts/provider-profile')}});const w=await app.firstWindow();await w.waitForFunction(()=>!!window.media&&typeof startPlayer==='function'&&!!state);
 for(const file of process.argv.slice(2)){
  const data=JSON.parse(fs.readFileSync(file));const streams=(data.streams||[]).filter(s=>s.url&&!/Download Only/i.test(s.description||s.title||''));
  let success=false;
  for(const s of streams.slice(0,3)){
   await w.evaluate(s=>{startPlayer({id:'provider-test',type:'movie',name:'Provider playback verification'},s,'provider-test');document.querySelector('#video').muted=true;},s);
   try{await w.waitForFunction(()=>{const v=document.querySelector('#video');return v.currentTime>1||v.error;},{},{timeout:20000});
    const result=await w.locator('#video').evaluate(v=>({time:v.currentTime,duration:v.duration,error:v.error?.message,decodedFrames:v.getVideoPlaybackQuality().totalVideoFrames,audioBytes:v.webkitAudioDecodedByteCount,audioTracks:v.audioTracks?.length,status:document.querySelector('#player-status').textContent}));
    console.log(JSON.stringify({file,source:s.name,host:new URL(s.url).hostname,...result}));success=result.time>1&&result.decodedFrames>0;
   }catch(e){console.log(JSON.stringify({file,source:s.name,status:'timeout',message:await w.locator('#player-status').textContent()}));}
   await w.evaluate(()=>stopPlayer());if(success)break;
  }
  console.log('RESULT',path.basename(file),success?'PLAYABLE':'NOT VERIFIED');
 }
}finally{if(app)await app.close();}})().catch(e=>{console.error(e);process.exitCode=1;});
