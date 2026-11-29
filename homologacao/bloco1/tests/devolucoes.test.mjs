import test from 'node:test'
import assert from 'node:assert/strict'
import {confirmedRefunds} from '../supabase/functions/_shared/recebimento.mjs'
const d = (id,valor,status='DEVOLVIDO') => ({id,valor,status})
for (const [label,entries,total] of [
 ['parcial',[d('a','0.10')],10],
 ['duas parciais',[d('a','0.10'),d('b','0.20')],30],
 ['integral',[d('a','0.10'),d('b','39.80')],3990],
 ['duplicada',[d('a','0.10'),d('a','0.10')],10],
 ['pendente e rejeitada',[d('a','1.00','EM_PROCESSAMENTO'),d('b','2.00','NAO_REALIZADO')],0]
]) test(label,()=>assert.equal(confirmedRefunds(entries,3990).total,total))
for(const [label,entries] of [
 ['sem ID',[d(undefined,'1.00')]],['ID conflitante',[d('a','1.00'),d('a','2.00')]],
 ['excede valor',[d('a','39.91')]],['fração de centavo',[d('a','0.001')]],['status desconhecido',[d('a','1.00','?')]]
]) test(label,()=>assert.throws(()=>confirmedRefunds(entries,3990)))
