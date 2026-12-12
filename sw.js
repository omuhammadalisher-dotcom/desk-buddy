// Offline cache + cross-origin isolation headers (lets the voice model use several CPU cores).
const C='buddy-v28',F=['./','index.html','manifest.webmanifest','icon.png','tts-worker.js'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F)));self.skipWaiting()});
self.addEventListener('activate',e=>e.waitUntil(clients.claim()));
function isolate(r){
  if(!r||r.status===0)return r;
  const h=new Headers(r.headers);
  h.set('Cross-Origin-Embedder-Policy','credentialless');
  h.set('Cross-Origin-Opener-Policy','same-origin');
  return new Response(r.body,{status:r.status,statusText:r.statusText,headers:h});
}
self.addEventListener('fetch',e=>{
  const u=new URL(e.request.url);
  if(u.origin!==location.origin)return;
  e.respondWith(fetch(e.request,{cache:'no-cache'}).then(r=>{const c=r.clone();caches.open(C).then(x=>x.put(e.request,c));return isolate(r)}).catch(()=>caches.match(e.request).then(isolate)));
});
