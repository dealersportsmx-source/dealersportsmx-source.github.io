/* Guarda las apps en el aparato para que abran sin internet.
   Cuando hay internet, revisa en segundo plano si hay una versión nueva. */
const CACHE = 'mis-apps-v138';
const FILES = ["/", "/index.html", "/manifest.webmanifest", "/precios.js", "/icon-180.png", "/icon-512.png", "/cotizador/", "/cotizador/index.html", "/cotizador/manifest.webmanifest", "/cotizador/icon-180.png", "/cotizador/icon-512.png", "/facturas/prueba.html", "/facturas/", "/facturas/index.html", "/facturas/manifest.webmanifest", "/facturas/icon-180.png", "/facturas/icon-512.png", "/facturas/logo.png","/clientes/prueba.html", "/clientes/", "/clientes/index.html", "/clientes/manifest.webmanifest", "/clientes/icon-180.png", "/clientes/icon-512.png", "/catalogo/prueba.html", "/catalogo/", "/catalogo/index.html", "/catalogo/manifest.webmanifest", "/catalogo/icon-180.png", "/catalogo/icon-512.png", "/historias/", "/historias/index.html", "/historias/manifest.webmanifest", "/historias/icon-180.png", "/historias/icon-512.png", "/historias/marcas/gymshark.png", "/historias/marcas/gymshark-tiburon.png", "/historias/marcas/youngla.png", "/historias/marcas/dfyne.png", "/historias/marcas/controlled-insanity.png", "/historias/marcas/civil-regime.png", "/historias/marcas/darc-sport.png", "/historias/marcas/breathe-divinity.png", "/drops/", "/drops/index.html", "/drops/manifest.webmanifest", "/drops/icon-180.png", "/drops/icon-512.png", "/disenos/", "/disenos/index.html", "/disenos/manifest.webmanifest", "/disenos/icon-180.png", "/disenos/icon-512.png", "/disenos/logo.png", "/pedidos/", "/pedidos/index.html", "/pedidos/manifest.webmanifest", "/pedidos/icon-180.png", "/pedidos/icon-512.png"];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' })))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
      .then(() => { refrescarCatalogo(); }) // sin esperarla: la ventana que se recarga necesita que esto ya haya terminado
  );
});

/* Una ventana del Catálogo abierta desde antes publicaba datos viejos y deshacía cambios.
   Al salir una versión nueva se le avisa a cada ventana: la que sabe responder se recarga sola cuando no estás editando;
   la que no responde es de una versión vieja y se recarga aquí. */
async function refrescarCatalogo() {
  const vs = (await self.clients.matchAll({ type: 'window' })).filter(c => new URL(c.url).pathname.startsWith('/catalogo/'));
  await Promise.all(vs.map(c => new Promise(listo => {
    const m = new MessageChannel(), t = setTimeout(() => { c.navigate(c.url).catch(() => {}).then(listo); }, 3000);
    m.port1.onmessage = () => { clearTimeout(t); listo(); };
    c.postMessage({ tipo: 'version-nueva' }, [m.port2]);
  })));
}

self.addEventListener('fetch', e => {
  const req = e.request;
  const u = new URL(req.url);
  // La tienda pública (/tienda/) no se guarda aquí: siempre se ve la versión más nueva
  if (req.method !== 'GET' || u.origin !== location.origin || u.pathname.startsWith('/tienda/') || u.pathname.startsWith('/drops/') && u.pathname.endsWith('.json')) return; // los lanzamientos de Drops siempre frescos
  e.respondWith(caches.open(CACHE).then(async cache => {
    const cached = await cache.match(req, { ignoreSearch: true });
    // Siempre pregunta al servidor, sin usar la memoria vieja del navegador
    const fresh = fetch(u.origin + u.pathname, { cache: 'no-cache' }).then(res => {
      if (res && res.ok) cache.put(u.origin + u.pathname, res.clone());
      return res;
    }).catch(() => null);
    // Las páginas: primero la versión nueva; si no hay internet, la guardada
    if (req.mode === 'navigate') {
      const res = await Promise.race([fresh, new Promise(r => setTimeout(() => r(null), 4000))]);
      if (res && res.ok) return res;
      if (cached) return cached;
    }
    if (cached) { e.waitUntil(fresh); return cached; }
    const res = await fresh;
    if (res) return res;
    if (req.mode === 'navigate') {
      const u = new URL(req.url);
      const fallback = await cache.match(u.pathname.replace(/[^/]*$/, '') + 'index.html');
      if (fallback) return fallback;
    }
    return new Response('Sin conexión', { status: 503, headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
  }));
});
