const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('playerEvents',{onAction:callback=>{ipcRenderer.on('player-action',(_event,action)=>callback(action));}});
const channels = ['download-batch','download-history','downloads-list','download-start','download-cancel','download-reveal','anime-sources','anime-library','youtube-search','state', 'catalog', 'anime', 'meta', 'install', 'remove-addon', 'addon-catalog', 'streams', 'watchlist', 'progress', 'clear-history', 'open-files', 'remove-local', 'subtitle', 'external', 'native-status', 'native-stop', 'native-purge', 'torrent-prepare', 'torrent-open', 'native-play', 'native-command', 'native-subtitle', 'native-bounds', 'native-fullscreen'];
contextBridge.exposeInMainWorld('media', Object.fromEntries(channels.map(name => [name, async (...args) => {
  const result = await ipcRenderer.invoke(name, ...args);
  if (!result.ok) throw new Error(result.error);
  return result.value;
}])));
