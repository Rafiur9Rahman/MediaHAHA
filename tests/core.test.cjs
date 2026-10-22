const test = require('node:test');
const assert = require('node:assert/strict');
const { manifestUrl, resourceUrl, supports } = require('../src/core.cjs');
test('addon URLs accept Stremio links and preserve configuration paths', () => {
  assert.equal(manifestUrl('stremio://example.org/config/manifest.json'), 'https://example.org/config/manifest.json');
  assert.equal(resourceUrl('https://example.org/private-config/manifest.json', 'stream', 'series', 'tt123:1:2'), 'https://example.org/private-config/stream/series/tt123%3A1%3A2.json');
});
test('resource paths encode search and identifier data', () => {
  const url = resourceUrl('https://example.org/manifest.json','catalog','movie','top',{search:'A/B & C',skip:0});
  assert.equal(url,'https://example.org/catalog/movie/top/search=A%2FB%20%26%20C&skip=0.json');
});
test('non-web schemes and incomplete manifests cannot be installed', () => {
  for(const value of ['file:///C:/secret/manifest.json','javascript:alert(1)','https://example.org','https://user:pass@example.org/manifest.json']) assert.throws(()=>manifestUrl(value));
});
test('provider selection respects media types and episode ID prefixes', () => {
  const global = {resources:['stream'],types:['movie','series'],idPrefixes:['tt']};
  assert.equal(supports(global,'stream','series','tt42:1:2'),true);
  assert.equal(supports(global,'stream','series','anilist:42'),false);
  assert.equal(supports(global,'stream','anime','tt42'),false);
  const scoped = {resources:[{name:'stream',types:['anime'],idPrefixes:['kitsu:']}]};
  assert.equal(supports(scoped,'stream','anime','kitsu:9'),true);
  assert.equal(supports(scoped,'catalog','anime','kitsu:9'),false);
});
test('anime audio preference ranks explicit and dual audio without dropping unknown releases',()=>{
 const {rankAudio}=require('../src/core.cjs');const sources=[{title:'Unknown 1080p'},{title:'Japanese SUB'},{title:'English Dub'},{title:'Dual Audio'}];
 assert.equal(rankAudio(sources,'dub')[0].title,'English Dub');assert.equal(rankAudio(sources,'sub')[0].title,'Japanese SUB');assert.equal(rankAudio(sources,'dub')[1].title,'Dual Audio');assert.equal(rankAudio(sources,'sub').length,4);assert.equal(rankAudio(sources,undefined),sources);
});
