# Prova do bloco 3 (apoio-estafeta) pelo /prova do servidor do PC: 3 casos, nada e enviado ao estafeta.
# Uso: powershell -File testar_apoio.ps1 -Numero 351910425267 -AudioPedido C:\...\q1.ogg -AudioConta C:\...\q3.ogg
param([string]$Numero = "351910425267", [string]$AudioPedido = "", [string]$AudioConta = "")
$ErrorActionPreference = "Stop"
$base = "http://127.0.0.1:8790"
function Prova($corpo) {
  $json = $corpo | ConvertTo-Json -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $r = Invoke-RestMethod -Uri "$base/prova" -Method Post -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec 300
  return $r
}
Write-Output "=== caso 1: audio a perguntar pelo pedido"
if ($AudioPedido) { $r1 = Prova @{ numero = $Numero; audio_path = $AudioPedido; msg_id = "prova-apoio-1" }; Write-Output ($r1 | ConvertTo-Json -Depth 4 -Compress).Substring(0, [Math]::Min(1500, ($r1 | ConvertTo-Json -Depth 4 -Compress).Length)) }
Write-Output "=== caso 2: texto a perguntar pelos ganhos"
$r2 = Prova @{ numero = $Numero; msg = "Fala mano, quanto que eu ganhei essa semana? e hoje?"; msg_id = "prova-apoio-2" }
Write-Output ($r2 | ConvertTo-Json -Depth 4 -Compress).Substring(0, [Math]::Min(1500, ($r2 | ConvertTo-Json -Depth 4 -Compress).Length))
Write-Output "=== caso 3: audio a perguntar o que falta na conta"
if ($AudioConta) { $r3 = Prova @{ numero = $Numero; audio_path = $AudioConta; msg_id = "prova-apoio-3" }; Write-Output ($r3 | ConvertTo-Json -Depth 4 -Compress).Substring(0, [Math]::Min(1500, ($r3 | ConvertTo-Json -Depth 4 -Compress).Length)) }
