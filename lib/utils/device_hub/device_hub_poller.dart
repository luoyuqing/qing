import 'dart:async';
import 'dart:math';

import 'package:fluffychat/utils/device_hub/device_data_bridge.dart';
import 'package:fluffychat/utils/device_hub/device_hub_client.dart';
import 'package:flutter/widgets.dart';

/// Qing · 按需取数应答器
///
/// 架构：**AI 需要数据时才向手机要**（不是手机主动上传）。
/// 手机长轮询 `/device/poll`，收到命令后现场读取并回传。
/// 读完的数据由 hub 决定是否缓存，手机会话里不做任何主动上报。
class DeviceHubPoller {
  static bool _running = false;
  static bool _started = false;

  /// 三档节奏。手机端不再做连续空转退避，改为按「是否前台 / 是否早晚报窗口」
  /// 直接给固定节奏，避免后台白跑。
  ///
  /// 服务端 `/device/poll` 的挂起上限是 130 秒（Cloudflare 未在 100 秒处掐断，
  /// 实测 121.5 秒仍返回 200），所以后台 15 分钟一轮不能靠一次长挂起实现，
  /// 只能用「挂起 120 秒 + 本地 sleep 补足」。
  static const int _waitForeground = 45;
  static const int _waitBriefingWindow = 30;
  static const int _waitBackground = 120;

  /// 后台目标周期：15 分钟。AI 取数最慢等这么久（用户已确认可接受）。
  static const Duration _backgroundPeriod = Duration(minutes: 15);

  /// 早晚报窗口（与 cron 对齐）：
  /// 早间简报 07:00、夜间字幕报告 07:10、晚间简报 20:00。
  static const List<(int, int, int, int)> _briefingWindows = [
    (6, 45, 7, 30),
    (19, 45, 20, 30),
  ];

  static void start() {
    if (_started) return;
    _started = true;
    unawaited(_loop());
  }

  static Future<void> _loop() async {
    if (_running) return;
    _running = true;
    while (true) {
      try {
        if (!await DeviceHubClient.isPaired()) {
          await Future<void>.delayed(const Duration(seconds: 15));
          continue;
        }
        final plan = _plan();
        final cmd =
            await DeviceHubClient.pollDevice(waitSeconds: plan.wait);
        if (cmd != null) {
          await _handle(cmd);
          // 有命令说明用户/定时任务正在要数据，立刻回到下一轮
          continue;
        }
        if (plan.gap > Duration.zero) {
          await Future<void>.delayed(plan.gap);
        }
      } catch (_) {
        // 网络抖动 / hub 重启：退避后继续
        await Future<void>.delayed(Duration(seconds: 3 + Random().nextInt(5)));
      }
    }
  }

  /// 当前节奏：前台 45 秒、早晚报窗口 30 秒、其余后台 15 分钟一轮
  static ({int wait, Duration gap}) _plan() {
    if (_isForeground) {
      return (wait: _waitForeground, gap: Duration.zero);
    }
    if (_inBriefingWindow(DateTime.now())) {
      return (wait: _waitBriefingWindow, gap: Duration.zero);
    }
    return (
      wait: _waitBackground,
      gap: _backgroundPeriod - const Duration(seconds: _waitBackground),
    );
  }

  /// headless（无界面）引擎拿不到 resumed，视作后台更安全
  static bool get _isForeground {
    try {
      return WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.resumed;
    } catch (_) {
      return false;
    }
  }

  static bool _inBriefingWindow(DateTime now) {
    final minutes = now.hour * 60 + now.minute;
    for (final (startH, startM, endH, endM) in _briefingWindows) {
      if (minutes >= startH * 60 + startM && minutes < endH * 60 + endM) {
        return true;
      }
    }
    return false;
  }

  static Future<void> _handle(Map<String, dynamic> cmd) async {
    final id = '${cmd['id'] ?? ''}';
    final kind = '${cmd['kind'] ?? ''}';
    final params = (cmd['params'] as Map?) ?? const {};
    if (id.isEmpty) return;
    try {
      switch (kind) {
        case 'notifications':
          final items = await DeviceDataBridge.notifications(
            limit: (params['limit'] as num?)?.toInt() ?? 50,
          );
          await DeviceHubClient.respondDevice(id,
              ok: true, data: {'items': items.map((e) => e.toJson()).toList()});
          break;
        case 'calendar':
          final now = DateTime.now();
          final items = await DeviceDataBridge.calendar(
            fromMs: (params['fromMs'] as num?)?.toInt() ??
                now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
            toMs: (params['toMs'] as num?)?.toInt() ??
                now.add(const Duration(days: 30)).millisecondsSinceEpoch,
          );
          await DeviceHubClient.respondDevice(id, ok: true, data: {'items': items});
          break;
        case 'contacts':
          final items = await DeviceDataBridge.contacts(
            limit: (params['limit'] as num?)?.toInt() ?? 500,
          );
          await DeviceHubClient.respondDevice(id, ok: true, data: {'items': items});
          break;
        case 'sms':
          // Qing v1.9.0：短信现场读取（只读）
          final items = await DeviceDataBridge.sms(
            limit: (params['limit'] as num?)?.toInt() ?? 50,
            query: '${params['query'] ?? ''}',
          );
          await DeviceHubClient.respondDevice(
            id,
            ok: true,
            data: {'items': items.map((e) => e.toJson()).toList()},
          );
          break;
        case 'usage':
          final now = DateTime.now();
          final dayStart = DateTime(now.year, now.month, now.day);
          final items = await DeviceDataBridge.usage(
            fromMs: (params['fromMs'] as num?)?.toInt() ?? dayStart.millisecondsSinceEpoch,
            toMs: (params['toMs'] as num?)?.toInt() ?? now.millisecondsSinceEpoch,
          );
          await DeviceHubClient.respondDevice(id, ok: true, data: {'items': items});
          break;
        case 'location':
          final loc = await DeviceDataBridge.location();
          if (loc['error'] != null) {
            await DeviceHubClient.respondDevice(id, ok: false, error: '${loc['error']}');
          } else {
            await DeviceHubClient.respondDevice(id, ok: true, data: loc);
          }
          break;
        case 'files':
          final items = await DeviceDataBridge.files(
            limit: (params['limit'] as num?)?.toInt() ?? 30,
            query: '${params['query'] ?? ''}',
          );
          await DeviceHubClient.respondDevice(id, ok: true, data: {'items': items});
          break;
        default:
          await DeviceHubClient.respondDevice(id, ok: false, error: '不支持的类型 $kind');
      }
    } catch (e) {
      await DeviceHubClient.respondDevice(id, ok: false, error: '$e');
    }
  }
}
