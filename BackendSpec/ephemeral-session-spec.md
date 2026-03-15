# Ephemeral Session Token – Backend Specification

## Overview

In production, the iOS app should **never** ship with an OpenAI API key baked in.
Instead, the app requests a short-lived **ephemeral session token** from your
backend. Your backend holds the real API key server-side and mints ephemeral keys
on demand.

---

## Endpoint Contract

### `POST /session`

**Request**

```
Content-Type: application/json
```

```json
{
  "model": "gpt-4o-realtime-preview-2024-12-17",
  "voice": "alloy"
}
```

**Response – 200 OK**

```json
{
  "ephemeral_key": "ek_abc123...",
  "expires_at": 1700000000
}
```

| Field           | Type     | Description                                       |
| --------------- | -------- | ------------------------------------------------- |
| `ephemeral_key` | `string` | Short-lived OpenAI client secret (`ek_…` prefix). |
| `expires_at`    | `number` | Unix timestamp when the key expires (~60 s).      |

**Response – 4xx / 5xx**

```json
{
  "error": "Descriptive error message"
}
```

---

## Server-Side Implementation (Pseudo-code)

The backend simply proxies the ephemeral key creation through OpenAI's REST API:

```python
# Python / FastAPI example

import os, httpx
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

app = FastAPI()

OPENAI_API_KEY = os.environ["OPENAI_API_KEY"]

class SessionRequest(BaseModel):
    model: str = "gpt-4o-realtime-preview-2024-12-17"
    voice: str = "alloy"

@app.post("/session")
async def create_session(req: SessionRequest):
    async with httpx.AsyncClient() as client:
        resp = await client.post(
            "https://api.openai.com/v1/realtime/sessions",
            headers={
                "Authorization": f"Bearer {OPENAI_API_KEY}",
                "Content-Type": "application/json",
            },
            json={"model": req.model, "voice": req.voice},
        )
    if resp.status_code != 200:
        raise HTTPException(status_code=resp.status_code, detail=resp.text)

    data = resp.json()
    return {
        "ephemeral_key": data["client_secret"]["value"],
        "expires_at": data["client_secret"]["expires_at"],
    }
```

### Equivalent in Node.js / Express

```javascript
const express = require("express");
const app = express();
app.use(express.json());

const OPENAI_API_KEY = process.env.OPENAI_API_KEY;

app.post("/session", async (req, res) => {
  const { model = "gpt-4o-realtime-preview-2024-12-17", voice = "alloy" } = req.body;

  const response = await fetch("https://api.openai.com/v1/realtime/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${OPENAI_API_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ model, voice }),
  });

  if (!response.ok) {
    return res.status(response.status).json({ error: await response.text() });
  }

  const data = await response.json();
  res.json({
    ephemeral_key: data.client_secret.value,
    expires_at: data.client_secret.expires_at,
  });
});

app.listen(3000, () => console.log("Token server on :3000"));
```

---

## Security Considerations

1. **Rate-limit** the `/session` endpoint per-user to prevent abuse.
2. **Authenticate** callers – require a Firebase Auth token, API key, or
   equivalent before minting an ephemeral key.
3. **Log** each key creation for monitoring and billing attribution.
4. The ephemeral key typically expires in **60 seconds**; the WebRTC connection
   remains active beyond that. A new key is only needed on reconnect.
5. Deploy over HTTPS (TLS).

---

## iOS App Integration

In `AppSettings`, set `authMode = .production` and provide the backend URL:

```
Backend URL = https://api.yourserver.com
```

The app will automatically `POST /session` and use the returned ephemeral key
to open the WebRTC session. See `APIKeyManager.fetchEphemeralKey(from:…)`.
