# NSURLSessionRecovery

**0.0.4 · iOS 9.3.5 · ARMv7 · MobileSubstrate**

Helps recover from app launch hangs, stalled network sessions and a SpringBoard crash after respring on jailbroken devices.

[Download .deb](https://github.com/Hedge-funds/NSURLSessionRecovery/releases/tag/v0.0.4) · [Add the Cydia source / Добавить источник Cydia](https://hedge-funds.github.io/repo/)

## What's new in 0.0.4

- **App launch recovery.** If an app terminates 12–45 seconds after starting without reaching the foreground, SpringBoard can ask launchd to run `nsr-cc-watchdog` via `QueueDirectories`. If the CoreTelephony probe times out after 8 seconds, the helper attempts to restart CommCenterClassic. This targets a possible cause of `0x8badf00d` launch failures and can help the next launch.
- **Respring stability.** Defers early `batteryStatusDidChange:` events while `SBMainWorkspace` initializes to prevent a SpringBoard crash that can lead to Safe Mode on iOS 9.3.5.
- **State tracking.** Processes `BKSApplicationStateMonitor` events on a dedicated serial dispatch queue.

The helper exits after each check and has no resident process while idle. The SpringBoard observer remains active. Restarting a service may briefly interrupt network transfers or cellular connectivity.

## Что нового в 0.0.4

- **Восстановление после зависания при запуске.** Если приложение завершилось через 12–45 секунд после запуска, так и не выйдя на передний план, SpringBoard может вызвать `nsr-cc-watchdog` через `QueueDirectories` в launchd. Если CoreTelephony не отвечает за 8 секунд, помощник пытается перезапустить CommCenterClassic. Это может помочь при следующем запуске после ошибки `0x8badf00d`.
- **Стабильность после респринга.** Твик откладывает раннюю обработку `batteryStatusDidChange:`, пока инициализируется `SBMainWorkspace`. Это помогает избежать сбоя SpringBoard с переходом в Safe Mode на iOS 9.3.5.
- **Отслеживание состояния приложений.** События `BKSApplicationStateMonitor` обрабатываются последовательно в отдельной очереди.

Помощник завершает работу после проверки. В простое его процесс не запущен. Наблюдатель в SpringBoard остаётся активным. При перезапуске служб возможны краткие перебои с загрузками или сотовой связью.

---

## English

### What it does
On legacy iOS 9.3.5 devices, the system daemon `/usr/libexec/nsurlsessiond` can bloat in memory and get stuck in a suspended state, causing third-party apps to hang on the splash screen until killed by the watchdog.

**NSURLSessionRecovery** hooks `SpringBoard` (`BKSApplicationStateMonitor`) and:
- Tracks third-party apps (ignoring `com.apple.*`) that were opened in the foreground.
- Sends `SIGKILL` to `nsurlsessiond` when such an app closes or crashes (with a 15-second cooldown), letting `launchd` spawn a fresh instance with a new PID on demand.
- Ignores background Jetsam terminations and adds zero background CPU overhead.

### Controls & Logs
- **Log file:** `/var/tmp/nsurlsession-recovery.log` (auto-truncated at 64 KB)
- **Temporarily disable:** `touch /var/tmp/nsurlsession-recovery.disable`
- **Re-enable:** `rm -f /var/tmp/nsurlsession-recovery.disable`

---

## Русский

### Зачем нужен твик
На iOS 9.3.5 системный демон `/usr/libexec/nsurlsessiond` со временем раздувается в памяти и может зависнуть в состоянии `suspended`. Из-за этого сторонние приложения зависают на заставке на ~20 секунд и вылетают по watchdog (`0x8badf00d`).

**NSURLSessionRecovery** работает внутри `SpringBoard` (`BKSApplicationStateMonitor`) и:
- Отслеживает сторонние приложения (кроме системных `com.apple.*`), которые реально открывались на экране.
- При закрытии или краше такого приложения завершает текущий процесс `nsurlsessiond` (с паузой 15 секунд), чтобы `launchd` поднял свежий экземпляр с новым PID.
- Игнорирует фоновые выгрузки и не нагружает систему.

### Управление и логи
- **Лог:** `/var/tmp/nsurlsession-recovery.log` (автоматически очищается при превышении 64 КБ)
- **Временно отключить:** `touch /var/tmp/nsurlsession-recovery.disable`
- **Включить обратно:** `rm -f /var/tmp/nsurlsession-recovery.disable`
