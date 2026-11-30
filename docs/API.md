# Local OpenAI-Compatible API (`127.0.0.1:4891`)

Unsensored Dev bundles an offline Shelf HTTP API (`LocalApiServerService`) bound by default to loopback (`127.0.0.1:4891`), with optional LAN interface exposure and optional Bearer token authentication configured in **API Endpoints** or **Settings**.

## Base URL & Authentication

- Default Base URL: `http://127.0.0.1:4891/v1`
- Health check: `GET http://127.0.0.1:4891/health`
- Optional Auth: If **Local API Bearer Token** is set in Settings, pass:
  `Authorization: Bearer <your-token>`

## Supported Routes

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/health` | Returns `{"status":"ok", ...}` |
| `GET` | `/v1/models` | Lists loaded/available local model IDs |
| `POST` | `/v1/chat/completions` | Chat completion (supports `stream: true` SSE and JSON response formatting) |
| `POST` | `/v1/images/generations` | Local Txt2Img synthesis (base64 PNG output) |
| `POST` | `/v1/images/edits` | Local Img2Img transformation (`consent_attested: true` required) |
| `GET` | `/v1/loras` | Lists registered local LoRA adapters and active status |

## Example Requests

### Health & Loaded Models

```bash
curl http://127.0.0.1:4891/health
curl http://127.0.0.1:4891/v1/models
curl http://127.0.0.1:4891/v1/loras
```

### Chat Completion (Streaming SSE)

```bash
curl -N http://127.0.0.1:4891/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer local" \
  -d '{
    "model": "local",
    "stream": true,
    "messages": [{"role": "user", "content": "Explain CUDA tensor cores concisely."}]
  }'
```

### Image Edit (`POST /v1/images/edits`)

Requires a base64 source image (`"image_b64"` or `"image"`), a prompt, and explicit rights confirmation `"consent_attested": true`:

```bash
curl http://127.0.0.1:4891/v1/images/edits \
  -H "Content-Type: application/json" \
  -d '{
    "prompt": "cinematic neon rain reflection, 35mm film grain",
    "image_b64": "<BASE64_PNG_OR_JPEG>",
    "strength": 0.62,
    "steps": 4,
    "consent_attested": true
  }'
```
