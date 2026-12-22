# AudioSilo Bookmark Sidecar

Lightweight standalone HTTP service that adds bookmark sync (`/api/v1/me/bookmarks` and `/api/v1/libraries/{id}/bookmarks`) alongside an unmodified AudioSilo container, so you can pull new AudioSilo images without losing bookmark sync.

## 1. Add to your AudioSilo `docker-compose.yml`

Add `bookmark-sidecar` under `services:` in the same compose file as your `audiosilo` service:

```yaml
services:
  bookmark-sidecar:
    build: https://github.com/3mfs/libalex-ios.git#main:bookmark-sidecar
    container_name: audiosilo-bookmark-sidecar
    restart: unless-stopped
    ports:
      - "8384:8085"
    environment:
      PORT: "8085"
      DATA_FILE: "/data/bookmarks.json"
      AUDIOSILO_URL: "http://audiosilo:8080" # internal AudioSilo service name & port
    volumes:
      - ./bookmarks-data:/data
```

Deploy it:

```bash
docker compose up -d --build
```

## 2. Configure Nginx Proxy Manager

Open your existing AudioSilo proxy host (e.g. `audiosilo.example.com`) → **Advanced** tab → **Custom Nginx Configuration**, and add (replacing `<YOUR_HOST_IP>` with the same LAN/host IP NPM uses for `audiosilo`):

```nginx
location = /api/v1/me/bookmarks {
  proxy_pass http://<YOUR_HOST_IP>:8384;
}

location ~ ^/api/v1/libraries/[0-9]+/bookmarks$ {
  proxy_pass http://<YOUR_HOST_IP>:8384;
}
```

*(If NPM is on the same Docker network as `audiosilo`, you can omit `ports:` and proxy to `http://bookmark-sidecar:8085` instead.)*

## 3. Verify

- Health check:
  ```bash
  curl -s http://<YOUR_HOST_IP>:8384/healthz
  # Expected: ok
  ```
- Proxy & auth check:
  ```bash
  curl -i https://your-audiosilo-domain/api/v1/me/bookmarks
  # Expected: HTTP/2 401 (unauthorized)
  ```
- After creating a bookmark in `libalex`, verify it was saved to disk:
  ```bash
  docker exec audiosilo-bookmark-sidecar cat /data/bookmarks.json
  ```
