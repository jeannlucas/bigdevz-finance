// Aberto dentro da moldura de outro site, o Finance não carrega.
if (window.top !== window.self) {
  window.stop();
  throw new Error('O Finance não abre dentro de outro site.');
}

// Ponte entre o app e os recursos do aparelho: notificações e instalação.
(() => {
  const listeners = { notice: null, install: null };
  let installEvent = null;
  let pendingNotice = null;

  const params = new URLSearchParams(location.search);
  if (params.has('aviso')) {
    pendingNotice = { kind: params.get('aviso'), spaceId: Number(params.get('espaco')) || 0 };
    params.delete('aviso');
    params.delete('espaco');
    const query = params.toString();
    history.replaceState(history.state, '', location.pathname + (query ? `?${query}` : '') + location.hash);
  }

  // O Chrome avisa que dá para instalar antes de o app terminar de abrir.
  addEventListener('beforeinstallprompt', (event) => {
    event.preventDefault();
    installEvent = event;
    listeners.install?.();
  });
  addEventListener('appinstalled', () => {
    installEvent = null;
    listeners.install?.();
  });
  navigator.serviceWorker?.addEventListener('message', (event) => {
    if (event.data?.financeNotice) {
      listeners.notice?.(event.data.financeNotice, event.data.spaceId || 0);
    }
  });
  // Sem `onmessage`, a fila de mensagens só começa a andar com esta chamada.
  navigator.serviceWorker?.startMessages?.();

  const agent = navigator.userAgent;
  // O iPad se apresenta como Mac, mas tem tela de toque.
  const ios = /iPhone|iPad|iPod/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1);
  const supported = 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;

  const registration = async () => {
    const current = await navigator.serviceWorker.getRegistration('push/');
    // Escopo próprio: não disputa com o carregamento do app.
    return current && new URL(current.scope).pathname.endsWith('/push/') ? current : null;
  };
  const activated = async () => {
    const reg = await navigator.serviceWorker.register('push_sw.js', { scope: 'push/', updateViaCache: 'none' });
    const worker = reg.installing || reg.waiting;
    if (!reg.active && worker) {
      await new Promise((resolve, reject) => {
        worker.addEventListener('statechange', () => {
          if (worker.state === 'activated') resolve();
          if (worker.state === 'redundant') reject(new Error('service worker'));
        });
      });
    }
    return reg;
  };
  const bytes = (base64) =>
    Uint8Array.from(atob(base64.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
  const describe = (subscription) => {
    const { endpoint, keys } = subscription.toJSON();
    return JSON.stringify({ endpoint, p256dh: keys.p256dh, auth: keys.auth });
  };

  window.financeDevice = {
    platform: ios ? 'ios' : /Android/.test(agent) ? 'android' : 'desktop',
    get installed() {
      return matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
    },
    get canInstall() {
      return installEvent !== null;
    },
    async install() {
      const event = installEvent;
      if (!event) return false;
      installEvent = null;
      await event.prompt();
      return (await event.userChoice).outcome === 'accepted';
    },
    pushSupported: supported,
    get permission() {
      return supported ? Notification.permission : 'denied';
    },
    async currentSubscription() {
      if (!supported) return '';
      const subscription = await (await registration())?.pushManager.getSubscription();
      return subscription ? describe(subscription) : '';
    },
    // A permissão é pedida primeiro: o iPhone só aceita logo após o toque.
    async subscribe(publicKey) {
      if ((await Notification.requestPermission()) !== 'granted') return '';
      const reg = await activated();
      const key = bytes(publicKey);
      let subscription = await reg.pushManager.getSubscription();
      const used = subscription?.options.applicationServerKey;
      if (used && String(new Uint8Array(used)) !== String(key)) {
        await subscription.unsubscribe();
        subscription = null;
      }
      subscription ??= await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key });
      return describe(subscription);
    },
    async unsubscribe() {
      if (!supported) return;
      const subscription = await (await registration())?.pushManager.getSubscription();
      await subscription?.unsubscribe();
    },
    listen(notice, install) {
      listeners.notice = notice;
      listeners.install = install;
      if (pendingNotice) {
        const { kind, spaceId } = pendingNotice;
        pendingNotice = null;
        notice(kind, spaceId);
      }
    },
  };
})();
