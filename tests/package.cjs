const { _electron: electron }=require('playwright');
process.env.MEDIAHAHA_BROWSER_PLAYER='1';
const path=require('node:path');
const assert=require('node:assert/strict');
(async()=>{
 const app=await electron.launch({executablePath:path.resolve('release/MediaHAHA-win32-x64/MediaHAHA.exe'),env:{...process.env,MEDIAHAHA_TEST_DATA:path.resolve('artifacts/package-profile')}});
 try{
   const window=await app.firstWindow();
   await window.locator('.hero').waitFor({timeout:30000});
   assert.ok(await window.evaluate(()=>!!window.Hls));
   assert.equal(await window.evaluate(()=>typeof window.require),'undefined');
   console.log('PASS: packaged executable launches, loads catalogs and bundled HLS, renderer has no Node access');
   await window.getByRole('button',{name:'Play a video URL',exact:true}).click();
   await window.locator('#video-url').fill('https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8');
   await window.getByRole('button',{name:'Play video',exact:true}).click();
   await window.waitForFunction(()=>document.querySelector('#video').currentTime>1.5,{},{timeout:30000});
   console.log('PASS: packaged HLS playback from live sample stream');
 }finally{await app.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
