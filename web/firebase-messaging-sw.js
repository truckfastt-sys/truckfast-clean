// Firebase Messaging service worker for web push notifications
// Uses compat libraries for simplicity
importScripts('https://www.gstatic.com/firebasejs/10.13.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.13.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyChSXiqMq4QvmBEjtW7dENgs0ff4Bpq7OE',
  appId: '1:791916231019:web:84214c3e5ed867b875b42e',
  messagingSenderId: '791916231019',
  projectId: 'truckfastapp',
  authDomain: 'truckfastapp.firebaseapp.com',
  storageBucket: 'truckfastapp.appspot.com',
  measurementId: 'G-N1HSJCRGWG',
});

const messaging = firebase.messaging();

// Show notifications when messages arrive in the background
messaging.onBackgroundMessage((payload) => {
  const title = (payload.notification && payload.notification.title) || 'Nova notificação';
  const body = (payload.notification && payload.notification.body) || '';
  self.registration.showNotification(title, {
    body,
    icon: '/icons/Icon-192.png',
    data: payload.data || {},
  });
});

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(clientList) {
      for (const client of clientList) {
        if ('focus' in client) return client.focus();
      }
      if (clients.openWindow) return clients.openWindow('/notifications');
    })
  );
});
