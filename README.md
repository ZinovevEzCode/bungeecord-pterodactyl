# BungeeCord + Pangolin Newt for Pterodactyl

Java 21 runtime image with a **validated** BungeeCord jar and [Pangolin Newt](https://github.com/fosrl/newt) in the same container.

Image: `ghcr.io/zinovevezcode/bungeecord-pterodactyl:latest`

## Why `Invalid or corrupt jarfile bungeecord.jar`

The stock Pterodactyl BungeeCord egg downloads from Jenkins:

`https://ci.md-5.net/job/BungeeCord/.../BungeeCord.jar`

When Jenkins is down, rate-limited, or returns an HTML error page, that page is saved as `bungeecord.jar`. Java then prints `Invalid or corrupt jarfile`.

This image:

1. Downloads BungeeCord at **image build** time and checks it is a real ZIP/JAR (`unzip -t`).
2. On every start, if `/home/container/bungeecord.jar` is missing or not a JAR, copies `/opt/bungee/BungeeCord.jar` from the image.
3. The egg install script also validates the download instead of silently saving HTML.

You do **not** need to wipe the server: start it on this image/egg and the entrypoint restores the jar.

## Import the egg

1. Admin → Nests → open (or create) a nest, e.g. `Minecraft`.
2. Import Egg → paste `egg-bungeecord-newt.json`.
3. Create a server with Docker image `ghcr.io/zinovevezcode/bungeecord-pterodactyl:latest`.

Startup:

```
java -Xms128M -XX:MaxRAMPercentage=95.0 -jar {{SERVER_JARFILE}}
```

Stop command: `end`. Done regex: `Listening on `.

If the GHCR package is private, log the Wings node into GHCR once:

```bash
echo "$GITHUB_TOKEN" | docker login ghcr.io -u ZinovevEzCode --password-stdin
```

Prefer making the package public: GitHub → Packages → `bungeecord-pterodactyl` → Package settings → Change visibility → Public.

## Pangolin / Newt

Newt is a userspace WireGuard client. It does not need `CAP_NET_ADMIN`, so it runs inside a normal Pterodactyl container.

1. In Pangolin create a **Site** and copy:
   - endpoint (panel URL)
   - site id
   - site secret
2. Put them in the Pterodactyl server variables:
   - `PANGOLIN_ENDPOINT`
   - `NEWT_ID`
   - `NEWT_SECRET`
3. Create a Pangolin **resource** (TCP, Minecraft) pointing at the Bungee listener **inside the same container**:
   - host: `127.0.0.1`
   - port: the server allocation port (the same port Pterodactyl assigned, usually `25565`)
4. Leave the three variables empty if you do not want a tunnel. Bungee still starts.

Newt restarts automatically if it crashes. The Java process remains PID 1 so Pterodactyl stop/console keep working.

## Optional second tunnel (RU)
 
The original three variables stay unchanged (primary/PL). Add the following
admin-only egg variables to the **existing** server, with empty defaults:
 
| Variable | Value |
|---|---|
| `PANGOLIN_ENDPOINT_RU` | Endpoint from the Russian Pangolin |
| `NEWT_ID_RU` | ID of a new, dedicated RU Bungee Site |
| `NEWT_SECRET_RU` | Secret from that Site |
 
Do not reuse the primary Site credentials. Empty or incomplete RU settings
skip RU without affecting Java or the primary supervisor. RU has separate
temporary configuration and health files and a separate reconnect loop.
Both Pangolin Sites can target `127.0.0.1:<Bungee allocation port>`.
The public port may differ from the target port (e.g. 21111 -> 25565).
Authentication remains the responsibility of Bungee and tiAuth.
 
### Existing server migration
 
1. Back up the current egg, startup settings and image digest. Do not copy
   secrets into a public issue or console.
2. Update the existing egg's variables (or add the three RU variables manually);
   do not reinstall or replace the server volume. Keep its three legacy values.
3. Create and configure the RU Site on the Russian Pangolin, then set the three
   RU values on the existing server. Leave the existing PL Site/resources alone.
4. After the new image builds successfully, restart the proxy in a maintenance
   window to load it. One Bungee restart disconnects players; existing sessions
   and files are not changed by this migration.
5. Check both Site statuses and real Minecraft logins. Publish RU DNS only after
   checking the tunnel and authentication. To disable RU, clear its three
   variables and restart. Keep the host-level Newt for future Direct servers.
 
## Управление игровыми Newt в ANDLINE

Обновите образ Bungee и установите AndlineBridge 5.2.22 или новее. Для загрузки обновлений один раз перезапустите контейнер. Оставьте PL и RU как есть. Для автоматического RU2 три переменные Egg с суффиксом `_RU2` должны быть пустыми. Настроенный вручную туннель Bridge не перезаписывает. Новый Egg импортировать не требуется.

1. Обновите сайт, Node Gateway и админку. Проверьте запуск планировщика Laravel, подключение Bridge и права ключа Pangolin на создание Site и ресурсов. Откройте на региональном сервере нужные порты TCP для Java (25565) и GML (21111).
2. В «Сайт» добавьте регион и разрешите управление Pangolin. Адрес панели берётся из настроек Newt сайта. Для узла без заданного адреса используется `https://<код>-pangolin.andline.pro`.
3. Во вкладке «Входы» откройте «Настроить регионы» и нажмите «Подключить RU2» у нужного входа Bungee. Подтвердите действие. Второй вход подключайте отдельно. Он использует тот же игровой Site. Ручная настройка для общих VDS остаётся доступной до создания игрового Site.
4. После подтверждения от Bridge и Pangolin сайт проверит Target на локальном порту Bungee, включит нужный режим PROXY и проверит Minecraft. DNS и SRV публикуются после успешной проверки.
5. Нажмите «Скрыть» у одного входа или удалите маршрут целиком через «Сайт». После снятия обоих входов и выхода последнего игрока Bridge удалит только свою строку. Наблюдатель подтвердит остановку туннеля. Site, TCP и записи DNS сохраняются для повторного подключения.

Файл `newt-routes.conf` содержит секреты. Не публикуйте его, ограничьте доступ к файлам прокси и резервным копиям. Подтверждение применения хранится в приватном временном каталоге контейнера. Если образ или Bridge устарели, автоматическая настройка остановится до создания Site.

## Optional manual third tunnel (RU2)

The image starts one Newt process per configured Site. The container launcher
passes each process its own credentials and restarts it independently after
five seconds if it exits. PL does not forward credentials or carry RU2 traffic.
The Dockerfile already copies the launcher and supervisor. Use a newly built
image even though the image name and pinned Newt version are unchanged.

1. In the RU2 Pangolin dashboard create a dedicated **Newt Site** for Bungee.
   Do not reuse the PL, RU, website or launcher Site. Copy the Newt ID from
   the connection instructions, not the numeric Site number.
2. Back up the current egg, startup values and image digest. Add these three
   variables to the existing egg with blank defaults, both user permissions
   off, and the rules below. The repository egg already includes them.

| Admin variable | Value | Rules |
|---|---|---|
| `PANGOLIN_ENDPOINT_RU2` | HTTPS panel URL, e.g. `https://panel-ru2.example.com` without `/v1` | `nullable|string|max:255` |
| `NEWT_ID_RU2` | RU2 Newt ID | `nullable|string|max:128` |
| `NEWT_SECRET_RU2` | RU2 Newt secret | `nullable|string|max:256` |

3. Fill these values on the Bungee server. Keep the existing PL and RU values,
   startup command and volume. Never put secrets in the startup command.
4. After the build succeeds, pull the new image on Wings and restart **once**
   in a maintenance window. Restarting the container disconnects all proxy
   players temporarily, including PL and RU. Do not reinstall the server.
5. Check the console for `[newt:RU2] starting independent tunnel`, then confirm
   all three Sites are **online** in their own panels. A start message alone
   is not a successful handshake.
6. On RU2 only, configure the required public TCP resources, Gerbil port
   mappings and Traefik entrypoints. Use the actual Bungee listener and its
   PROXY protocol settings as the target. Validate status and real logins
   before publishing DNS. This image does not change ANDLINE region lists,
   DNS, web/launcher connectors or voice routing.

All three fields empty disables RU2. Incomplete values, non-HTTPS URLs or
reused PL/RU credentials skip RU2. To roll back, clear the RU2 fields,
restore the saved image digest if needed, and restart during maintenance.

Run `bash tests/newt-supervisor-test.sh` for offline launch and isolation checks.

## Updating BungeeCord

- **Reinstall** the server in Pterodactyl (Startup → Reinstall) to pull a newer Jenkins build into the volume.
- Or bump the image: rebuild/push this repo so `/opt/bungee/BungeeCord.jar` is refreshed, then restart. The entrypoint only overwrites the volume jar when the existing file is invalid.

## Local image build

```bash
docker build -t ghcr.io/zinovevezcode/bungeecord-pterodactyl:latest .
```

### Дополнительные туннели без перезапуска Bungee

После обновления образа можно оставить основной Newt и старые RU/RU2 в переменных Egg. Дополнительными туннелями управляет файл `/home/container/newt-routes.conf` владельца контейнера с правами 0600. Заменяйте его атомарно через временный файл. Интервал проверки 5 секунд. Пример с вымышленными реквизитами:

```text
ANDLINE-1
ru2 https://pangolin.example.org SITE_ID_2 SITE_SECRET_2
fi https://finland.example.org SITE_ID_FI SITE_SECRET_FI
END
```

Каждая строка задаёт отдельный Site Newt. Не дублируйте коды и ключи из Egg. Не помещайте файл в git, логи или общедоступные каталоги. Для остановки уберите соответствующую строку, оставив заголовок и END. Отсутствующий файл или неверный снимок сохраняет работающие подключения. Туннели из переменных Egg меняются только при перезапуске контейнера. Сначала снимите маршрут через админку ANDLINE и дождитесь завершения активных игровых подключений. Сам файл не публикует DNS или игровые входы.
