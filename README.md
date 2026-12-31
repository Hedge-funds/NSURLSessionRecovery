# NSURLSessionRecovery

**0.0.8 · iOS 9.3.5 · ARMv7 · MobileSubstrate**

Helps recover from app launch hangs, stalled network sessions and a SpringBoard crash after respring on jailbroken devices.

[Download .deb](https://github.com/Hedge-funds/NSURLSessionRecovery/releases/tag/v0.0.8) · [Add the Cydia source / Добавить источник Cydia](https://hedge-funds.github.io/repo/)

## What's new in 0.0.8

**Automatic keyboard recovery (pkd / PlugInKit).** On iOS 9.3.5, an unresponsive `pkd` can freeze the keyboard across apps and Spotlight. The tweak can restore it without a respring.

**No periodic polling.** When an app that ran in the foreground exits, SpringBoard checks keyboard extensions through `NSExtension`. This runs at most once every 60 seconds and only if `pkd` is already running.

**Two-stage verification.** If the first request times out after 4 seconds, SpringBoard passes the PID to `nsr-cc-watchdog`. The helper repeats the check and terminates the process only after a second 8-second timeout if the PID still matches. The two checks allow 12 seconds in total, with at least 60 seconds between restarts.

## Что нового в 0.0.8

**Автовосстановление клавиатуры (pkd / PlugInKit).** На iOS 9.3.5 зависание `pkd` может заблокировать клавиатуру во всех приложениях и Spotlight. Твик помогает восстановить её без респринга.

**Без постоянного опроса.** При завершении приложения, которое открывалось на переднем плане, SpringBoard проверяет клавиатурные расширения через `NSExtension`. Проверка выполняется не чаще раза в 60 секунд и только если `pkd` уже запущен.

**Двойная проверка.** Если запрос завис на 4 секунды, SpringBoard передаёт PID в `nsr-cc-watchdog`. Помощник повторяет проверку и завершает процесс только после второго тайм-аута в 8 секунд, если PID остался прежним. На обе проверки отводится 12 секунд. Пауза между перезапусками — минимум 60 секунд.

## What's new in 0.0.7

**Respring recovery for stalls at the Apple logo.** If SpringBoard has not returned from `applicationDidFinishLaunching:` 10 seconds after the tweak loads, a timer on a background queue wakes `nsr-cc-watchdog` even when the main thread is blocked.

The watchdog probes `CommCenter` / `CommCenterClassic` and `containermanagerd` in parallel. It terminates a process only if its check times out after 8 seconds and its PID has not changed. If both respond in time, the watchdog leaves them alone, avoiding unnecessary cellular drops. This can let SpringBoard finish launching without SSH or a reboot.

## Что нового в 0.0.7

**Защита от зависания на логотипе Apple при респринге.** Если через 10 секунд после загрузки твика SpringBoard ещё не завершил `applicationDidFinishLaunching:`, фоновый таймер в отдельной очереди будит `nsr-cc-watchdog`, даже когда главный поток заблокирован.

Watchdog параллельно проверяет `CommCenter` / `CommCenterClassic` и `containermanagerd`. Он завершает процесс, только если его проверка не уложилась в 8 секунд и PID не изменился. Если обе службы отвечают вовремя, watchdog не трогает их и не прерывает связь. Это может помочь SpringBoard завершить запуск без SSH и перезагрузки.

## What's new in 0.0.6

- **Added `containermanagerd` hang detection and recovery.** On iOS 9.3.5, apps such as YouTube, Instagram and Telegram can hang for about 20 seconds on launch (`0x8badf00d`) in `AdSupport`, `ManagedConfiguration` or `libsystem_containermanager.dylib` when `containermanagerd` stops responding. `nsr-cc-watchdog` now checks `CommCenterClassic` and `containermanagerd` in parallel within a shared 8-second timeout. It requests a restart only for the daemon whose check times out. Each daemon has its own 60-second restart cooldown.
- **Shortened the interval between checks.** The poke cooldown drops from 60 to 25 seconds and `ThrottleInterval` from 60 to 20 seconds. An ordinary app exit is now less likely to delay recovery from a subsequent launch hang.

## Что нового в 0.0.6

- **Добавлена проверка и восстановление `containermanagerd`.** На iOS 9.3.5 сторонние приложения (например, YouTube, Instagram и Telegram) могут зависать примерно на 20 секунд при запуске (`0x8badf00d`) в `AdSupport`, `ManagedConfiguration` или `libsystem_containermanager.dylib`, когда перестаёт отвечать системный демон `containermanagerd`. Теперь `nsr-cc-watchdog` параллельно проверяет `CommCenterClassic` и `containermanagerd`. На обе проверки отводится 8 секунд. Перезапуск запрашивается только для демона, проверка которого не завершилась вовремя. У каждого демона своя пауза в 60 секунд между перезапусками.
- **Сокращена пауза между проверками.** Пауза между запросами снижена с 60 до 25 секунд, а `ThrottleInterval` — с 60 до 20 секунд. Теперь обычное закрытие приложения реже мешает восстановлению, если вскоре после этого другое приложение зависает при запуске.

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
- Requests parallel CoreTelephony and AdSupport checks at most once every 25 seconds.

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
- Запрашивает параллельные проверки CoreTelephony и AdSupport не чаще раза в 25 секунд.

### Управление и логи
- **Лог:** `/var/tmp/nsurlsession-recovery.log` (автоматически очищается при превышении 64 КБ)
- **Временно отключить:** `touch /var/tmp/nsurlsession-recovery.disable`
- **Включить обратно:** `rm -f /var/tmp/nsurlsession-recovery.disable`
