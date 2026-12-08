import {createHash,randomBytes} from 'node:crypto';
const fail=(message,status=409)=>{throw Object.assign(Error(message),{status});};
const flow=type=>({S:'Standard',A:'Standard',X:'Standard',H:'High Flow',E:'High Flow',U:'TPU High Flow',B:'E3D High Flow'})[String(type??'')[1]];
export function nozzleTopologyFingerprint(raw){
 const n=raw?.device?.nozzle;if(!n)return null;
 const items=Array.isArray(n.info)?n.info.map(({id,diameter,type,stat,wear,sn,nozzle_sn,fila_id,color_m})=>({id,diameter,type,stat,wear,sn,nozzle_sn,fila_id,color_m})).sort((a,b)=>Number(a.id)-Number(b.id)):null;
 // Arrival order and accumulated print-time counters are not hotend identity.
 return createHash('sha256').update(JSON.stringify({exist:n.exist,tar_id:n.tar_id,info:items})).digest('hex');
}
export function deviceNozzleCandidates(raw){
 const state=raw?.device?.nozzle,items=state?.info;
 if(!Array.isArray(items)||!Number.isSafeInteger(state.exist))fail('H2C-Düsenstatus ist unvollständig. Druckerstatus aktualisieren.');
 const result=[];
 for(const n of items){
  if(!Number.isInteger(n.id)||n.id<0||n.id>31||!((state.exist>>>n.id)&1)||!Number.isInteger(n.stat)||(n.stat&6)!==0)continue;
  const volume=flow(n.type);if(!volume||![0.2,0.4,0.6,0.8].includes(Number(n.diameter)))continue;
  const pos=n.id===0&&Number.isInteger(state.tar_id)?state.tar_id:n.id;
  if(pos<0||pos>31)continue;
  result.push({pos,nozzle_d:Number(n.diameter).toFixed(2),nozzle_v:volume,wear:Number.isInteger(n.wear)?n.wear:0,cate:String(n.fila_id??''),color:String(n.color_m??'')});
 }
 if(!result.length)fail('Keine betriebsbereite H2C-Düse gemeldet.');return result.sort((a,b)=>a.pos-b.pos);
}
// Bambu DevMappingNozzle V0/V1. This constructs only a read-only matching
// request, never a start, calibration, hotend-change or movement command.
export function nozzleMappingRequest(result,rows,slots,raw){
 const context=result?.nozzleContext;
 if(result?.machineModel!=='Bambu Lab H2C'||!result.requiresNozzleMapping)return null;
 if(!context||!Array.isArray(context.filaments)||!context.filaments.length||context.filaments.length>16)fail('Druckdatei enthält keine vollständigen H2C-Düsendaten. Neu slicen.');
 const candidates=deviceNozzleCandidates(raw);
 const expected=[];
 if(context.dynamic===true){
  const groups=new Map();
  for(const f of context.filaments){
   if(!Number.isInteger(f.group)||f.group<0||f.group>31||![1,2].includes(f.direction)||![0.2,0.4,0.6,0.8].includes(f.diameter)||!['Standard','High Flow'].includes(f.volume))fail('Unvollständige native H2C-Düsengruppe.');
   const g={id:f.group,ext:f.direction,dia:f.diameter,vol:f.volume};
   if(groups.has(f.group)&&JSON.stringify(groups.get(f.group))!==JSON.stringify(g))fail('Widersprüchliche native H2C-Düsengruppe.');
   groups.set(f.group,g);
  }
  for(const key of groups.keys())expected.push(key);
  return {body:{version:1,group_info:[...groups.values()]},expected,candidates};
 }
 if(!Array.isArray(context.sequence)||!context.sequence.length||context.sequence.length>100000||context.sequence.some(i=>!Number.isInteger(i)||i<0||i>15))fail('Native Filamentwechsel-Reihenfolge fehlt. Neu slicen.');
 const first=Array(Math.max(...context.sequence)+2).fill(-1);context.sequence.forEach((channel,index)=>{if(first[channel+1]===-1)first[channel+1]=index;});
 const ams=Array(33).fill(65535),filaments=[];
 for(const f of context.filaments){
  const row=rows.find(r=>String(r.id)===String(f.channel)),slot=slots.find(s=>s.id===row?.selectedSlotId);
  if(!Number.isInteger(f.channel)||f.channel<0||f.channel>15||!Number.isInteger(f.group)||f.group<0||f.group>31||![1,2].includes(f.direction)||![0.2,0.4,0.6,0.8].includes(f.diameter)||!['Standard','High Flow'].includes(f.volume)||!slot||!Number.isInteger(slot.amsId)||slot.amsId<0||slot.amsId>254||!Number.isInteger(slot.slotId)||slot.slotId<0||slot.slotId>3)fail('H2C: Filament, Düsengruppe oder AMS-Zuordnung unvollständig.');
  if(first[f.channel+1]===undefined||first[f.channel+1]<0)fail('Native Filamentreihenfolge und Düsengruppe widersprechen sich.');
  // Request fila_info/AMS use one-based IDs; the AP reply vector is zero-based
  // (DevMappingNozzle::ParseAutoNozzleMapping), confirmed on the real H2C.
  ams[f.channel+1]=(slot.amsId<<8)|slot.slotId;expected.push(f.channel);
  filaments.push({id:f.channel+1,direction:f.direction,group:f.group,nozzle_d:f.diameter.toFixed(2),nozzle_v:f.volume,cate:slot.filamentId,color:slot.color+'FF'});
 }
 return {body:{calibration:0,extrude_cali_manual_mode:1,filament_seq:first,ams_mapping:ams,fila_info:filaments,nozzle_info:candidates},expected,candidates};
}
export function parseNozzleMapping(reply,request){
 if(!reply||!['success','ok'].includes(reply.result)||Number(reply.errno??0)!==0||Number(reply.version??0)!==Number(request.body.version??0))fail('H2C konnte keine eindeutige Düsenbelegung bestätigen. Druckerstatus und Hotends prüfen.');
 const mapping=reply.mapping;
 if(!Array.isArray(mapping)||!mapping.length||mapping.length>64||mapping.some(v=>!Number.isInteger(v)||v< -1||v>65535))fail('Ungültige H2C-Düsenantwort.');
 const positions=new Set(request.candidates.map(n=>n.pos));
 if(request.expected.some(index=>!positions.has(mapping[index])))fail('H2C-Düsenantwort enthält nicht verfügbare Hotends.');
 return [...mapping];
}
export function createNozzleMappingRequests({send,timeoutMs=12000}){
 const pending=new Map();
 function accept(printerId,body){
  const reply=body?.print;if(reply?.command!=='get_auto_nozzle_mapping')return false;
  const key=printerId+':'+String(reply.sequence_id),entry=pending.get(key);if(!entry)return false;
  pending.delete(key);clearTimeout(entry.timer);try{entry.resolve(parseNozzleMapping(reply,entry.request));}catch(error){entry.reject(error);}return true;
 }
 async function request(printerId,spec){
  const sequence=String(BigInt('0x'+randomBytes(6).toString('hex'))),key=printerId+':'+sequence;
  return new Promise((resolve,reject)=>{
   const timer=setTimeout(()=>{pending.delete(key);reject(Object.assign(Error('Keine aktuelle H2C-Düsenantwort empfangen. Erneut prüfen.'),{status:504}));},timeoutMs);
   pending.set(key,{resolve,reject,timer,request:spec});
   Promise.resolve().then(()=>send(printerId,{print:{...spec.body,command:'get_auto_nozzle_mapping',sequence_id:sequence}})).catch(error=>{clearTimeout(timer);pending.delete(key);reject(error);});
  });
 }
 return {accept,request};
}
