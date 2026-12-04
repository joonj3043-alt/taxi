self.addEventListener('install',e=>e.waitUntil(self.skipWaiting()));
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('push',e=>{
  let data={};try{data=e.data?.json()||{}}catch{}
  e.waitUntil(self.registration.showNotification(data.test?'택시 알림 테스트':'신규 택시 예약 요청',{body:data.test?'이 기기에서 예약 알림을 받을 수 있습니다.':'안전한 곳에 정차한 후 예약 내용을 확인하세요.',icon:'icon-192.png',badge:'icon-192.png',tag:data.id?'taxi-'+data.id:'taxi-test'}));
});
self.addEventListener('notificationclick',e=>{e.notification.close();const url=new URL('./?driver=1',self.registration.scope).href;e.waitUntil((async()=>{const clients=await self.clients.matchAll({type:'window',includeUncontrolled:true});for(const c of clients){if(c.url.startsWith(self.registration.scope)){await c.navigate(url);return c.focus()}}return self.clients.openWindow(url)})())});
