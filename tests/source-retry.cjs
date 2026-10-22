const {_electron:electron}=require('playwright');const path=require('node:path');const assert=require('node:assert/strict');
(async()=>{let app;try{
 app=await electron.launch({args:[path.resolve('.')],env:{...process.env,MEDIAHAHA_TEST_DATA:path.resolve('artifacts/retry-profile'),MEDIAHAHA_BROWSER_PLAYER:''}});
 const w=await app.firstWindow();await w.waitForFunction(()=>typeof state!=='undefined'&&!!state);
 await app.evaluate(({ipcMain})=>{
  global.attempts=0;global.fakePaused=false;
  const replace=(name,fn)=>{ipcMain.removeHandler(name);ipcMain.handle(name,async(_e,...args)=>{try{return {ok:true,value:await fn(...args)}}catch(e){return {ok:false,error:e.message}}});};
  replace('native-stop',()=>true);replace('native-play',()=>{global.attempts++;if(global.attempts===1)throw new Error('Dead source');return true});
  replace('native-status',()=>({active:true,time:global.attempts===2?0:10,duration:100,tracks:[],paused:global.fakePaused}));
  replace('streams',()=>({streams:[1,2,3].map(n=>({name:'Source '+n,url:'https://example.com/'+n+'.mp4'})),providers:1,errors:[]}));
 });
 await w.evaluate(()=>{drawDetails({id:'test',type:'movie',name:'Test movie'});document.querySelector('#details').showModal();});
 assert.equal(await app.evaluate(()=>global.attempts),0,'opening details must not play');
 await w.getByRole('button',{name:'▶ Play',exact:true}).click();
 await w.waitForFunction(()=>sourceRun?.index===1&&!!document.querySelector('#native-surface'));
 await w.evaluate(()=>{sourceRun.lastProgress=Date.now()-31000;});
 await w.waitForFunction(()=>sourceRun?.index===2&&!!document.querySelector('#native-surface'));
 assert.equal(await app.evaluate(()=>global.attempts),3);
 await app.evaluate(()=>{global.fakePaused=true});await w.evaluate(()=>{sourceRun.lastProgress=Date.now()-31000;});await new Promise(r=>setTimeout(r,1200));
 assert.equal(await app.evaluate(()=>global.attempts),3,'pause must not retry');
 await app.evaluate(()=>{global.fakePaused=false});await w.evaluate(()=>{sourceRun.lastTime=10;sourceRun.lastProgress=Date.now()-31000;});
 await w.waitForFunction(()=>sourceRun===null);assert.equal(await app.evaluate(()=>global.attempts),3,'exhaustion must not loop');
 await w.keyboard.press('Escape');assert.equal(await w.locator('#player-dialog').evaluate(d=>d.open),false);
 console.log('PASS: explicit Play, failure retry, buffering retry, pause exclusion, exhausted-source stop, and cancellation');
}finally{if(app)await app.close();}})().catch(e=>{console.error(e);process.exitCode=1;});
