// Notificações com o app fechado. Só recebe avisos: não guarda telas nem dados.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let message = {};
  try {
    message = event.data ? event.data.json() : {};
  } catch (_) {
    // Mensagem ilegível: mostra o texto padrão, pois o navegador exige um aviso.
  }
  event.waitUntil(
    self.registration.showNotification(message.title || 'BigDev.Z Finance', {
      body: message.body || 'Toque para abrir.',
      icon: new URL('../icons/Icon-192.png', self.registration.scope).href,
      // Um aviso novo do mesmo tipo substitui o anterior.
      tag: `finance-${message.kind || 'geral'}`,
      data: { kind: message.kind || 'geral', spaceId: message.space_id || null },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const { kind, spaceId } = event.notification.data || {};
  const home = new URL('../', self.registration.scope);
  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      const open = windows.find((client) => client.url.startsWith(home.href));
      if (open) {
        open.postMessage({ financeNotice: kind, spaceId });
        return open.focus();
      }
      home.searchParams.set('aviso', kind || 'geral');
      if (spaceId) home.searchParams.set('espaco', String(spaceId));
      return self.clients.openWindow(home.href);
    })(),
  );
});
