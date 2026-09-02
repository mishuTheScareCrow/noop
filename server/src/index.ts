import { Hono } from "hono";
import { cors } from "hono/cors";
import { neon } from "@neondatabase/serverless";
import { serve } from "@hono/node-server";
import { issueAppJWT, verifyAppleIdentityToken, verifyAppJWT } from "./auth.js";

type Delta = {
  since: number;
  until: number;
  dailyMetrics: unknown[];
  sleepSessions: unknown[];
  journal: unknown[];
  workouts: unknown[];
  appleDaily: unknown[];
  metricSeries: unknown[];
  labMarkers: unknown[];
  liveSessions: unknown[];
  dayOwnership: unknown[];
  hrBuckets: unknown[];
  tombstones: { collection: string; naturalKey: string; deletedAt: number }[];
};

const databaseUrl = process.env.DATABASE_URL;
if (!databaseUrl) {
  console.error("DATABASE_URL is required");
  process.exit(1);
}
const sql = neon(databaseUrl);

const collections = [
  "dailyMetrics",
  "sleepSessions",
  "journal",
  "workouts",
  "appleDaily",
  "metricSeries",
  "labMarkers",
  "liveSessions",
  "dayOwnership",
  "hrBuckets",
] as const;

function naturalKey(collection: string, row: Record<string, unknown>): string {
  switch (collection) {
    case "dailyMetrics":
      return `${(row.deviceId as string) ?? ""}|${(row.metric as { day?: string })?.day ?? ""}`;
    case "sleepSessions":
      return `${(row.deviceId as string) ?? ""}|${(row.session as { startTs?: number })?.startTs ?? ""}`;
    case "journal": {
      const e = row.entry as { day?: string; question?: string };
      return `${row.deviceId}|${e?.day}|${e?.question}`;
    }
    case "workouts": {
      const w = row.workout as { startTs?: number; sport?: string };
      return `${row.deviceId}|${w?.startTs}|${w?.sport}`;
    }
    case "appleDaily":
      return `${row.deviceId}|${(row.row as { day?: string })?.day}`;
    case "metricSeries": {
      const p = row.point as { day?: string; key?: string };
      return `${row.deviceId}|${p?.day}|${p?.key}`;
    }
    case "labMarkers":
      return String((row.marker as { id?: string })?.id ?? "");
    case "liveSessions":
      return `${row.deviceId}|${(row.session as { startTs?: number })?.startTs}`;
    case "dayOwnership":
      return String(row.day ?? "");
    case "hrBuckets":
      return `${row.deviceId}|${row.bucketTs}`;
    default:
      return JSON.stringify(row);
  }
}

const app = new Hono();
app.use("*", cors());

app.get("/health", (c) => c.json({ ok: true }));

app.post("/v1/auth/apple", async (c) => {
  const body = await c.req.json<{ identityToken?: string; devSecret?: string }>();
  let appleSub: string;
  if (process.env.DEV_SYNC_SECRET && body.devSecret === process.env.DEV_SYNC_SECRET) {
    appleSub = "dev-user";
  } else {
    if (!body.identityToken) return c.json({ error: "identityToken required" }, 400);
    try {
      appleSub = await verifyAppleIdentityToken(body.identityToken);
    } catch (err) {
      return c.json({ error: String(err) }, 401);
    }
  }
  const existing = await sql`SELECT id FROM users WHERE apple_sub = ${appleSub} LIMIT 1`;
  let userId = existing[0]?.id as string | undefined;
  if (!userId) {
    userId = crypto.randomUUID();
    await sql`INSERT INTO users (id, apple_sub) VALUES (${userId}, ${appleSub})`;
  }
  const token = await issueAppJWT(userId);
  return c.json({ token, userId });
});

async function userFrom(c: { req: { header: (n: string) => string | undefined } }): Promise<string | null> {
  const header = c.req.header("authorization") ?? "";
  const token = header.replace(/^Bearer\s+/i, "");
  if (!token) return null;
  try {
    return await verifyAppJWT(token);
  } catch {
    return null;
  }
}

app.post("/v1/sync/push", async (c) => {
  const userId = await userFrom(c);
  if (!userId) return c.json({ error: "unauthorized" }, 401);
  const delta = (await c.req.json()) as Delta;
  for (const collection of collections) {
    const rows = (delta[collection] ?? []) as Record<string, unknown>[];
    for (const row of rows) {
      const key = naturalKey(collection, row);
      const updatedAt = Number(row.updatedAt ?? delta.until ?? 0);
      await sql`
        INSERT INTO sync_docs (user_id, collection, natural_key, updated_at, deleted_at, payload)
        VALUES (${userId}, ${collection}, ${key}, ${updatedAt}, NULL, ${JSON.stringify(row)}::jsonb)
        ON CONFLICT (user_id, collection, natural_key)
        DO UPDATE SET
          updated_at = EXCLUDED.updated_at,
          deleted_at = NULL,
          payload = EXCLUDED.payload
        WHERE sync_docs.updated_at <= EXCLUDED.updated_at
      `;
    }
  }
  for (const t of delta.tombstones ?? []) {
    await sql`
      INSERT INTO sync_docs (user_id, collection, natural_key, updated_at, deleted_at, payload)
      VALUES (${userId}, ${t.collection}, ${t.naturalKey}, ${t.deletedAt}, ${t.deletedAt}, ${JSON.stringify({})}::jsonb)
      ON CONFLICT (user_id, collection, natural_key)
      DO UPDATE SET
        updated_at = EXCLUDED.updated_at,
        deleted_at = EXCLUDED.deleted_at
      WHERE sync_docs.updated_at <= EXCLUDED.updated_at
    `;
  }
  return c.json({ ok: true, until: delta.until });
});

app.get("/v1/sync/pull", async (c) => {
  const userId = await userFrom(c);
  if (!userId) return c.json({ error: "unauthorized" }, 401);
  const since = Number(c.req.query("since") ?? "0");
  const rows = await sql`
    SELECT collection, natural_key, updated_at, deleted_at, payload
    FROM sync_docs
    WHERE user_id = ${userId} AND updated_at > ${since}
    ORDER BY updated_at ASC
  `;
  const until = rows.reduce((m, r) => Math.max(m, Number(r.updated_at)), since);
  const out: Delta = {
    since,
    until,
    dailyMetrics: [],
    sleepSessions: [],
    journal: [],
    workouts: [],
    appleDaily: [],
    metricSeries: [],
    labMarkers: [],
    liveSessions: [],
    dayOwnership: [],
    hrBuckets: [],
    tombstones: [],
  };
  for (const r of rows) {
    const collection = String(r.collection);
    if (r.deleted_at) {
      out.tombstones.push({
        collection,
        naturalKey: String(r.natural_key),
        deletedAt: Number(r.deleted_at),
      });
      continue;
    }
    const payload = r.payload as Record<string, unknown>;
    const list = out[collection as keyof Delta];
    if (Array.isArray(list)) list.push(payload as never);
  }
  return c.json(out);
});

const port = Number(process.env.PORT ?? 8787);
serve({ fetch: app.fetch, port });
console.log(`sync API on :${port}`);
