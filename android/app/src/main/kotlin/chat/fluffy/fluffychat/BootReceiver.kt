package chat.fluffy.fluffychat

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 开机 / 应用更新后自动把后台同步服务拉起来。
 * 国产 ROM 常用 QUICKBOOT_POWERON 代替标准 BOOT_COMPLETED。
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        Log.i(TAG, "Boot/update event: $action")
        if (!BackgroundSyncService.isEnabled(context)) {
            Log.i(TAG, "Background sync disabled, not starting after $action")
            return
        }
        // 开机/更新后不立刻拉起完整 Dart 引擎（会和系统启动高峰叠加），
        // 交给看门狗延迟 5 分钟统一启动；这期间的消息在下次同步时补齐。
        WatchdogReceiver.schedule(context, delayMs = BOOT_DELAY_MS)
    }

    companion object {
        private const val TAG = "QingliaoBgSync"
        private const val BOOT_DELAY_MS = 5 * 60 * 1000L
    }
}
