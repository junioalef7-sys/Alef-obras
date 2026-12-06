<#
  OBRIX HML — Extração somente leitura dos objetos remotos exclusivos de xavwkfgrnowmusbkbiea.
  NUNCA apontar para o projeto oficial gnvclctqnwxnjxydzhwc.
  Requer autenticação prévia via `supabase login` ou `SUPABASE_ACCESS_TOKEN`.
#>
$ErrorActionPreference = 'Stop'
$HmlRef = 'xavwkfgrnowmusbkbiea'
$OutDir = Join-Path $PSScriptRoot '..\supabase\remoto-capturado'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Write-Host "1/2 Baixando Edge Functions exclusivas do Bloco 2 em $HmlRef..."
foreach ($fn in @('obrix-hml-devolucao-pix','obrix-hml-diagnostico-devolucao','obrix-hml-executar-devolucao-mensal')) {
  Write-Host " -> $fn"
  supabase functions download $fn --project-ref $HmlRef
}

Write-Host "2/2 Exportando DDL/RLS/RPCs do schema obrix_admin_hml e public.obrix_solicitacoes_assinatura..."
supabase db dump --project-ref $HmlRef --schema obrix_admin_hml --file (Join-Path $OutDir 'schema_obrix_admin_hml.sql')
Write-Host "Concluído em $OutDir (verifique e mova para versionamento após revisão sem credenciais)."
