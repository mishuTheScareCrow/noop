# Personal Neon sync API

This service is the only process that talks to Neon. The iPhone and Mac apps send
day-level metrics over HTTPS; they never embed a Postgres URL. Root-level setup
is in the main [README](../README.md#getting-started).

## Layout

```
server/
├── src/
│   ├── index.ts      # Hono: /health, /v1/auth/apple, /v1/sync/push, /v1/sync/pull
│   ├── auth.ts       # Verify Apple identity token; issue/verify app JWT
│   ├── migrate.ts    # Applies schema.sql
│   └── schema.sql    # users + sync_docs (JSONB) + RLS policies
├── .env.example
├── package.json
├── tsconfig.json
└── README.md
```

## Setup

1. Create a [Neon](https://neon.tech) project and copy the connection string.
2. In [Apple Developer](https://developer.apple.com) enable **Sign in with Apple**
   for `com.mishuTSC.noop`. `APPLE_CLIENT_ID` is that bundle ID (or a Services ID
   if you use a web client).
3. Copy `.env.example` to `.env` and fill:

   | Variable | Purpose |
   |---|---|
   | `DATABASE_URL` | Neon Postgres URL (server only) |
   | `APPLE_CLIENT_ID` | Audience for Apple identity tokens |
   | `JWT_SECRET` | Long random secret for app JWTs |
   | `PORT` | Default `8787` |
   | `DEV_SYNC_SECRET` | Optional; skip Apple for local smoke tests |

4. Install and migrate:

```bash
cd server
npm install
npm run migrate
npm run dev
```

5. In the app: **Cloud Sync** → paste `http://localhost:8787` (or your HTTPS URL)
   → Sign in with Apple → Enable cloud sync.

Row-level security is enabled on `users` and `sync_docs`. The API still filters
every query by the JWT `sub`. Never put a Neon URL in the app.

## Endpoints

| Method | Path | Auth | Body / query |
|---|---|---|---|
| `GET` | `/health` | none | — |
| `POST` | `/v1/auth/apple` | none | `{ "identityToken": "..." }` or `{ "devSecret": "..." }` |
| `POST` | `/v1/sync/push` | `Authorization: Bearer <jwt>` | `CloudSyncDelta` JSON |
| `GET` | `/v1/sync/pull` | `Authorization: Bearer <jwt>` | `?since=<unix seconds>` |

## Deploy

Any Node host works (Fly, Railway, a VPS). Set the same env vars. Put the public
HTTPS origin in the app's Cloud Sync URL field.
