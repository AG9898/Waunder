# ENV_VARS.md — Environment Variable Reference

This is the single source of truth for all environment variable and secret configuration.
If any other doc mentions a variable, it should link here rather than restate it.

> **Security rules:**
> - Never commit secret values to source control.
> - `.env` files containing secrets must be in `.gitignore`.
> - There is **no** `NEXT_PUBLIC_*`/`VITE_*` convention here. The React frontend is served
>   same-origin behind Caddy and has no build-time or browser-exposed configuration at all. The
>   only client-visible value is the Web Push public key, which is **public by design** and which
>   the browser fetches from `GET /api/push/vapid_public_key` at subscribe time. Every secret stays
>   server-side in Rails.
> - Rotate any secret that may have been committed; update all affected environments immediately.
> - Production secrets are set in the Railway service dashboard only — never in committed files.

---

## Variable Matrix

| Variable | Required | Default | Description | Where set |
|---|---|---|---|---|
| `API_INTERNAL_URL` | Conditional (Required for prod `web`; set on `worker` only when trusted-submit automation should run) | none | Base URL of the Rails `api` service. Caddy in the `web` service proxies `/api/*` and `/webhooks/resend/inbound` here, and the `worker` polls it. Required by the `web` Caddyfile (an unset value leaves the proxy with no upstream, so API calls fail while the static app still serves); when unset on `worker` it idles/exits; production may intentionally leave it unset on `worker` to avoid idle Playwright compute. | `web` + optional `worker` runtime env (Railway private-network URL) |
| `PORT` | No | `8080` (container), `8000` (Vite dev) | Port Caddy in the `web` container listens on. | `web` runtime (Railway sets this automatically) |
| `DATABASE_URL` | Yes | none | PostgreSQL connection string. | `api` runtime (`api/.env`, Railway) |
| `RAILS_MASTER_KEY` | Yes (prod) | none | Decrypts Rails encrypted credentials. | `api` runtime (Railway secret; locally `api/config/master.key`) |
| `RAILS_ENV` | No | `development` | Rails environment (`production` on Railway). | `api` runtime |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | Yes | none | Active Record Encryption primary key for sensitive resume/profile fields. | `api` runtime (secret) |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | Yes | none | Active Record Encryption deterministic key (for queryable encrypted fields). | `api` runtime (secret) |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | Yes | none | Active Record Encryption key-derivation salt. | `api` runtime (secret) |
| `APP_SHARED_SECRET` | Yes | none | The single owner's login passphrase, exchanged at `POST /api/session` for a signed session cookie (RESOLVED-14). | `api` runtime (secret) |
| `SESSION_SECRET` | Yes | none | Server-side key used to sign/verify the session cookie issued by `POST /api/session`. | `api` runtime (secret) |
| `WORKER_SERVICE_TOKEN` | Yes | none | Static bearer token the `worker` presents to authenticate its task-pull/report calls to Rails (RESOLVED-14). Set identically on `api` and `worker`. | `api` + `worker` runtime (secret) |
| `OPENROUTER_API_KEY` | Conditional | none | OpenRouter LLM gateway API key; required for scoring, summaries, and drafts. | `api` runtime (secret) |
| `OPENROUTER_MODEL` | No | `nex-agi/nex-n2.5-pro:free` | Model id used for **all** LLM calls (scoring, summaries, application/outreach drafts, focused cover letters) — single model, no per-task tiers (RESOLVED-17). The free default is volatile and subject to OpenRouter's free request limit; configurable to any OpenRouter model id. | `api` runtime |
| `PREP_ASSISTANT_MODEL` | No | `anthropic/claude-haiku-5.5` | OpenRouter model for the assessment-prep repository task's IDE assistant (owner-initiated; at most 60 messages per attempt). An exception to the single-model rule, see RESOLVED-17. | `api` runtime |
| `PREP_REVIEW_MODEL` | No | `anthropic/claude-sonnet-5.5` | OpenRouter model that writes the review of a graded repository-task attempt (one call per attempt, run by `ReviewRepoTaskJob`). | `api` runtime |
| `OPENROUTER_REASONING_EFFORT` | No | `none` for the default Nex model; unset for another model | Optional OpenRouter reasoning effort (`none`, `medium`, or `high` for Nex). The client sends it only when configured, except that it defaults to `none` for the Nex model so short structured generation does not inherit Nex's high-reasoning latency. | `api` runtime |
| `JOB_TRIAGE_AUTO_SCORE_DAILY_LIMIT` | No | `20` | Maximum number of inbound, triage-eligible JobPosts Rails automatically sends to OpenRouter scoring per day. Manual entries and explicit score requests bypass this budget; set `0` to keep all inbound jobs unscored until manually requested. | `api` runtime |
| `JOBS_PAGE_SIZE` | No | `30` | Server-side page size (rows/page) for paginated list reads (`GET /api/job_posts`, `GET /api/ingestion_batches`). See RESOLVED-20. | `api` runtime |
| `JOB_INTAKE_DAILY_ACTIVE_LIMIT` | No | `30` | Maximum number of inbound, triage-eligible JobPosts that stay `lifecycle_state: active` per day (top-ranked by triage); the rest auto-park in `backlog` so the working feed stays drainable (RESOLVED-20). | `api` runtime |
| `JOB_INTAKE_STALE_AFTER_DAYS` | No | `120` | Age (days) after which `ExpireStaleJobPostsJob` auto-backlogs an `active`, owner-unactioned JobPost (RESOLVED-20). | `api` runtime |
| `REMOVED_JOB_RETENTION_DAYS` | No | `30` | Days an explicitly `removed` JobPost remains restorable before maintenance hard-purges it. Rows with an Application are never purged; backlog rows are unaffected. | `api` runtime |
| `ACTIVE_JOB_MAX_THREADS` | No | `1` | Maximum in-process Active Job threads in low-cost production (clamped 1–4). Keep at 1 for the single-user workload and lowest idle memory. | `api` runtime |
| `MAINTENANCE_SCHEDULER_ENABLED` | Conditional | web server only | Three-state switch for the in-Puma daily-job scheduler (RESOLVED-28). `true` starts the thread in any process and is what the Railway `api` service sets; `false` never starts it; unset falls back to "only when booted as a web server", which keeps a console, `rails runner`, rake task, or spec run from claiming a day's window. | `api` runtime |
| `MAINTENANCE_TIME_ZONE` | No | `America/Vancouver` | Zone the daily target hours are resolved in. The owner's zone, not UTC: a digest push scheduled for "8am" has to mean 8am where the phone is. An unknown name falls back to the default. | `api` runtime |
| `MAINTENANCE_TICK_SECONDS` | No | `300` | How often the scheduler thread wakes to check for due tasks (clamped 30–3600). It is a polling interval, not the schedule — the target hours decide when a job runs. | `api` runtime |
| `MAINTENANCE_HOUR_EXPIRE_STALE_JOB_POSTS` | No | `4` | Target hour (0–23, in `MAINTENANCE_TIME_ZONE`) for the `ExpireStaleJobPostsJob` sweep. | `api` runtime |
| `MAINTENANCE_HOUR_DAILY_DIGEST` | No | `8` | Target hour (0–23, in `MAINTENANCE_TIME_ZONE`) for the `DailyDigestJob` web-push digest. | `api` runtime |
| `RESEND_WEBHOOK_SECRET` | Conditional | none | Svix signing secret that validates Resend inbound (`email.received`) webhook signatures at `POST /webhooks/resend/inbound`; required for email ingestion (RESOLVED-13). | `api` runtime (secret) |
| `RESEND_API_KEY` | Conditional | none | Resend account API key used by `ResendInboundClient` to fetch the **body** of a received email (`GET /emails/receiving/{email_id}`). The `email.received` webhook delivers only metadata — no text/html — so without this key `ParseInboundEmailJob` has no body to parse and every alert dead-ends. | `api` runtime (secret) |
| `GITHUB_TOKEN` | Conditional | none | Fine-grained GitHub token with **Contents: read and write** on the solutions repository only, used by `GithubContentsClient` to push practice solutions to `waunder/<category>/<slug>.py`. Reads (importing NeetCode's submissions) work without it because the repository is public; only writes need it, so an unset token degrades the feature to pull-only rather than breaking it. `SyncNeetcodeSolutionsJob` logs a skip and does nothing. | `api` runtime (secret) |
| `NEETCODE_REPO` | No | `AG9898/neetcode-submissions` | `owner/name` of the solutions repository the checklist syncs with. | `api` runtime |
| `NEETCODE_REPO_BRANCH` | No | `main` | Branch `GithubContentsClient` reads and writes. | `api` runtime |
| `MAINTENANCE_HOUR_NEETCODE_SYNC` | No | `5` | Target hour (0–23, in `MAINTENANCE_TIME_ZONE`) for the daily GitHub solutions push. | `api` runtime |
| `RESEND_INBOUND_DOMAIN` | Conditional | none | The Resend-verified receiving domain that forwarded job alerts are sent to (reference/config; e.g. `adenguo.com`). | `api` runtime |
| `VAPID_PUBLIC_KEY` | Conditional | none | Web Push VAPID public key. **Public by design** — exposed to the browser at `GET /api/push/vapid_public_key`, which the web client reads at subscribe time. Only `api` reads it; the `web` service does not need it. | `api` runtime |
| `VAPID_PRIVATE_KEY` | Conditional | none | Web Push VAPID private key; signs push messages. | `api` runtime (secret) |
| `VAPID_SUBJECT` | Conditional | none | VAPID contact (`mailto:` address or URL). | `api` runtime |
| `WORKER_POLL_INTERVAL_MS` | No | `15000` | Worker poll interval (ms) for fetching approved tasks. | `worker` runtime |
| `WORKER_HEADLESS` | No | `true` | Run Playwright headless. Set `false` to show the browser locally. | `worker` runtime |
| `LINKEDIN_EASY_APPLY_ENABLED` | No | `false` | Feature flag gating the higher-risk LinkedIn Easy Apply trusted-submit flow. Set `true` in local `.env` (RESOLVED-19); **production must also set this on the `api` and `worker` services** for LinkedIn auto-submit, otherwise LinkedIn jobs fall back to the manual "Open application" link. | `api` + `worker` runtime |
| `REDIS_URL` | No (Conditional) | none | Redis connection string. Used only if Sidekiq is introduced later; unused by the low-cost in-process Active Job runtime. | `api` + `worker` runtime |
| `SOLID_QUEUE_IN_PUMA` | No (legacy) | unset | Deprecated in low-cost production. Puma no longer loads the Solid Queue plugin; remove this Railway variable after deployment. | `api` runtime |

---

## Local Development Setup

Each service has a committed `.env.example` with placeholder values for its local runtime
variables. Copy the relevant template to `.env` for local development; never commit a real
`.env`.

**api (Rails):**
1. Run `bin/setup` to install gems and prepare the database.
2. Create `api/.env` from `api/.env.example` with `DATABASE_URL`, the auth secrets
   (`APP_SHARED_SECRET`, `SESSION_SECRET`, `WORKER_SERVICE_TOKEN`), and any feature keys you need
   locally (`OPENROUTER_API_KEY`, `RESEND_WEBHOOK_SECRET`, and VAPID keys for those flows).
3. Provide the Active Record Encryption keys. `bin/rails db:encryption:init` generates nested
   `active_record_encryption` YAML values that map to the `ACTIVE_RECORD_ENCRYPTION_*`
   environment variables in the template. These env vars are read by
   `config/initializers/active_record_encryption.rb` into `config.active_record.encryption`;
   the test environment falls back to fixed non-secret keys so the suite needs no populated
   `.env`.
4. Keep the local `RAILS_MASTER_KEY` in `api/config/master.key` (already gitignored).
5. Never commit `api/.env`.

**web (Vite + React + TypeScript):**
1. `cd web && npm ci`.
2. Run `npm run dev` (Vite on `localhost:8000`).
3. `API_INTERNAL_URL` is read by the Node-side dev server only (default `http://localhost:3000`)
   for the `/api` and Resend webhook proxy; it is never inlined into the browser bundle.

**worker (Node + Playwright):**
1. Create `workers/.env` from `workers/.env.example`.
2. Set `API_INTERNAL_URL` to your local Rails URL so the worker can poll and report, and use the
   same `WORKER_SERVICE_TOKEN` value as `api/.env`. If `API_INTERNAL_URL` is set but
   `WORKER_SERVICE_TOKEN` is blank, the worker exits with a configuration error instead of polling
   unauthenticated.
3. Optionally set `WORKER_HEADLESS=false` to watch the browser, and adjust
   `WORKER_POLL_INTERVAL_MS` for faster local iteration.

---

## Per-Environment Summary

There is no staging environment — only Local dev and Production (Railway).

| Variable | Local dev | Production |
|---|---|---|
| `API_INTERNAL_URL` | Conditional (proxy disabled if unset) | Required |
| `PORT` | Optional (defaults `8000`) | Optional (Railway sets it) |
| `DATABASE_URL` | Required | Required |
| `RAILS_MASTER_KEY` | Conditional (file-based locally) | Required |
| `RAILS_ENV` | Optional (defaults `development`) | Required (`production`) |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | Required | Required |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | Required | Required |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | Required | Required |
| `APP_SHARED_SECRET` | Required | Required |
| `SESSION_SECRET` | Required | Required |
| `WORKER_SERVICE_TOKEN` | Required | Required |
| `OPENROUTER_API_KEY` | Conditional | Conditional |
| `OPENROUTER_MODEL` | Optional | Optional |
| `OPENROUTER_REASONING_EFFORT` | Optional | Optional |
| `PREP_ASSISTANT_MODEL` | Optional | Optional |
| `PREP_REVIEW_MODEL` | Optional | Optional |
| `JOB_TRIAGE_AUTO_SCORE_DAILY_LIMIT` | Optional | Optional |
| `RESEND_WEBHOOK_SECRET` | Conditional | Conditional |
| `RESEND_API_KEY` | Conditional | Conditional |
| `GITHUB_TOKEN` | Optional (pull-only without it) | Conditional |
| `NEETCODE_REPO` | Optional | Optional |
| `NEETCODE_REPO_BRANCH` | Optional | Optional |
| `MAINTENANCE_HOUR_NEETCODE_SYNC` | Optional | Optional |
| `RESEND_INBOUND_DOMAIN` | Conditional | Conditional |
| `VAPID_PUBLIC_KEY` | Conditional | Conditional |
| `VAPID_PRIVATE_KEY` | Conditional | Conditional |
| `VAPID_SUBJECT` | Conditional | Conditional |
| `WORKER_POLL_INTERVAL_MS` | Optional | Optional |
| `WORKER_HEADLESS` | Optional | Optional |
| `LINKEDIN_EASY_APPLY_ENABLED` | Optional | Optional |
| `REDIS_URL` | Optional | Optional |

## Test-only Variables

These are read only by the RSpec suite and never by the running app. They let the profile/resume
request spec exercise realistic personal data without committing any PII; all default to anonymous
placeholders so the suite runs with no setup. Leave them unset in normal runs.

| Variable | Default | Used by |
|---|---|---|
| `TEST_PROFILE_NAME` | `Test User` | `spec/requests/api/profile_spec.rb` |
| `TEST_PROFILE_EMAIL` | `test@example.com` | `spec/requests/api/profile_spec.rb` |
| `TEST_PROFILE_PHONE` | `555-010-0000` | `spec/requests/api/profile_spec.rb` |
| `TEST_PROFILE_LINKEDIN` | `https://linkedin.com/in/test-user` | `spec/requests/api/profile_spec.rb` |
| `TEST_PROFILE_PORTFOLIO` | `https://example.com` | `spec/requests/api/profile_spec.rb` |

---

## Railway Production Provisioning Notes

Production variables are set per Railway service with deploys skipped during provisioning. The
`api` service uses Railway managed Postgres for `DATABASE_URL`; do not copy a local development
database URL into production. The `web` and `worker` services use the Rails private-network URL for
`API_INTERNAL_URL` (`http://...` over Railway private networking, not HTTPS and not a public Rails
domain), and `WORKER_SERVICE_TOKEN` must match exactly on `api` and `worker`.

Blank optional values from local `.env` files are left unset because the Railway CLI refuses empty
stdin values. Add conditional secrets such as `OPENROUTER_API_KEY` or `RESEND_WEBHOOK_SECRET` only
when those integrations are being enabled.

See [`PRODUCTION_SETUP.md`](PRODUCTION_SETUP.md) for the non-secret live URL, Resend webhook,
job-alert ingestion address, and smoke-check runbook.
