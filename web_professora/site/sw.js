// Professora Bora v2 — guarda a página no aparelho para abrir depressa e mesmo com rede fraca.
// Rede primeiro (chega sempre a versão nova); sem rede, a cópia guardada.
// As ligações à professora (Supabase e Gemini) nunca passam por aqui.
const CACHE = 'professora-v2-2026-12-08';
const BASE = ['./', 'index.html', 'app.js?v=2', 'app.css?v=2', 'desenhos.js?v=2', 'manifest.webmanifest', 'icon.svg', 'icon-192.png', 'icon-512.png', 'img/lista.json'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(BASE)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== CACHE && k !== 'prof-lembrete').map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  e.respondWith(
    fetch(e.request)
      .then((r) => { if (r.ok) { const copia = r.clone(); caches.open(CACHE).then((c) => c.put(e.request, copia)); } return r; })
      .catch(() => caches.match(e.request).then((r) => r || (e.request.mode === 'navigate' ? caches.match('index.html') : Response.error())))
  );
});

// Lembrete diário (Chrome com a app instalada: periodic background sync). A página escreve a hora em cache 'prof-lembrete'.
self.addEventListener('periodicsync', (e) => {
  if (e.tag !== 'lembrete') return;
  e.waitUntil((async () => {
    const c = await caches.open('prof-lembrete'); const r = await c.match('lembrete.json'); if (!r) return;
    const l = await r.json(); if (!l.ligado) return;
    const agora = new Date(), dia = `${agora.getFullYear()}-${String(agora.getMonth() + 1).padStart(2, '0')}-${String(agora.getDate()).padStart(2, '0')}`;
    const [h, m] = String(l.hora || '19:00').split(':').map(Number);
    if (l.ultimo === dia || agora.getHours() * 60 + agora.getMinutes() < h * 60 + m || l.avisado === dia) return;
    await self.registration.showNotification('Professora Bora', { body: 'A tua professora está à tua espera. 5 minutos hoje?', icon: 'icon-192.png', badge: 'icon-192.png', tag: 'lembrete' });
    await c.put('lembrete.json', new Response(JSON.stringify({ ...l, avisado: dia }), { headers: { 'Content-Type': 'application/json' } }));
  })());
});
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window' }).then((ws) => (ws[0] ? ws[0].focus() : self.clients.openWindow('./'))));
});
