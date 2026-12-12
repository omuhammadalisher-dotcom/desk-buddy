// Runs the free Kokoro voice model on the phone, off the main thread so the face stays smooth.
import { KokoroTTS } from 'https://cdn.jsdelivr.net/npm/kokoro-js@1.2.1/dist/kokoro.web.js';
let ttsP;
function load(){
  if(!ttsP){
    postMessage({type:'loading'});
    let lastPct=-1;
    ttsP=KokoroTTS.from_pretrained('onnx-community/Kokoro-82M-v1.0-ONNX',{
      dtype:'q8',device:'wasm',
      progress_callback:p=>{if(p.status==='progress'&&p.total>5e6){const pct=Math.floor(p.progress);if(pct!==lastPct){lastPct=pct;postMessage({type:'progress',pct})}}}
    }).then(t=>{postMessage({type:'ready'});return t});
    ttsP.catch(()=>{ttsP=null});
  }
  return ttsP;
}
let queue=Promise.resolve();
onmessage=e=>{queue=queue.then(()=>job(e.data))};
async function job(d){
  const {id,text,voice,speed}=d;
  try{
    const tts=await load();
    if(!text){postMessage({type:'done',id});return}
    // one sentence at a time, so the first one can start playing while the rest is made
    const parts=text.match(/[^.!?]+[.!?]*\s*/g)||[text];
    for(const part of parts){
      if(!part.trim())continue;
      const audio=await tts.generate(part.trim(),{voice,speed});
      const a=audio.audio;
      postMessage({type:'chunk',id,audio:a,sr:audio.sampling_rate},[a.buffer]);
    }
    postMessage({type:'done',id});
  }catch(err){postMessage({type:'error',id,error:String(err&&err.message||err)})}
};
