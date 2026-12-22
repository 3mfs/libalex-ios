# AudioSilo Bookmark Sidecar

Lightweight standalone HTTP service that adds bookmark sync (`/api/v1/me/bookmarks` and `/api/v1/libraries/{id}/bookmarks`) alongside an unmodified AudioSilo container.

## `docker-compose.yml` snippet

```yaml
services:
  bookmark-sidecar:
    build: ./bookmark-sidecar
    restart: unless-stopped
    environment:
      PORT: "8085"
      DATA_FILE: "/data/bookmarks.json"
      AUDIOSILO_URL: "http://audiosilo:8080" # internal container URL for Bearer token validation
    volumes:
      - ./bookmarks-data:/data
```

## Reverse Proxy Routing

Route these paths to `bookmark-sidecar:8085`, and all other paths to `audiosilo`:
- `/api/v1/me/bookmarks`
- `/api/v1/libraries/*/bookmarks`
