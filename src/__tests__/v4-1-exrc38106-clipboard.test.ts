import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {beginBroadcastCopy,legacyBroadcastCopy} from '../infrastructure/browser/broadcastClipboard';
const panel=readFileSync('src/components/ScheduleBroadcastPanel.tsx','utf8');
test('clipboard request starts synchronously and success waits for confirmation, not native share',async()=>{
 const calls:string[]=[];let resolve!:()=>void;let settled=false;
 const p=beginBroadcastCopy(()=>{calls.push('copy');return new Promise<void>(r=>resolve=r);},()=>{calls.push('legacy');return false;});
 void p.then(()=>{settled=true;});calls.push('share');
 assert.deepEqual(calls,['copy','share']);assert.equal(settled,false);resolve();assert.equal(await p,true);
});
test('asynchronous clipboard denial is reported as failure and not retried outside gesture',async()=>{
 let fallback=0;assert.equal(await beginBroadcastCopy(()=>Promise.reject(new Error('NotAllowedError')),()=>{fallback++;return true;}),false);assert.equal(fallback,0);
});
test('missing or synchronously throwing Clipboard API uses immediate legacy fallback',async()=>{
 const order:string[]=[];const p=beginBroadcastCopy(()=>{order.push('modern');throw new Error('not supported');},()=>{order.push('legacy');return true;});order.push('share');assert.deepEqual(order,['modern','legacy','share']);assert.equal(await p,true);
});
test('legacy denial or exception never masquerades as copied',async()=>{
 const write=()=>{throw new Error('unavailable');};assert.equal(await beginBroadcastCopy(write,()=>false),false);assert.equal(await beginBroadcastCopy(write,()=>{throw new Error('denied');}),false);
});
test('legacy browser copy uses exact caption and removes temporary field even on denial',()=>{
 const events:string[]=[];const caption='*BC*\n\nAssalamu’alaikum';
 const field={value:'',readOnly:false,style:{},setAttribute(){},focus(){events.push('focus');},select(){events.push('select');},setSelectionRange(a:number,b:number){assert.equal(a,0);assert.equal(b,caption.length);},remove(){events.push('remove');}};
 const doc={activeElement:{focus(){events.push('restore');}},createElement(){return field;},body:{appendChild(){events.push('append');}},execCommand(cmd:string){assert.equal(cmd,'copy');assert.equal(field.value,caption);assert.equal(field.readOnly,true);return false;}} as unknown as Document;
 assert.equal(legacyBroadcastCopy(caption,doc),false);assert.deepEqual(events,['append','focus','select','remove','restore']);
});
test('native PDF plus caption payload unchanged and automatic copy invoked in same click',()=>{
 const share=panel.slice(panel.indexOf(' const share=()=>'),panel.indexOf(' const copy=()=>'));
 assert.match(panel,/files:\[file\],text:caption/);assert.match(share,/if\(!validNow\(\)/);assert.match(share,/copyBackup\(\);[^\n]*\n\s*try\{void navigator.share\(shareData\)/);assert.doesNotMatch(share.replace(/\/\/[^\n]*/g,''),/\bawait\b/);
});
test('fallback preserves existing download and encoded WhatsApp caption with clipboard backup',()=>{
 const simple=panel.slice(panel.indexOf(' const shareSimple='),panel.indexOf(' if(simple){'));
 assert.match(simple,/if\(supported&&failedNativeKey!==key\)\{share\(\);return;\}/);assert.match(simple,/copyBackup\(\);\s*try\{\s*downloadParentFile\(file\)/);assert.match(simple,/encodeURIComponent\(caption\)/);
});
test('success status only follows fulfilled copy, stale result scoped to exact class/date/BC and manual recovery conditional',()=>{
 assert.match(panel,/copyScope=JSON.stringify\(\[key,chosen\?\.id,caption,revision\]\)/);assert.match(panel,/clipboardResult\?\.scope===copyScope/);assert.match(panel,/attempt===copyAttempt.current/);assert.match(panel,/phase:ok\?'copied':'failed'/);assert.match(panel,/copyPhase==='pending'\?/);assert.match(panel,/copyPhase==='copied'\?/);assert.match(panel,/Salin ulang BC/);assert.match(panel,/aria-label="Teks BC untuk disalin manual"[^>]*readOnly value=\{caption\}/);
});
