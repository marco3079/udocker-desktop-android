// Service worker do app udocker: guarda a interface para abrir mesmo com o Debian desligado
// (mostra o aviso "Engine stopped" em vez de erro do navegador). A API nunca é guardada.
const CACHE = 'udocker-v1';
const ARQS = ['/', '/manifest.json', '/icon-192.png', '/icon-512.png', '/icon-maskable.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ARQS)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.pathname.startsWith('/api/')) return;
  // rede primeiro (sempre a versão mais nova); cache se o painel estiver fora do ar
  e.respondWith(
    fetch(e.request).then(r => {
      const copia = r.clone();
      caches.open(CACHE).then(c => c.put(u.pathname === '/index.html' ? '/' : e.request, copia));
      return r;
    }).catch(() => caches.match(e.request, {ignoreSearch: true}).then(r => r || caches.match('/')))
  );
});
