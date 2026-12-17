# Prova da captura de notas de voz pela extensão (comando testar_audio) + transcrição local (/transcrever).
# Uso: powershell -NoProfile -File testar_audio.ps1 -Numero 351962727757 -N 2
param([string]$Numero = "351931992662", [int]$N = 1, [int]$EsperaS = 90)
$ErrorActionPreference = "Stop"
$base = "http://127.0.0.1:8790"
$pedido = @{ tipo = "testar_audio"; numero = $Numero; n = $N } | ConvertTo-Json
$r = Invoke-RestMethod -Uri "$base/comando" -Method Post -ContentType "application/json" -Body $pedido -TimeoutSec 15
$id = $r.id
Write-Output "comando $id pedido"
$fim = (Get-Date).AddSeconds($EsperaS)
do {
  Start-Sleep -Seconds 4
  $res = Invoke-RestMethod -Uri "$base/comando/$id" -TimeoutSec 15
} while ($res.pendente -and (Get-Date) -lt $fim)
if ($res.pendente) { Write-Output "sem resultado em $EsperaS s (a extensão não respondeu)"; exit 2 }
Write-Output ("ok=" + $res.ok + " versao=" + $res.versao + " total=" + $res.total + " erro=" + $res.erro)
Write-Output ("ganchos: " + ($res.ganchos | ConvertTo-Json -Compress))
foreach ($nota in $res.notas) {
  Write-Output ("nota " + $nota.id + " ts=" + $nota.ts + " tipo=" + $nota.tipo + " bytes=" + $nota.bytes + " mime=" + $nota.mime)
  if ($nota.audio_b64) {
    $t = Invoke-RestMethod -Uri "$base/transcrever" -Method Post -ContentType "application/json" -Body (@{ audio_b64 = $nota.audio_b64; mime = $nota.mime } | ConvertTo-Json) -TimeoutSec 180
    Write-Output ("  transcricao (" + $t.motor + "): " + $t.texto)
    if ($t.erros) { Write-Output ("  erros: " + ($t.erros -join " | ")) }
  }
}
