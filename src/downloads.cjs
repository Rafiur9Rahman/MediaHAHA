const fs = require('node:fs');
const { Readable, Transform } = require('node:stream');
const { pipeline } = require('node:stream/promises');
const crypto = require('node:crypto');
async function transfer(url, destination, { signal, headers = {}, progress = () => {} } = {}) {
  if (!['http:', 'https:'].includes(new URL(url).protocol)) throw Error('Only HTTP downloads are supported.');
  const temporary = destination + '.' + crypto.randomUUID() + '.part';
  try {
    const response = await fetch(url, { headers, signal });
    if (!response.ok) throw Error('Download failed: HTTP ' + response.status);
    const type = response.headers.get('content-type') || '';
    if (/text\/|json|mpegurl|dash\+xml/i.test(type)) { await response.body?.cancel(); throw Error('This source is a webpage or streaming playlist. Choose a direct video or torrent source.'); }
    let received = 0;
    const total = Number(response.headers.get('content-length')) || 0;
    await pipeline(Readable.fromWeb(response.body), new Transform({transform(chunk, enc, done) { received += chunk.length; progress(received, total); done(null, chunk); }}), fs.createWriteStream(temporary, { flags: 'wx' }), { signal });
    if (!received || (total && received !== total)) throw Error('The download was incomplete.');
    // Link fails if the destination already exists; never overwrite another file.
    await fs.promises.link(temporary, destination);
    return destination;
  } finally { await fs.promises.rm(temporary, { force: true }).catch(() => {}); }
}
module.exports = { transfer };
