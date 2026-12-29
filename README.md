# NSURLSessionRecovery

**0.0.5 · iOS 9.3.5 · ARMv7 · MobileSubstrate**

Helps recover from app launch hangs, stalled network sessions and a SpringBoard crash after respring on jailbroken devices.

[Download .deb](https://github.com/Hedge-funds/NSURLSessionRecovery/releases/tag/v0.0.5) · [Add the Cydia source / Добавить источник Cydia](https://hedge-funds.github.io/repo/)

## What's new in 0.0.5

- **Fixed missed CoreTelephony checks after launch hangs (`0x8badf00d`).** On iOS 9.3.5, `BKSApplicationStateMonitor` can report `ForegroundRunning` (`state == 8`) while an app is still stuck on its splash screen during `scene-create`. This used to clear the launch timer. The tweak now preserves the timestamp and checks elapsed time independently when the app terminates. If it exits within 12–45 seconds of launch, the tweak can request a check from `nsr-cc-watchdog`. If CoreTelephony fails to respond within 8 seconds, the helper attempts to restart `CommCenterClassic`.
- **Faster protection after respring.** Launch tracking now starts after 15 seconds instead of 60.

## Что нового в 0.0.5

- **Исправлены пропуски проверки CoreTelephony после зависания при запуске (`0x8badf00d`).** На iOS 9.3.5 `BKSApplicationStateMonitor` может сообщить `ForegroundRunning` (`state == 8`), пока приложение ещё висит на заставке во время `scene-create`. Раньше это сбрасывало таймер. Теперь твик сохраняет время запуска и при завершении приложения отдельно проверяет, сколько времени прошло. Если приложение завершилось через 12–45 секунд после запуска, твик может вызвать `nsr-cc-watchdog`. Если CoreTelephony не отвечает за 8 секунд, помощник пытается перезапустить `CommCenterClassic`.
- **Быстрее включается после респринга.** Отслеживание запусков начинается через 15 секунд вместо 60.

Помощник завершает работу после проверки. В простое его процесс не запущен. Наблюдатель в SpringBoard остаётся активным. При перезапуске служб возможны краткие перебои с загрузками или сотовой связью.

---

## English

### What it does
On legacy iOS 9.3.5 devices, the system daemon `/usr/libexec/nsurlsessiond` can bloat in memory and get stuck in a suspended state, causing third-party apps to hang on the splash screen until killed by the watchdog.

**NSURLSessionRecovery** hooks `SpringBoard` (`BKSApplicationStateMonitor`) and:
- Tracks third-party apps (ignoring `com.apple.*`) that were opened in the foreground.
- Sends `SIGKILL` to `nsurlsessiond` when such an app closes or crashes (with a 15-second cooldown), letting `launchd` spawn a fresh instance with a new PID on demand.
- Limits requests for CoreTelephony checks to one per minute.

### Controls & Logs
- **Log file:** `/var/tmp/nsurlsession-recovery.log` (auto-truncated at 64 KB)
- **Temporarily disable:** `touch /var/tmp/nsurlsession-recovery.disable`
- **Re-enable:** `rm -f /var/tmp/nsurlsession-recovery.disable`

---

## Русский

### Зачем нужен твик
На iOS 9.3.5 системный демон `/usr/libexec/nsurlsessiond` со временем раздувается в памяти и может зависнуть в состоянии `suspended`. Из-за этого сторонние приложения зависают на заставке на ~20 секунд и вылетают по watchdog (`0x8badf00d`).

**NSURLSessionRecovery** работает внутри `SpringBoard` (`BKSApplicationStateMonitor`) и:
- Отслеживает сторонние приложения (кроме системных `com.apple.*`), для которых система сообщила о выходе на передний план.
- При закрытии или краше такого приложения завершает текущий процесс `nsurlsessiond` (с паузой 15 секунд), чтобы `launchd` поднял свежий экземпляр с новым PID.
- Запрашивает проверку CoreTelephony не чаще раза в минуту.

### Управление и логи
- **Лог:** `/var/tmp/nsurlsession-recovery.log` (автоматически очищается при превышении 64 КБ)
- **Временно отключить:** `touch /var/tmp/nsurlsession-recovery.disable`
- **Включить обратно:** `rm -f /var/tmp/nsurlsession-recovery.disable`
