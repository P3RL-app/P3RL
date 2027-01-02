/* only for phone notifications on Android. It keeps and changes nothing */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('notificationclick', e => { e.notification.close(); e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(l => l[0] ? l[0].focus() : self.clients.openWindow('./'))) });
