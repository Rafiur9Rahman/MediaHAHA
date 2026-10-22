const { app, BrowserWindow, ipcMain, dialog, protocol, net, shell } = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const crypto = require('node:crypto');
const core = require('./core.cjs');
const youtube = require('./youtube.cjs');
const animeLibrary = require('./anime.cjs');
const { NativePlayback } = require('./native.cjs');
const { VideoHost } = require('./video-host.cjs');
if (process.env.MEDIAHAHA_TEST_DATA) app.setPath('userData', process.env.MEDIAHAHA_TEST_DATA);
protocol.registerSchemesAsPrivileged([{ scheme: 'mediahaha', privileges: { standard: true, secure: true, supportFetchAPI: true, stream: true, bypassCSP: false } }]);
let win, state, native, videoHost;
const localFiles = new Map();
const defaults = () => ({ addons: [], watchlist: [], history: [], local: [] });
function save() {
  const p = path.join(app.getPath('userData'), 'library.json');
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p + '.tmp', JSON.stringify(state, null, 2));
  fs.renameSync(p + '.tmp', p);
}
function registerFile(file, id = crypto.randomUUID()) {
  localFiles.set(id, file);
  return { id, name: path.basename(file), path: file, url: `mediahaha://local/${id}` };
}
function handle(name, fn) {
  ipcMain.handle(name, async (event, ...args) => {
    if (event.sender !== win.webContents || event.senderFrame !== win.webContents.mainFrame) throw new Error('Invalid sender');
    try { const value=await fn(...args);return { ok: true, value:value===state?{...state,nativeAvailable:native?.available()}:value }; }
    catch (e) { return { ok: false, error: e.name === 'TimeoutError' ? 'The service timed out. Please retry.' : e.message }; }
  });
}
app.whenReady().then(() => {
  try { state = { ...defaults(), ...JSON.parse(fs.readFileSync(path.join(app.getPath('userData'), 'library.json'), 'utf8')) }; }
  catch { state = defaults(); }
  if ((!process.env.MEDIAHAHA_TEST_DATA || process.env.MEDIAHAHA_INSTALL_DEFAULTS==='1') && !state.freeProvidersConnected) {
    for (const addon of require('./providers.json')) {
      if (!state.addons.some(a => a.manifest.id === addon.manifest.id)) state.addons.push(addon);
    }
    state.freeProvidersConnected = true;
    save();
  }
  if (Object.hasOwn(state, 'music')) { delete state.music; save(); }
  const runtime = app.isPackaged ? path.join(process.resourcesPath, 'runtime') : path.join(__dirname, '..', 'runtime');
  native = new NativePlayback(runtime, app.getPath('userData'), record => {
    state.history = [record, ...state.history.filter(r => r.key !== record.key)].slice(0, 150); save();
  });
  state.local = state.local.map(f => registerFile(f.path, f.id));
  protocol.handle('mediahaha', req => {
    const u = new URL(req.url);
    const file = u.hostname === 'local' && localFiles.get(u.pathname.slice(1));
    if (!file) return new Response('Not found', { status: 404 });
    return net.fetch(pathToFileURL(file).href, { headers: req.headers });
  });
  require('./library-main.cjs')({app,dialog,shell,handle,state,save,registerFile,runtime,getWindow:()=>win});
  handle('state', () => ({ ...state, nativeAvailable: native.available() }));
  handle('native-status', () => native.snapshot());
  handle('native-stop', async () => { await native.stop();videoHost?.close();if(win.isFullScreen())win.setFullScreen(false); });
  handle('native-bounds', bounds => videoHost?.bounds(bounds));
  handle('native-fullscreen', async () => {const full=!win.isFullScreen();win.setFullScreen(full);await native.command(['script-message','embedded-fullscreen',full?'yes':'no']).catch(()=>{});return full;});
  handle('native-purge', () => native.purge());
  handle('torrent-prepare', stream => native.prepare(stream));
  handle('torrent-open', async () => {
    const result=await dialog.showOpenDialog(win,{properties:['openFile'],filters:[{name:'Torrent file',extensions:['torrent']}]});
    if(result.canceled)return null;
    const file=result.filePaths[0];if(fs.statSync(file).size>10*1024*1024)throw new Error('Torrent metadata must be under 10 MB.');
    return {name:path.basename(file),torrentData:fs.readFileSync(file).toString('base64')};
  });
  handle('native-play', async ({item, stream, id, episode, torrent}) => {
      if(item.type==='youtube'){const token=native.token;stream=await youtube.resolve(runtime,item.id);if(token!==native.token)throw Error('Playback cancelled.');}
    let url = stream.url;
    if (torrent) url = native.torrentUrl(torrent.sessionId, torrent.index);
    else if (item.type === 'local') {
      url = localFiles.get(item.id); if (!url) throw new Error('This local file is no longer in the library.');
    } else core.httpUrl(url);
    const key = `${item.type}:${id}`;
    const old = state.history.find(r => r.key === key);
    const resumeAt = old && old.time < old.duration - 10 ? old.time : 0;
    const record = { key, item: { ...item, videos: undefined }, id, episode, resumeAt,
      directUrl: item.type === 'direct' || item.id === 'sample-bbb' ? stream.url : undefined,
      torrentStream: item.type === 'torrent' ? { infoHash: torrent?.sessionId || stream.infoHash, url: stream.url, fileIdx: torrent?.index, sources: stream.sources } : undefined };
    await native.closePlayer();
    try {const windowId=await videoHost.open();await native.play(url, record, stream, windowId);return true;}
    catch(e){await native.stop();videoHost.close();throw e;}
  });
  handle('native-command', (name, value) => {
    if (name === 'pause') return native.command(['cycle', 'pause']);
    if (name === 'mute') return native.command(['cycle', 'mute']);
    if (name === 'volume' && Number.isFinite(value)) return native.command(['set_property', 'volume', Math.max(0,Math.min(300,value))]);
    if (name === 'seek' && Number.isFinite(value)) return native.command(['seek', Math.max(0,value), 'absolute']);
    if (['aid','sid'].includes(name) && (value === 'no' || Number.isInteger(value))) return native.command(['set_property', name, value]);
    throw new Error('Unsupported playback command.');
  });
  handle('native-subtitle', async () => {
    const result=await dialog.showOpenDialog(win,{properties:['openFile'],filters:[{name:'Subtitles',extensions:['srt','vtt','ass','ssa','sub']}]});
    if(!result.canceled)await native.command(['sub-add',result.filePaths[0],'select']);
    return true;
  });
  handle('catalog', (type, search, skip, genre) => core.catalog(type === 'movie' ? 'movie' : 'series', String(search || '').slice(0,200), Number(skip) || 0, genre || ''));
  handle('anime', (search, page) => core.anime(search, page));
  handle('anime-sources',()=>animeLibrary.choices.map(({id,name})=>({id,name})));
  handle('anime-library',(source,search,mode,skip)=>animeLibrary.browse(source,String(search||'').slice(0,200),mode,Number(skip)||0));
  handle('youtube-search',search=>youtube.search(runtime,search));
  handle('meta', async item => {
    if(item.type==='youtube')return item;
    if(item.animeProvider)return animeLibrary.meta(item);
    if (item.type === 'anime') return item;
    const base = item.addon || core.CINEMETA + '/manifest.json';
    if (item.addon && !state.addons.some(a => a.url === base)) throw new Error('This addon is no longer installed.');
    const result = await core.json(core.resourceUrl(base, 'meta', item.type, item.id));
    if (!result.meta) throw new Error('No title details were returned.');
    return core.cleanMeta(result.meta, item.addon);
  });
  handle('install', async raw => {
    const url = core.manifestUrl(raw);
    const manifest = await core.json(url);
    if (!manifest.id || !manifest.name || !Array.isArray(manifest.resources)) throw new Error('This is not a valid Stremio addon manifest.');
    if (state.addons.some(a => a.url === url)) throw new Error('That addon is already installed.');
    state.addons.push({ url, manifest }); save(); return state;
  });
  handle('remove-addon', url => { state.addons = state.addons.filter(a => a.url !== url); save(); return state; });
  handle('addon-catalog', async (url, type, id, search = '', skip = 0) => {
    const addon = state.addons.find(a => a.url === url);
    if (!addon) throw new Error('Addon is not installed.');
    const cat = (addon.manifest.catalogs || []).find(c => c.id === id && c.type === type);
    if (!cat) throw new Error('Unknown catalog');
    const extras = {}; const names = (cat.extra || []).map(e => e.name).concat(cat.extraSupported || []);
    if (search && names.includes('search')) extras.search = search;
    if (skip && names.includes('skip')) extras.skip = skip;
    const result = await core.json(core.resourceUrl(url, 'catalog', type, id, extras));
    return (result.metas || []).map(m => core.cleanMeta({ ...m, type: m.type || type }, url));
  });
  handle('streams', async (type, id, audioMode, animeProvider) => {
    if(animeProvider)return animeLibrary.streams(type,id,animeProvider,audioMode);
    const addons = state.addons.filter(a => core.supports(a.manifest, 'stream', type, id));
    const results = await Promise.all(addons.map(async a => {
      try { const data = await core.json(core.resourceUrl(a.url, 'stream', type, id)); return { name: a.manifest.name, streams: (data.streams || []).map(s => ({ ...s, provider: a.manifest.name })) }; }
      catch (e) { return { name: a.manifest.name, error: e.message, streams: [] }; }
    }));
    const seen=new Set();
    const streams=results.flatMap(r=>r.streams).filter(s=>{
      if (/donat|discord|support the|download only/i.test([s.name,s.title,s.description].join(' '))) return false;
      const key=s.infoHash ? `${s.infoHash}:${s.fileIdx ?? s.behaviorHints?.filename ?? ''}` : s.url||s.externalUrl;
      if(!key||seen.has(key))return false;seen.add(key);return true;
    }).sort((a,b)=>{
      const score=s=>{const t=[s.name,s.title,s.description].join(' ');const seeds=Number(t.match(/👤\s*(\d+)/)?.[1]||0);return Math.log2(seeds+1)*10+(/1080/.test(t)?20:0)+(/720/.test(t)?10:0)-(/2160|4K|remux/i.test(t)?25:0);};return score(b)-score(a);
    });
    return { streams:core.rankAudio(streams,audioMode), errors: results.filter(r => r.error).map(r => `${r.name}: ${r.error}`), providers: addons.length };
  });
  handle('watchlist', item => {
    const found = state.watchlist.some(m => m.id === item.id && m.type === item.type);
    state.watchlist = found ? state.watchlist.filter(m => !(m.id === item.id && m.type === item.type)) : [{ ...item, videos: undefined }, ...state.watchlist];
    save(); return state;
  });
  handle('progress', record => {
    state.history = [record, ...state.history.filter(r => r.key !== record.key)].slice(0, 150); save(); return true;
  });
  handle('clear-history', () => { state.history = []; save(); return state; });
  handle('open-files', async () => {
    const result = await dialog.showOpenDialog(win, { title: 'Add videos to your library', properties: ['openFile', 'multiSelections'], filters: [{ name: 'Videos', extensions: ['mp4', 'm4v', 'webm', 'mkv', 'mov', 'avi', 'ogg', 'ts', 'm2ts', 'wmv', 'flv', 'mpg', 'mpeg'] }] });
    if (result.canceled) return state;
    for (const file of result.filePaths) if (!state.local.some(f => f.path === file)) state.local.push(registerFile(file));
    save(); return state;
  });
  handle('remove-local', id => { state.local = state.local.filter(f => f.id !== id); localFiles.delete(id); save(); return state; });
  handle('subtitle', async () => {
    const result = await dialog.showOpenDialog(win, { properties: ['openFile'], filters: [{ name: 'Subtitles', extensions: ['vtt', 'srt'] }] });
    if (result.canceled) return null;
    let text = fs.readFileSync(result.filePaths[0], 'utf8').replace(/^\uFEFF/, '');
    if (!text.startsWith('WEBVTT')) text = 'WEBVTT\n\n' + text.replace(/(\d{2}:\d{2}:\d{2}),(\d{3})/g, '$1.$2');
    return text;
  });
  handle('external', url => { core.httpUrl(url); return shell.openExternal(url); });
  win = new BrowserWindow({ width: 1440, height: 940, minWidth: 900, minHeight: 650, backgroundColor: '#0b0d12', title: 'MediaHAHA', autoHideMenuBar: true, webPreferences: { preload: path.join(__dirname, 'preload.cjs'), contextIsolation: true, nodeIntegration: false, sandbox: true } });
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  videoHost=new VideoHost(runtime,win);
  videoHost.onVolume=value=>{native.command(['set_property','volume',value]).catch(()=>{});native.command(['script-message','embedded-show-controls']).catch(()=>{});};
  native.onAction=action=>{if(!win.isDestroyed())win.webContents.send('player-action',action);};
  win.webContents.on('before-input-event',(event,input)=>{
    if(input.type!=='keyDown')return;
    if(input.key==='Escape'){event.preventDefault();win.webContents.send('player-action','escape');}
    else if(input.key==='F11'&&native.status.active){event.preventDefault();win.webContents.send('player-action','fullscreen');}
  });
  for(const [event,full] of [['enter-full-screen',true],['leave-full-screen',false]])win.on(event,()=>{
    native.command(['script-message','embedded-fullscreen',full?'yes':'no']).catch(()=>{});
    win.webContents.send('player-action',full?'fullscreen-enter':'fullscreen-leave');
  });
  win.once('ready-to-show',()=>{win.show();win.focus();});
  win.webContents.on('render-process-gone',()=>{native.stop();videoHost.close();});
  win.webContents.on('will-navigate', event => event.preventDefault());
  win.webContents.session.setPermissionRequestHandler((_wc, _p, cb) => cb(false));
  win.loadFile(path.join(__dirname, 'index.html'));
});
app.on('window-all-closed', () => app.quit());
app.on('before-quit', () => {native?.stop();videoHost?.close();});
