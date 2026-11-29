const assert=require('node:assert/strict');
const test=require('node:test');
const fs=require('node:fs');
const vm=require('node:vm');
const path=require('node:path');
const source=fs.readFileSync(path.resolve(__dirname,'../../../obrix-sync-geral-leve-20261108.js'),'utf8');
function sessao(admin){
 const eventos=[],timers=new Map();let n=0,leituras=0;
 const tela={classList:{contains:()=>false},contains:()=>false,querySelectorAll:()=>[]};
 const document={hidden:false,activeElement:null,getElementById:id=>['app','assinaturaMain'].includes(id)?tela:null,querySelector:()=>null,addEventListener(){}};
 const canal={on(_,f,cb){eventos.push({f,cb});return this},subscribe(){return this}};
 const window={__OBRIX_HML_PROJECT_REF:'xavwkfgrnowmusbkbiea',OBRIX_BACKEND:{profile:async()=>({empresa_id:'empresa1'}),init:async()=>({channel:()=>canal,rpc:async()=>({data:admin})})},OBRIX_ASSINATURA:{load:async()=>{leituras++}},addEventListener(){},dispatchEvent(){}};
 vm.runInNewContext(source,{window,document,navigator:{onLine:true},CustomEvent:class{},setInterval(){},setTimeout(fn){timers.set(++n,fn);return n},clearTimeout:id=>timers.delete(id),console});
 return {async iniciar(){await window.OBRIX_SYNC_GERAL.start()},eventos,async atualizar(){for(const fn of [...timers.values()])await fn();timers.clear();await Promise.resolve()},leituras:()=>leituras};
}
test('três sessões independentes atualizam a tela ativa por evento do pedido',async()=>{
 const sessoes=Array.from({length:3},()=>sessao(false));
 for(const s of sessoes){await s.iniciar();const e=s.eventos.find(e=>e.f.table==='obrix_solicitacoes_assinatura');assert.equal(e.f.filter,'empresa_id=eq.empresa1');e.cb({eventType:'UPDATE'});await s.atualizar();assert.equal(s.leituras(),1);}
});
test('painel administrativo assina a fila protegida por RLS',async()=>{const s=sessao(true);await s.iniciar();assert.equal(s.eventos.find(e=>e.f.table==='obrix_solicitacoes_assinatura').f.filter,undefined)});
