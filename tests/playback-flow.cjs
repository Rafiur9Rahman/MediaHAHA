const {_electron:electron}=require('playwright');
const assert=require('node:assert/strict');const path=require('node:path');const fs=require('node:fs');const http=require('node:http');
(async()=>{let app;const server=http.createServer((_req,res)=>{res.setHeader('Content-Type','video/mp4');res.end(fs.readFileSync('artifacts/flower.mp4'));});await new Promise(r=>server.listen(0,'127.0.0.1',r));try{
 app=await electron.launch({...process.argv.includes('--packaged')?{executablePath:path.resolve('release/MediaHAHA-win32-x64/MediaHAHA.exe')}:{args:[path.resolve('.')]},env:{...process.env,MEDIAHAHA_TEST_DATA:path.resolve('artifacts/flow-profile'),MEDIAHAHA_BROWSER_PLAYER:'1'}});
 const w=await app.firstWindow();await w.waitForFunction(()=>typeof state!=='undefined'&&!!state);
 await app.evaluate(({ipcMain},url)=>{ipcMain.removeHandler('streams');ipcMain.handle('streams',(_e,type,id,mode)=>({ok:true,value:{streams:[{externalUrl:'https://example.com',name:'External only'},{url:url+'?recommended',name:'Recommended'},{url:url+'?second',name:'Second'}],errors:[],providers:1,mode}}));},`http://127.0.0.1:${server.address().port}/flower.mp4`);
 await w.evaluate(()=>{drawDetails({id:'fixture',type:'movie',name:'Fixture anime',animePlayback:true});document.querySelector('#details').showModal();});
 await w.getByLabel('Anime audio').selectOption('dub');
 await w.getByRole('button',{name:'▶ Play',exact:true}).click();await w.locator('#player-dialog').waitFor();
 assert.ok(await w.locator('#video').evaluate(v=>v.src.endsWith('?recommended')),'Play must skip external-only entries and pick first compatible source');
 assert.equal(await w.evaluate(()=>animeAudio),'dub');
 await w.getByRole('button',{name:'Close player',exact:true}).click();
 await w.getByRole('button',{name:'Choose source',exact:true}).click();await w.getByRole('button',{name:/Recommended/}).waitFor();
 assert.equal(await w.locator('#player-dialog').evaluate(d=>d.open),false,'manual source choice must not autoplay');
 await w.mouse.click(2,2);assert.equal(await w.locator('#details').evaluate(d=>d.open),false,'backdrop must dismiss details');
 console.log('PASS: recommended-source autoplay, manual source selection, saved Sub/Dub preference, backdrop dismissal');
}finally{if(app)await app.close();await new Promise(r=>server.close(r));}})().catch(e=>{console.error(e);process.exitCode=1;});
