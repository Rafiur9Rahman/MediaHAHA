const { _electron: electron } = require('playwright');
process.env.MEDIAHAHA_BROWSER_PLAYER='1';
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const assert = require('node:assert/strict');
const root=path.resolve(__dirname,'..');
const artifacts=path.join(root,'artifacts');fs.mkdirSync(artifacts,{recursive:true});
const data=path.join(artifacts,`test-profile-${Date.now()}`);
const fixture=path.join(artifacts,'flower.mp4');
let app,server;
(async()=>{
  if(!fs.existsSync(fixture)){
    const response=await fetch('https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4');
    assert.ok(response.ok);fs.writeFileSync(fixture,Buffer.from(await response.arrayBuffer()));
  }
  const video=fs.readFileSync(fixture);
  server=http.createServer((req,res)=>{
    res.setHeader('Access-Control-Allow-Origin','*');
    if(req.url.startsWith('/video.mp4')){
      const range=req.headers.range;
      if(range){const [,start,end]=range.match(/bytes=(\d+)-(\d*)/);const a=Number(start),b=end?Math.min(Number(end),video.length-1):video.length-1;res.writeHead(206,{'Content-Type':'video/mp4','Accept-Ranges':'bytes','Content-Range':`bytes ${a}-${b}/${video.length}`,'Content-Length':b-a+1});res.end(video.subarray(a,b+1));}
      else{res.writeHead(200,{'Content-Type':'video/mp4','Content-Length':video.length});res.end(video);}return;
    }
    res.setHeader('Content-Type','application/json');
    const origin=`http://127.0.0.1:${server.address().port}`;
    if(req.url==='/manifest.json')res.end(JSON.stringify({id:'test.mediahaha',name:'Test Cinema',version:'1.0.0',resources:['catalog','meta','stream'],types:['movie','series'],catalogs:[{id:'sample',type:'movie',name:'Test films'}]}));
    else if(req.url.startsWith('/catalog/'))res.end(JSON.stringify({metas:[{id:'test-film',type:'movie',name:'Test film <script>oops</script>',description:'Playback test'},{id:'test-series',type:'series',name:'Test series'}]}));
    else if(req.url.startsWith('/meta/series/'))res.end(JSON.stringify({meta:{id:'test-series',type:'series',name:'Test series',videos:[{id:'test-series:1:1',season:1,episode:1,title:'First episode'},{id:'test-series:1:2',season:1,episode:2,title:'Second episode'}]}}));
    else if(req.url.startsWith('/meta/'))res.end(JSON.stringify({meta:{id:'test-film',type:'movie',name:'Test film <script>oops</script>',description:'Playback test'}}));
    else if(req.url.startsWith('/stream/'))res.end(JSON.stringify({streams:[{name:'Test direct source',url:origin+'/video.mp4'},{name:'Test torrent',infoHash:'abc'}]}));
    else{res.statusCode=404;res.end('{}');}
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  app=await electron.launch({args:[root],env:{...process.env,MEDIAHAHA_TEST_DATA:data}});
  let window=await app.firstWindow();const errors=[];window.on('pageerror',e=>errors.push(e.message));
  await window.locator('.hero').waitFor({timeout:35000});
  await window.waitForFunction(()=>[...document.querySelectorAll('.poster img')].some(i=>i.complete&&i.naturalWidth>0),{},{timeout:20000});
  await window.evaluate(()=>Promise.race([Promise.all([...document.images].map(i=>i.complete?Promise.resolve():new Promise(r=>{i.addEventListener('load',r,{once:true});i.addEventListener('error',r,{once:true});}))),new Promise(r=>setTimeout(r,7000))]));
  await window.screenshot({path:path.join(artifacts,'home.png')});
  assert.ok(await window.locator('.card').count()>0);console.log('PASS: live movie and TV catalogs');
  await window.locator('[data-page="anime"]').click();await window.locator('.card').first().waitFor({timeout:25000});console.log('PASS: live anime catalog');
  await window.locator('[data-page="addons"]').click();
  await window.getByRole('textbox',{name:'Addon manifest URL'}).fill(`http://127.0.0.1:${server.address().port}/manifest.json`);
  await window.getByRole('button',{name:'Connect addon',exact:true}).click();
  await window.getByRole('button',{name:'Browse Test films →'}).click();
  await window.locator('.card').first().click();await window.locator('#details').getByRole('heading',{name:'Test film <script>oops</script>',exact:true}).waitFor();
  assert.equal(await window.locator('#details script').count(),0);
  await window.getByRole('button',{name:'+ Watchlist',exact:true}).click();
  await window.getByRole('button',{name:'▶ Find streams',exact:true}).click();
  await window.getByRole('button',{name:/Test direct source/}).click();
  await window.waitForFunction(()=>document.querySelector('#video').currentTime>1.5,{},{timeout:15000});
  assert.equal(await window.locator('#video').evaluate(v=>v.error),null);console.log('PASS: addon install, metadata, safe text rendering, direct playback');
  await window.getByRole('button',{name:'Close player',exact:true}).click();
  await window.getByRole('button',{name:'Close title details'}).click();
  await window.locator('[data-page="history"]').click();assert.equal(await window.locator('.card').count(),1);
  await window.locator('[data-page="local"]').click();
  await app.evaluate(({dialog},file)=>{dialog.showOpenDialog=async()=>({canceled:false,filePaths:[file]});},fixture);
  await window.getByRole('button',{name:'+ Add videos',exact:true}).click();
  await window.getByRole('button',{name:'▶ Play',exact:true}).click();
  await window.waitForFunction(()=>document.querySelector('#video').currentTime>1.2,{},{timeout:15000});console.log('PASS: local picker, custom file protocol, local playback');
  const subfile=path.join(artifacts,'test.srt');fs.writeFileSync(subfile,'1\n00:00:00,000 --> 00:00:05,000\nSubtitle check\n');
  await app.evaluate(({dialog},file)=>{dialog.showOpenDialog=async()=>({canceled:false,filePaths:[file]});},subfile);
  await window.getByRole('button',{name:'Load subtitles',exact:true}).click();
  await window.waitForFunction(()=>document.querySelector('#video').textTracks[0]?.cues?.length===1,{},{timeout:10000});
  console.log('PASS: local SRT conversion and subtitle track');
  await window.getByRole('button',{name:'Close player',exact:true}).click();
  await window.locator('[data-page="addons"]').click();
  await window.getByRole('button',{name:'Browse Test films →'}).click();
  await window.getByRole('button',{name:/Test series/}).click();
  await window.getByRole('button',{name:'E1 First episode',exact:true}).click();
  await window.getByRole('button',{name:/Test direct source/}).click();
  await window.waitForFunction(()=>document.querySelector('#video').currentTime>1.2,{},{timeout:15000});
  await window.getByRole('button',{name:'Next episode →',exact:true}).click();
  await window.getByRole('heading',{name:'Episode 2 · Available sources',exact:true}).waitFor();
  await window.getByRole('button',{name:'Close title details'}).click();
  console.log('PASS: season and episode selection, next-episode navigation');
  assert.deepEqual(errors,[]);
  await app.close();
  app=await electron.launch({args:[root],env:{...process.env,MEDIAHAHA_TEST_DATA:data}});window=await app.firstWindow();
  await window.locator('[data-page="watchlist"]').click();await window.locator('.card').first().waitFor();
  assert.equal(await window.locator('.card h3').textContent(),'Test film <script>oops</script>');
  const saved=JSON.parse(fs.readFileSync(path.join(data,'library.json')));
  assert.equal(saved.addons.length,1);assert.equal(saved.local.length,1);assert.ok(saved.history.every(r=>r.time>1));
  console.log('PASS: watchlist, addons, local library and progress survive restart');
  console.log('ALL UI CHECKS PASSED');
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(async()=>{if(app)await app.close().catch(()=>{});if(server)server.close();});
