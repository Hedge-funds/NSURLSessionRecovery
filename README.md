# NSURLSessionRecovery

Lightweight MobileSubstrate tweak for jailbroken iOS 9.3.5 (armv7) that automatically resets `nsurlsessiond` (refreshes its PID) when third-party apps exit or crash, preventing `CFNetwork` stalls and 20-second watchdog (`0x8badf00d`) launch crashes.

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
