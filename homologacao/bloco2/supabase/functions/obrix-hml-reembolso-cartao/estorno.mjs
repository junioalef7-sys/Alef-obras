export async function solicitarEstorno({reserva,pagamento,consultar,reservar,enviar}) {
  if(reserva.procedimento!=='estorno_cartao_efi' || !/^[1-9][0-9]*$/.test(reserva.cobranca_id) || !Number.isSafeInteger(reserva.centavos) || reserva.centavos<=0) return ['inelegivel',409]
  const d=await consultar(reserva.cobranca_id)
  const metodo=d?.payment?.method ?? d?.payment?.payment_method
  if(String(d?.charge_id)!==reserva.cobranca_id || d?.custom_id!=='obrix_hml_'+pagamento ||
     metodo!=='credit_card' || d?.status!=='paid' || d?.total!==reserva.centavos) return ['cobranca_sem_confirmacao_compativel',409]
  if(!await reservar()) return ['envio_ja_reservado_consultar_conciliacao',409]
  try {
    const ok=await enviar(reserva.cobranca_id,reserva.centavos)
    return ok ? ['em_processamento',202] : ['envio_requer_conciliacao',409]
  } catch { return ['envio_requer_conciliacao',503] }
}
