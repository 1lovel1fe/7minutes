// 7 minutes: maakt de app offline bruikbaar.
// Verhoog VERSIE bij elke nieuwe upload, dan haalt iedereen de nieuwe versie op.
const VERSIE = '7min-22';
const BESTANDEN = ['./', './index.html', './config.js', './manifest.webmanifest', './icon-192.png', './icon-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSIE).then(c => c.addAll(BESTANDEN)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(ks => Promise.all(ks.filter(k => k !== VERSIE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.hostname.endsWith('supabase.co')) return;            // opslag: altijd via internet
  if (url.hostname.includes('fonts.g')) {                       // lettertypes: één keer ophalen, dan bewaren
    e.respondWith(caches.open(VERSIE).then(c => c.match(req).then(hit => hit || fetch(req).then(r => { c.put(req, r.clone()); return r; }))));
    return;
  }
  if (url.origin !== location.origin) return;
  // eigen bestanden: eerst internet (nieuwste versie), anders de bewaarde kopie
  e.respondWith(fetch(req).then(r => {
    if (r.ok) { const k = r.clone(); caches.open(VERSIE).then(c => c.put(req, k)); }
    return r;
  }).catch(() => caches.match(req, {ignoreSearch: true}).then(hit => hit || caches.match('./index.html'))));
});
