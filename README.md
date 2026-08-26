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

## Updating BungeeCord

- **Reinstall** the server in Pterodactyl (Startup → Reinstall) to pull a newer Jenkins build into the volume.
- Or bump the image: rebuild/push this repo so `/opt/bungee/BungeeCord.jar` is refreshed, then restart. The entrypoint only overwrites the volume jar when the existing file is invalid.

## Local image build

```bash
docker build -t ghcr.io/zinovevezcode/bungeecord-pterodactyl:latest .
```
