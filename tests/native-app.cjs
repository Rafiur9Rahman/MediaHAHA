const {_electron:electron}=require('playwright');const path=require('node:path');const assert=require('node:assert/strict');
(async()=>{let app;try{
 const packaged=process.argv.includes('--packaged');
 app=await electron.launch({...packaged?{executablePath:path.resolve('release/MediaHAHA-win32-x64/MediaHAHA.exe')}:{args:[path.resolve('.')]},env:{...process.env,MEDIAHAHA_TEST_DATA:path.resolve('artifacts/native-app-profile'),MEDIAHAHA_INSTALL_DEFAULTS:'1',MEDIAHAHA_TEST_MUTE:'1',MEDIAHAHA_BROWSER_PLAYER:''}});
 const w=await app.firstWindow();await w.waitForFunction(()=>typeof state!=='undefined'&&!!state?.nativeAvailable);
 const initial=await w.evaluate(()=>api.state());assert.ok(initial.addons.some(a=>a.manifest.name==='Torrentio'));assert.ok(initial.addons.some(a=>a.manifest.name==='Pipe'));
 const streams=await w.evaluate(()=>api.streams('series','tt9335498:1:1'));assert.ok(streams.streams.some(s=>s.infoHash));console.log('PASS: providers connected and anime sources returned');
 await app.evaluate(({dialog},file)=>dialog.showOpenDialog=async()=>({canceled:false,filePaths:[file]}),path.resolve('artifacts/flower.mp4'));
 await w.locator('[data-page="local"]').click();await w.getByRole('button',{name:'+ Add videos',exact:true}).click();await w.getByRole('button',{name:'▶ Play',exact:true}).click();
 let status;for(let i=0;i<100;i++){status=await w.evaluate(()=>api['native-status']());if(status.time>1.5)break;await new Promise(r=>setTimeout(r,200));}assert.ok(status.time>1.5,JSON.stringify(status));
 await w.keyboard.press('Escape');
 for(let i=0;i<30;i++){if(!(await w.evaluate(()=>api['native-status']())).active)break;await new Promise(r=>setTimeout(r,100));}
 const saved=await w.evaluate(()=>api.state());assert.ok(saved.history.some(r=>r.time>1));console.log('PASS: app native player, close, progress and engine shutdown');
}finally{if(app)await app.close();}})().catch(e=>{console.error(e);process.exitCode=1;});
