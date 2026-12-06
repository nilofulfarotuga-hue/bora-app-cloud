package pt.boraapp.bora

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/// 05/12/2026 (missão nota-90, bloco B3) — guardar a exceção que matou a app.
///
/// PORQUÊ: o Galaxy A36 de um estafeta teve 17 fechos com motivo CRASH em
/// processos sem ecrã (acordados por um aviso ou pelo serviço de pedidos). O
/// Android só guarda o rasto de um ANR ou de um crash nativo; de uma exceção
/// Java/Kotlin fica apenas a palavra "crash". Como esses processos não têm
/// Activity, o tratador tem de nascer aqui, na Application, que corre em
/// todos os arranques do processo.
///
/// O QUE FAZ: antes de o processo morrer, escreve a exceção (classe, mensagem,
/// rasto cortado, fio, idade do processo) nas preferências "bora_saida_app" e
/// entrega SEMPRE a exceção ao tratador que já lá estava (é ele que fecha o
/// processo e avisa o sistema). No arranque seguinte, a MainActivity devolve a
/// lista ao Dart (método "getUnreportedExitInfo", campo "crashes_java") e
/// limpa-a. Ver lib/services/saida_app_service.dart.
///
/// Nada aqui pode impedir a app de abrir: tudo dentro de try/catch.
class BoraApplication : android.app.Application() {

    companion object {
        const val PREFS_SAIDA = "bora_saida_app"
        const val CHAVE_CRASHES = "crashes_java"

        // Ficam as últimas MAX_CRASHES exceções, cada rasto até MAX_RASTO letras.
        private const val MAX_CRASHES = 8
        private const val MAX_RASTO = 3000
        private const val MAX_MENSAGEM = 500
    }

    override fun onCreate() {
        super.onCreate()
        try {
            val anterior = Thread.getDefaultUncaughtExceptionHandler()
            Thread.setDefaultUncaughtExceptionHandler { fio, erro ->
                try {
                    guardarCrash(fio, erro)
                } catch (_: Throwable) {
                    // Guardar o rasto nunca pode esconder o erro original.
                }
                if (anterior != null) {
                    anterior.uncaughtException(fio, erro)
                } else {
                    android.os.Process.killProcess(android.os.Process.myPid())
                }
            }
        } catch (_: Throwable) {
            // Sem tratador a app abre na mesma; só não traz o rasto.
        }
    }

    // commit() de propósito: o processo morre logo a seguir e o apply()
    // (assíncrono) podia não chegar ao disco.
    @SuppressLint("ApplySharedPref")
    private fun guardarCrash(fio: Thread, erro: Throwable) {
        val prefs = getSharedPreferences(PREFS_SAIDA, Context.MODE_PRIVATE)
        val antigos = try {
            JSONArray(prefs.getString(CHAVE_CRASHES, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }

        val novo = JSONObject()
        novo.put("ts", System.currentTimeMillis())
        novo.put("thread", fio.name)
        novo.put("exception", erro.javaClass.name)
        novo.put("message", (erro.message ?: "").take(MAX_MENSAGEM))
        novo.put("stack", android.util.Log.getStackTraceString(erro).take(MAX_RASTO))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            novo.put(
                "idade_processo_ms",
                android.os.SystemClock.elapsedRealtime() - android.os.Process.getStartElapsedRealtime()
            )
        }

        val lista = JSONArray()
        val primeiro = maxOf(0, antigos.length() - (MAX_CRASHES - 1))
        for (i in primeiro until antigos.length()) {
            lista.put(antigos.get(i))
        }
        lista.put(novo)
        prefs.edit().putString(CHAVE_CRASHES, lista.toString()).commit()
    }
}
