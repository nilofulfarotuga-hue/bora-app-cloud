package pt.boraapp.bora

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    companion object {
        // Sessão 2026-05-24 (exec2 FIX A) — canal v3 com som EXPLÍCITO bora_alert.
        // O canal v2 nasceu sem setSound() → Android trancou-o com som default.
        // Para escapar à armadilha (channel sound é imutável após criação),
        // criamos um ID NOVO com setSound() correcto.
        const val CHANNEL_ORDERS_V3 = "bora_orders_urgent_v3"
        // 10/10/2026 — canal v4 das OFERTAS a tocar pelo volume do ALARME.
        // O v3 toca pelo volume da campainha (USAGE_NOTIFICATION_RINGTONE): com o
        // telemóvel em Vibrar ou em modo noite só vibra (Favor d383a09e, 09/10,
        // e reserva TVDE 6f89ef6a, 10/10, no Samsung A36 do Danilo). O áudio de
        // um canal não muda depois de criado — daí um id novo.
        const val CHANNEL_OFFERS_ALARM_V4 = "bora_offers_alarm_v4"
        // 05/12/2026 — SONS DO BORA: cada tipo de aviso com o seu som. O som de
        // um canal não muda depois de criado, por isso 8 canais NOVOS
        // (`bora_<som>_v1`), um por ficheiro em res/raw. Gémeos: o enum SomBora
        // (lib/services/incoming_job_alert.dart) e supabase/functions/_shared/sons.ts.
        // O v3 e o v4 ficam: o TVDE (fechado) continua a tocar neles.
        const val CHANNEL_CHAMADA = "bora_chamada_v1"
        const val CHANNEL_CHAMADA_PARCEIRO = "bora_chamada_parceiro_v1"
        const val CHANNEL_CANCELADO = "bora_cancelado_v1"
        const val CHANNEL_MENSAGEM = "bora_mensagem_v1"
        const val CHANNEL_PRONTO = "bora_pronto_v1"
        const val CHANNEL_GORJETA = "bora_gorjeta_v1"
        const val CHANNEL_AVISO = "bora_aviso_v1"
        const val CHANNEL_JA_ESTA = "bora_ja_esta_v1"
        const val NATIVE_BRIDGE = "pt.boraapp.bora/native"
        // 05/12/2026 (nota-90, B3) — teto do rasto que o sistema guardou para
        // um ANR ou crash nativo. O Dart ainda o reduz a 6000 caracteres.
        const val MAX_BYTES_RASTO = 24 * 1024
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        registerReservationsChannel()
        deleteLegacyOrderChannels()
        createDriverOfferChannelV3()
        createOffersAlarmChannelV4()
        createBoraSoundChannels()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Exec6.16 (2026-05-25) — MethodChannel limpa, sem isDeviceLocked
        // (gate já não usa) nem KeyguardManager bridge (substituído pelo
        // heartbeat bora_main_alive_ts no main isolate).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_BRIDGE)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveTaskToBack" -> {
                        // CAMADA 2 (Stuart pattern) — back button intercept.
                        // Manda app para background sem destruir MainActivity →
                        // main isolate + WebSocket sobrevivem → realtime continua.
                        try {
                            moveTaskToBack(true)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "bringToForeground" -> {
                        // Usado pelo overlay flow quando precisa de main isolate
                        // event loop activo (ex: rehydrate após fullScreenIntent).
                        try {
                            val intent = packageManager.getLaunchIntentForPackage(packageName)
                            intent?.addFlags(
                                android.content.Intent.FLAG_ACTIVITY_NEW_TASK or
                                android.content.Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                                android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP
                            )
                            if (intent != null) startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getUnreportedExitInfo" -> {
                        // 03/12/2026 (app-leve-sem-fechar, Bloco 1): porque é que a
                        // app fechou da última vez. Quem mata por falta de memória é
                        // o sistema, sem erro do Dart — só o ApplicationExitInfo sabe.
                        try {
                            result.success(unreportedExitInfo())
                        } catch (e: Exception) {
                            result.success(hashMapOf("supported" to false, "error" to (e.message ?: "")))
                        }
                    }
                    "getDeviceDiagnostics" -> {
                        // [F] 2026-06-30 — contexto para debug_crash_logs sem
                        // dependências novas (package_info_plus/device_info_plus
                        // arriscariam o build de release no CI). android.os.Build
                        // e getPackageInfo são core do SDK.
                        try {
                            val pInfo = packageManager.getPackageInfo(packageName, 0)
                            val versionName = pInfo.versionName ?: ""
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode.toString()
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode.toString()
                            }
                            // 03/12/2026 (app-leve-sem-fechar, Bloco 4): RAM total, para
                            // a app baixar a memória das fotos nos telemóveis fracos.
                            val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                            val mem = android.app.ActivityManager.MemoryInfo()
                            am.getMemoryInfo(mem)
                            val map = hashMapOf(
                                "app_version" to "$versionName+$versionCode",
                                "device_model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                                "android_version" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                                "ram_total_mb" to (mem.totalMem / (1024 * 1024)).toString(),
                                "low_ram_device" to am.isLowRamDevice.toString(),
                            )
                            result.success(map)
                        } catch (e: Exception) {
                            result.error("DIAG", e.message, null)
                        }
                    }
                    "canUseFullScreenIntent" -> {
                        // Sessão 2026-06-11 — Android 14+ trata USE_FULL_SCREEN_INTENT
                        // como "special app access": a Play Store revoga-a na instalação
                        // para apps que não são de chamadas/alarmes. Sem ela, o
                        // fullScreenIntent é ignorado em silêncio (notif normal, ecrã
                        // não acorda com telemóvel bloqueado). Em Android <14 é
                        // concedida via manifest.
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                                result.success(nm.canUseFullScreenIntent())
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.error("FSI_CHECK", e.message, null)
                        }
                    }
                    "estadoDoToque" -> {
                        // 10/10/2026 — o que pode calar uma oferta: volume do
                        // alarme a zero, notificações desligadas, canal v4 mudado
                        // pela pessoa, sem acesso ao "Não incomodar".
                        try {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                            // 05/12/2026 — as ofertas tocam agora em dois canais
                            // (o da chamada e o v4 do TVDE): mostra-se o mais fraco.
                            val canal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                canalDeOfertasMaisFraco(nm)
                            } else null
                            val map = hashMapOf<String, Any?>(
                                "volumeAlarme" to am.getStreamVolume(android.media.AudioManager.STREAM_ALARM),
                                "volumeAlarmeMax" to am.getStreamMaxVolume(android.media.AudioManager.STREAM_ALARM),
                                "modoCampainha" to when (am.ringerMode) {
                                    android.media.AudioManager.RINGER_MODE_SILENT -> "silencio"
                                    android.media.AudioManager.RINGER_MODE_VIBRATE -> "vibrar"
                                    else -> "som"
                                },
                                "notificacoesLigadas" to nm.areNotificationsEnabled(),
                                "acessoNaoIncomodar" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                    nm.isNotificationPolicyAccessGranted),
                                "canalImportancia" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) canal?.importance else null),
                                "canalComSom" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) canal?.sound != null else true),
                                "canalUsoAlarme" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                                    canal?.audioAttributes?.usage == AudioAttributes.USAGE_ALARM else true),
                            )
                            result.success(map)
                        } catch (e: Exception) {
                            result.error("TOQUE", e.message, null)
                        }
                    }
                    "abrirAcessoNaoIncomodar" -> {
                        try {
                            val intent = android.content.Intent(android.provider.Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                            intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "abrirDefinicoesSom" -> {
                        try {
                            val intent = android.content.Intent(android.provider.Settings.ACTION_SOUND_SETTINGS)
                            intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "abrirCanalOfertas" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                android.content.Intent(android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                                    putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                                    putExtra(android.provider.Settings.EXTRA_CHANNEL_ID,
                                        canalDeOfertasMaisFraco(nm)?.id ?: CHANNEL_CHAMADA)
                                }
                            } else {
                                android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName"))
                            }
                            intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// 10/10/2026 — canal das OFERTAS (entregas, Favores, TVDE, reservas,
    /// limpeza, lavagem, parceiros): som bora_alert pelo fluxo do ALARME. Toca
    /// com o telemóvel em Vibrar e passa o "Não incomodar" que deixa passar
    /// alarmes (é o de origem). O ciclo vem do FLAG_INSISTENT da notificação.
    private fun createOffersAlarmChannelV4() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val soundUri = Uri.parse("android.resource://$packageName/raw/bora_alert")
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(
            CHANNEL_OFFERS_ALARM_V4,
            "Bora — Ofertas de trabalho (alarme)",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Toca como um alarme até aceitares, recusares ou a oferta acabar."
            setSound(soundUri, audioAttrs)
            enableVibration(true)
            vibrationPattern = longArrayOf(0L, 800L, 300L, 800L, 300L, 800L)
            enableLights(true)
            setShowBadge(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setBypassDnd(true)
        }
        manager.createNotificationChannel(channel)
    }

    /// 05/12/2026 — dos dois canais onde uma oferta toca (chamada nova e v4 do
    /// TVDE), o que a pessoa deixou mais fraco: sem som ou com menos importância.
    private fun canalDeOfertasMaisFraco(nm: NotificationManager): NotificationChannel? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val canais = listOf(CHANNEL_CHAMADA, CHANNEL_OFFERS_ALARM_V4)
            .mapNotNull { nm.getNotificationChannel(it) }
        return canais.minWithOrNull(
            compareBy<NotificationChannel>({ if (it.sound == null) 0 else 1 }, { it.importance })
        )
    }

    /// 05/12/2026 — os 8 canais dos SONS DO BORA. As duas chamadas são iguais
    /// ao canal v4 das ofertas (fluxo do ALARME, passam o "Não incomodar",
    /// vibração, visíveis no ecrã bloqueado; o ciclo vem do FLAG_INSISTENT da
    /// notificação). Os outros seis são avisos normais, de importância alta.
    private fun createBoraSoundChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        createChamadaChannel(manager, CHANNEL_CHAMADA, "bora_chamada",
            "Bora — Chamadas de trabalho",
            "Entregas, Favores e serviços a chegar. Toca como um alarme até responderes.")
        createChamadaChannel(manager, CHANNEL_CHAMADA_PARCEIRO, "bora_chamada_parceiro",
            "Bora — Pedidos novos da loja",
            "Pedidos, reservas e marcações novas. Toca como um alarme até abrires.")
        createAvisoChannel(manager, CHANNEL_CANCELADO, "bora_cancelado",
            "Bora — Cancelamentos", "Pedidos, ofertas e marcações cancelados ou retirados.")
        createAvisoChannel(manager, CHANNEL_MENSAGEM, "bora_mensagem",
            "Bora — Mensagens", "Mensagens do chat e da equipa Bora.")
        createAvisoChannel(manager, CHANNEL_PRONTO, "bora_pronto",
            "Bora — Pedido pronto", "Pedido pronto na loja e estafeta a chegar.")
        createAvisoChannel(manager, CHANNEL_GORJETA, "bora_gorjeta",
            "Bora — Gorjetas e pagamentos", "Gorjetas recebidas e pagamentos da semana.")
        createAvisoChannel(manager, CHANNEL_AVISO, "bora_aviso",
            "Bora — Avisos", "Estado dos pedidos, lembretes e novidades.")
        createAvisoChannel(manager, CHANNEL_JA_ESTA, "bora_ja_esta",
            "Bora — Pedido entregue", "O teu pedido chegou.")
    }

    private fun createChamadaChannel(
        manager: NotificationManager, id: String, som: String, nome: String, descricao: String,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(id, nome, NotificationManager.IMPORTANCE_HIGH).apply {
            description = descricao
            setSound(Uri.parse("android.resource://$packageName/raw/$som"), audioAttrs)
            enableVibration(true)
            vibrationPattern = longArrayOf(0L, 800L, 300L, 800L, 300L, 800L)
            enableLights(true)
            setShowBadge(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setBypassDnd(true)
        }
        manager.createNotificationChannel(channel)
    }

    private fun createAvisoChannel(
        manager: NotificationManager, id: String, som: String, nome: String, descricao: String,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(id, nome, NotificationManager.IMPORTANCE_HIGH).apply {
            description = descricao
            setSound(Uri.parse("android.resource://$packageName/raw/$som"), audioAttrs)
            enableVibration(true)
            enableLights(true)
            setShowBadge(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    private fun registerReservationsChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            "bora_reservations",
            "Reservas",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Notificações de novas reservas para o parceiro."
            enableVibration(true)
            vibrationPattern = longArrayOf(0L, 500L, 200L, 500L)
            enableLights(true)
            setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
    }

    /// Apaga canais antigos (v1, v2) — limpa o ecrã Definições→App→Notif.
    /// Idempotente: deleteNotificationChannel é no-op se o canal não existe.
    private fun deleteLegacyOrderChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try { manager.deleteNotificationChannel("bora_orders_urgent") } catch (_: Exception) {}
        try { manager.deleteNotificationChannel("bora_orders_urgent_v2") } catch (_: Exception) {}
    }

    /// Canal v3 com som EXPLÍCITO bora_alert (raw resource) e
    /// AudioAttributes USAGE_NOTIFICATION_RINGTONE — tom de chamada estilo
    /// Uber/Glovo. CONTENT_TYPE_SONIFICATION + bypass DND reforça que toca
    /// alto, mesmo em perfis silenciosos. Edge Fn notify-driver usa este id.
    private fun createDriverOfferChannelV3() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val soundUri = Uri.parse("android.resource://$packageName/raw/bora_alert")
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(
            CHANNEL_ORDERS_V3,
            "Bora — Novos pedidos",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Som contínuo + vibração para novos pedidos urgentes."
            setSound(soundUri, audioAttrs)
            enableVibration(true)
            vibrationPattern = longArrayOf(0L, 500L, 200L, 500L, 200L, 500L)
            enableLights(true)
            setShowBadge(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setBypassDnd(true)
        }
        manager.createNotificationChannel(channel)
    }

    /// 03/12/2026 (app-leve-sem-fechar, Bloco 1). Saídas anormais do processo
    /// principal que ainda não foram contadas ao Dart (cada uma só uma vez:
    /// guarda-se o carimbo da mais recente já entregue). Android < 11 não tem
    /// esta lista → supported=false e o Dart usa a marca "app à frente".
    ///
    /// 05/12/2026 (nota-90, B3): cada saída leva também o rasto, quando o
    /// sistema o guardou (só ANR e crash nativo), e a resposta traz as
    /// exceções Java/Kotlin que a BoraApplication guardou ("crashes_java",
    /// texto JSON; o Dart cola cada uma à saída da mesma hora).
    private fun unreportedExitInfo(): HashMap<String, Any> {
        val prefs = getSharedPreferences(BoraApplication.PREFS_SAIDA, Context.MODE_PRIVATE)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            // achado-13 (05/12/2026): Android 7 a 10 não tem a lista de saídas,
            // mas a BoraApplication guarda as exceções em qualquer versão.
            return hashMapOf("supported" to false, "crashes_java" to entregarCrashesJava(prefs))
        }
        val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val ultimo = prefs.getLong("ultimo_carimbo", 0L)
        val saidas = am.getHistoricalProcessExitReasons(packageName, 0, 10)
        val lista = ArrayList<HashMap<String, Any>>()
        var maisRecente = ultimo
        for (s in saidas) {
            if (s.timestamp <= ultimo) continue
            if (s.timestamp > maisRecente) maisRecente = s.timestamp
            if (s.processName != packageName) continue
            val motivo = when (s.reason) {
                android.app.ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW_MEMORY"
                android.app.ApplicationExitInfo.REASON_CRASH -> "CRASH"
                android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE"
                android.app.ApplicationExitInfo.REASON_ANR -> "ANR"
                android.app.ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED"
                android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE_USAGE"
                android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INITIALIZATION_FAILURE"
                else -> null
            } ?: continue
            val linha: HashMap<String, Any> = hashMapOf(
                "reason" to motivo,
                "timestamp" to s.timestamp,
                "pss_kb" to s.pss,
                "rss_kb" to s.rss,
                "importance" to s.importance,
                "status" to s.status,
                "description" to (s.description ?: ""),
            )
            if (s.reason == android.app.ApplicationExitInfo.REASON_ANR ||
                s.reason == android.app.ApplicationExitInfo.REASON_CRASH_NATIVE) {
                val rasto = try {
                    lerAteAoTeto(s.traceInputStream, MAX_BYTES_RASTO)
                } catch (e: Exception) {
                    null
                }
                if (rasto != null && rasto.isNotEmpty()) linha["trace"] = rasto
            }
            lista.add(linha)
        }
        // Na primeira vez (ultimo = 0) também se entrega o histórico que o
        // sistema ainda guarda (no máximo 10): são os fechos de antes desta
        // versão, que é precisamente o que se quer perceber. Vão marcados.
        if (ultimo == 0L) for (s in lista) s["antes_desta_versao"] = true
        if (maisRecente != ultimo) prefs.edit().putLong("ultimo_carimbo", maisRecente).apply()
        return hashMapOf("supported" to true, "exits" to lista, "crashes_java" to entregarCrashesJava(prefs))
    }

    /// Exceções guardadas pela BoraApplication: entregam-se uma vez e limpam-se
    /// (o Dart guarda-as logo na sua fila e só as larga com o servidor a confirmar).
    private fun entregarCrashesJava(prefs: android.content.SharedPreferences): String {
        val crashesJava = prefs.getString(BoraApplication.CHAVE_CRASHES, "") ?: ""
        if (crashesJava.isNotEmpty()) prefs.edit().remove(BoraApplication.CHAVE_CRASHES).apply()
        return crashesJava
    }

    /// Lê no máximo [maxBytes] de [entrada] e fecha-a. null = sem rasto.
    private fun lerAteAoTeto(entrada: java.io.InputStream?, maxBytes: Int): ByteArray? {
        if (entrada == null) return null
        try {
            val saida = java.io.ByteArrayOutputStream()
            val bloco = ByteArray(4096)
            while (saida.size() < maxBytes) {
                val lidos = entrada.read(bloco, 0, minOf(bloco.size, maxBytes - saida.size()))
                if (lidos <= 0) break
                saida.write(bloco, 0, lidos)
            }
            return saida.toByteArray()
        } finally {
            try { entrada.close() } catch (_: Exception) {}
        }
    }
}
