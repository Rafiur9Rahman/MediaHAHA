const CINEMETA = 'https://v3-cinemeta.strem.io';
function httpUrl(value) {
  const u = new URL(value);
  if (!['https:', 'http:'].includes(u.protocol) || u.username || u.password) throw new Error('Use an HTTP or HTTPS URL without embedded credentials.');
  return u;
}
function manifestUrl(value) {
  const u = httpUrl(String(value).trim().replace(/^stremio:\/\//, 'https://'));
  if (!u.pathname.endsWith('/manifest.json')) throw new Error('Paste the complete addon URL ending in /manifest.json.');
  u.hash = '';
  return u.href;
}
function resourceUrl(base, resource, type, id, extras = {}) {
  const root = manifestUrl(base).replace(/\/manifest\.json(?:\?.*)?$/, '');
  const extra = Object.entries(extras).filter(([,v]) => v !== '' && v != null).map(([k,v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join('&');
  return `${root}/${resource}/${encodeURIComponent(type)}/${encodeURIComponent(id)}${extra ? '/' + extra : ''}.json`;
}
function supports(manifest, resource, type, id = '') {
  return (manifest.resources || []).some(r => {
    const rule = typeof r === 'string' ? { name: r, types: manifest.types, idPrefixes: manifest.idPrefixes } : r;
    return rule.name === resource && (!rule.types || rule.types.includes(type)) && (!rule.idPrefixes || rule.idPrefixes.some(p => id.startsWith(p)));
  });
}
async function json(url, options = {}) {
  const response = await fetch(httpUrl(url), { ...options, signal: AbortSignal.timeout(18000) });
  if (!response.ok) throw new Error(`Service returned HTTP ${response.status}. Try again later.`);
  const body = await response.text();
  if (body.length > 12_000_000) throw new Error('Service response was too large.');
  try { return JSON.parse(body); } catch { throw new Error('The service did not return valid JSON.'); }
}
function cleanMeta(m, addon) {
  return { id: String(m.id), type: m.type || 'movie', name: m.name || 'Untitled', poster: m.poster || '', background: m.background || '', description: m.description || '', year: m.releaseInfo || m.year || '', rating: m.imdbRating || '', genres: m.genres || [], runtime: m.runtime || '', videos: m.videos || [], addon };
}
async function catalog(type, search = '', skip = 0, genre = '') {
  const data = await json(resourceUrl(CINEMETA + '/manifest.json', 'catalog', type, 'top', { search, skip, genre }));
  return (data.metas || []).map(m => cleanMeta(m));
}
async function anime(search = '', page = 1) {
  const query = `query ($search: String, $page: Int) { Page(page: $page, perPage: 40) { media(type: ANIME, isAdult: false, search: $search, sort: TRENDING_DESC) { id title { romaji english } coverImage { large } bannerImage description(asHtml: false) seasonYear averageScore genres episodes format } } }`;
  const data = await json('https://graphql.anilist.co', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ query, variables: { search: search || null, page } }) });
  if (data.errors) throw new Error(data.errors[0].message);
  return data.data.Page.media.map(m => ({ id: `anilist:${m.id}`, type: 'anime', name: m.title.english || m.title.romaji, originalName: m.title.romaji, poster: m.coverImage.large, background: m.bannerImage, description: m.description, year: m.seasonYear, rating: m.averageScore ? m.averageScore / 10 : '', genres: m.genres, episodes: m.episodes, format: m.format }));
}
function rankAudio(streams, mode) {
  if(!['sub','dub'].includes(mode))return streams;
  const score=s=>{const t=[s.name,s.title,s.description,s.behaviorHints?.filename].join(' ');const multi=/dual[ ._-]*audio|multi[ ._-]*audio/i.test(t);const dub=/\bdub(?:bed)?\b|english[ ._-]*audio|\bENG\b/i.test(t);const sub=/\bsub(?:bed)?\b|japanese|\bJPN\b/i.test(t);return multi?3:mode==='dub'?(dub?4:sub?-2:0):(sub?4:dub?-2:0);};
  return [...streams].sort((a,b)=>score(b)-score(a));
}
module.exports = { CINEMETA, httpUrl, manifestUrl, resourceUrl, supports, json, cleanMeta, catalog, anime, rankAudio };
