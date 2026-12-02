# Production Setup

Operational reference for the live Railway/Resend setup. Keep this file limited to
non-secret values and setup facts that agents need to orient quickly; secrets stay in
Railway variables and local ignored `.env` files.

The `web` service runs the Vite + React + TypeScript PWA behind Caddy (cut over from Go/go-app on
2026-09-14). The service, domain, proxy paths, and Resend webhook URL were unchanged by that
migration; see [`GO_MIGRATION.md`](GO_MIGRATION.md).

---

## Live URLs

| Purpose | Value |
|---|---|
| PWA / owner app | `https://web-production-9b240.up.railway.app` |
| Resend webhook endpoint | `https://web-production-9b240.up.railway.app/webhooks/resend/inbound` |
| Job-alert ingestion address | `job-alerts@adenguo.com` |

Rails (`api`) has no public domain. The public `web` service proxies `/api/*` and
`/webhooks/resend/inbound` to Rails over Railway private networking via `API_INTERNAL_URL`.

---

## Railway Services

Production runs in one Railway project with these services:

| Service | Role |
|---|---|
| `web` | Public Caddy server: static React PWA plus `/api` and Resend webhook proxy |
| `api` | Private single-Puma Rails API, bounded async jobs, LLM orchestration, webhook handling |
| `worker` | Private Playwright worker for approved submit tasks |
| `Postgres` | Managed PostgreSQL backing Rails data, jobs, cache, and cable |

App services (`api`, `web`, and `worker`) are connected to GitHub source
`AG9898/Waunder`, branch `main`, with auto-deploy enabled on push. Railway's
GitHub builder uses the repository root as Docker context for this project, so
each app service points `RAILWAY_DOCKERFILE_PATH` at a root-context Dockerfile:

| Service | Railway Dockerfile path |
|---|---|
| `api` | `deploy/railway-api.Dockerfile` |
| `web` | `deploy/railway-web.Dockerfile` |
| `worker` | `deploy/railway-worker.Dockerfile` |

`deploy/railway-web.Dockerfile` builds `web/` with Node 22 (`npm ci && npm run build`) and runs the
`dist/` output in `caddy:2.10-alpine` with `web/Caddyfile`: automatic HTTPS off (Railway terminates
TLS), `zstd`/`gzip` compression, SPA fallback to `index.html`, and `/api/*` plus
`/webhooks/resend/inbound` reverse-proxied to `API_INTERNAL_URL` with the original `Host` header
preserved. `bash web/scripts/container-smoke.sh` builds and checks that image locally. The `web`
service needs only `API_INTERNAL_URL` and `PORT`.

Required production env is documented in [`ENV_VARS.md`](ENV_VARS.md). Key placement:

| Variable | Railway service |
|---|---|
| `DATABASE_URL` | `api` |
| `OPENROUTER_API_KEY` | `api` |
| `RESEND_WEBHOOK_SECRET` | `api` |
| `RESEND_API_KEY` | `api` |
| `RESEND_INBOUND_DOMAIN` | `api` |
| `VAPID_PUBLIC_KEY` | `api` |
| `VAPID_PRIVATE_KEY` | `api` |
| `APP_SHARED_SECRET`, `SESSION_SECRET` | `api` |
| `WORKER_SERVICE_TOKEN` | `api` and `worker` |
| `API_INTERNAL_URL` | `web`; `worker` only when trusted-submit automation should run (unset worker idles/exits) |
| `ACTIVE_JOB_MAX_THREADS` | `api` (optional; default 1) |
| `MAINTENANCE_SCHEDULER_ENABLED` | `api` (set to `true`; without it the daily jobs have no trigger) |
| `MAINTENANCE_TIME_ZONE`, `MAINTENANCE_TICK_SECONDS`, `MAINTENANCE_HOUR_*` | `api` (optional; defaults America/Vancouver, 300s, 04:00 sweep / 08:00 digest) |

Do not print Railway variable values into logs or chat. Use `railway variable list --kv`
only when output is redirected to a temp file, and delete that file immediately after use.

---

## Resend Inbound Mail

Resend is configured with one enabled webhook for `email.received`:

`https://web-production-9b240.up.railway.app/webhooks/resend/inbound`

The receiving domain is `adenguo.com` (verified, receiving enabled in Resend; `RESEND_INBOUND_DOMAIN=adenguo.com`).
Resend routes any local-part at the verified domain to the webhook, so job alerts should arrive at:

`job-alerts@adenguo.com`

The owner's readable mailbox can remain `aden.guowe@gmail.com`. Configure job boards one of two
ways:

1. Send job alerts directly to `job-alerts@adenguo.com`.
2. Keep job alerts arriving at `aden.guowe@gmail.com` and add Gmail forwarding/filter rules that
   forward matching job-alert messages to `job-alerts@adenguo.com`.

Do not forward all personal mail. Use filters scoped to job-alert senders or labels.

**Body retrieval:** Resend's `email.received` webhook payload contains only metadata (from/to/
subject/`email_id`/attachments) — **not** the message body. `ParseInboundEmailJob` fetches the
text/html separately via `ResendInboundClient` (`GET /emails/receiving/{email_id}`) using
`RESEND_API_KEY`, then parses it. Without `RESEND_API_KEY`, parsing has no content and no JobPost
is ever created. Forwarded alerts (manual or Gmail-filter) are matched by the original sender found
in the forwarded `From:` line; anything the deterministic parsers can't handle falls back to LLM
extraction (`InboundEmailLlmExtractor`), and every resulting JobPost is enqueued for scoring.

**Pause/resume:** the ingestion landing calls authenticated `GET/PATCH /api/intake`. Pausing does
not disable the Resend endpoint: signed events still return 200 and persist metadata with
`intake_state=held`, but no body retrieval, parsing, or scoring runs. Resume queues held references.
This keeps the rest of the app online and avoids webhook retries. Production should not set
`SOLID_QUEUE_IN_PUMA`; Active Job runs with one bounded thread inside Puma.

**Daily schedule:** `MAINTENANCE_SCHEDULER_ENABLED=true` on `api` is what makes
`ExpireStaleJobPostsJob` (04:00) and `DailyDigestJob` (08:00) run at all — see RESOLVED-28. The
schedule is a thread inside Puma, so **do not enable Railway Serverless/sleep on `api`**: a sleeping
deployment is not ticking, and the digest would arrive whenever the owner next opened the app rather
than in the morning. `web` can still sleep. Check the schedule with
`railway ssh --service api 'bin/run-maintenance --status'`, and run it by hand with `--force` (which
performs the jobs inline and consumes the day's remaining windows, so a forced run after 08:00 means
no second digest push that day).

---

## 2026-12-02 Daily schedule wired, and a 4-week intake sweep

`MAINTENANCE_SCHEDULER_ENABLED=true` was set on `api` and RESOLVED-28 deployed. Verified live: the
thread logged `MaintenanceScheduler fired=expire_stale_job_posts,daily_digest`, and the sweep
reported `expired=0 scheduled_for_purge=0 purged=132` — the 132 `removed` JobPosts that had been
sitting past their retention deadline since the schedule stopped running on 2026-10-04.

Two facts the same run exposed, neither caused by the scheduler:

- `DailyDigestJob` logged `no-op (no recently scored posts)`. Of 1,369 JobPosts exactly one was
  `scored`, because deterministic triage leaves inbound postings `deferred`/`filtered`.
- `push_subscriptions` is empty, so a populated digest would still end in `WebPushDispatcher`'s
  skipped path. The owner has to subscribe from the PWA before any digest can be delivered.

The container's tzdata predates BC's permanent-DST change, so it resolves
`08:00 America/Vancouver` at `-08:00` (16:00 UTC) — an hour later than the owner's real clock.
`MAINTENANCE_TIME_ZONE=America/Phoenix` would pin the intended hour without rebuilding the image.

On owner instruction, `bin/remove-stale-intake --older-than-days 28 --apply` then soft-removed
**877** posts created before 2026-11-04 (glassdoor 572, linkedin 303, manual 2), **including the 73
with an Application** — 67 of them `applied/waiting`. The owner's reason: none of those
applications produced so much as an interview. Each transition is audited with
`reason: "age_sweep"`, and the rows carry a 2027-01-01 purge deadline; the 76 removed posts that
have an Application are never hard-purged, so the application history survives. The open feed is
now 309 active + 180 backlog, all dated 2026-11-04 or later. Note the tracker's default bin is
`open`, so those 67 live applications now appear only under its Removed bin.

---

## 2026-09-08 Production Fresh Start

A deliberate full reset cleared all persistent application data (including the Profile, inbound
emails, JobPosts, applications, and Solid Queue/Cache/Cable data). Rails rebuilt every schema via
the `api` entrypoint before public traffic was restored. A verified, private PostgreSQL archive was
created before the reset; recovery archives contain personal data and must remain outside the
repository with owner-only permissions.

Intake is enabled for new alerts. The current non-secret production controls on `api` are:

| Variable | Production value | Effect |
|---|---:|---|
| `JOB_INTAKE_DAILY_ACTIVE_LIMIT` | `30` | At most 30 eligible inbound posts per day remain in the Active feed; the rest go to Backlog. |
| `JOB_TRIAGE_AUTO_SCORE_DAILY_LIMIT` | `0` | Disables automatic inbound LLM scoring; eligible inbound posts are deferred for deliberate manual scoring. |

`api` and `web` each run one replica. Keep the Playwright `worker` stopped (and its
`API_INTERNAL_URL` unset) while applications are handled manually.

---

## PWA First Use

Open the public web URL in Safari on iPhone:

`https://web-production-9b240.up.railway.app`

If unauthenticated, use the `/login` screen and enter the value of `APP_SHARED_SECRET`. Locally,
that passphrase is in ignored `api/.env`; in production it is the Railway `api` variable of the
same name.

For iOS Web Push, install the site first: Safari share button -> Add to Home Screen. Open the app
from the home-screen icon, then enable notifications from the profile/push area. Normal Safari tabs
cannot receive iOS PWA push notifications.

Two exact requirements sit behind that instruction, and both fail silently if they are not met:
the device must be on **iOS/iPadOS 16.4 or later**, and the app must be opened from the home-screen
icon. Before it is installed, iOS does not expose the Push API at all — so a Safari tab reports the
browser as push-incapable even on iOS 17, and tapping an enable control there produces no prompt
and no error. The app detects this itself (`web/src/lib/platform.ts`)
and shows which of the three blockers applies — too old, not installed, or genuinely unsupported —
instead of offering a control that cannot work.

## PWA Cutover Recovery

Since the React frontend cutover, keep `/app-worker.js` deployed permanently. It is the retirement
worker for installed go-app clients: it clears CacheStorage, unregisters the legacy cache-first
worker, claims open windows, and best-effort reloads them. Removing that exact path can leave a
device permanently pinned to the old app shell.

This is the primary recovery path for the owner's Chrome-added iOS home-screen app, which has no
DevTools and a version-dependent storage model. If a later launch does not recover, delete and
re-add the home-screen icon; this loses its session, push subscription, and local layout/filter
preferences, so the owner must sign in and enable push again.

**Post-cutover gate:** on the owner's actual iPhone, open the existing home-screen icon after the
deployment and confirm it reaches the current app rather than the old Go shell. Close and reopen it
once if the retirement worker clears the old cache without forcing the already-loaded page to
reload. This on-device check is the real gate: desktop Chromium and Playwright WebKit validate the
handoff logic but cannot prove iOS WebKit or the Chrome-added web-app container.

If the icon remains pinned to the old shell, delete it and add the site to the home screen again.
That fallback clears the `waunder_session` cookie, the Web Push subscription, and the
`waunder.layout` and `waunder.jobFilters` local-storage values. Sign in again, re-enable push from
Profile, and restore the preferred layout and jobs filters.

---

## Smoke Checks

Expected successful checks:

```bash
curl -I https://web-production-9b240.up.railway.app/
```

Should return `200`.

```bash
curl -sS -o /tmp/waunder-webhook-smoke.txt -w '%{http_code}\n' \
  -X POST https://web-production-9b240.up.railway.app/webhooks/resend/inbound \
  -H 'content-type: application/json' \
  --data '{}'
rm -f /tmp/waunder-webhook-smoke.txt
```

Should return `401`: that means the public web route reached Rails and Rails rejected the unsigned
payload. Real Resend deliveries carry Svix signatures and are validated with `RESEND_WEBHOOK_SECRET`.

Check latest production deployments:

```bash
railway deployment list --service web --environment production --json
railway deployment list --service api --environment production --json
```

The latest deployments should be `SUCCESS`.
