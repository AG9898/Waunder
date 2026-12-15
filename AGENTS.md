# Waunder — Agent Working Guide

This file is a LIVING DOCUMENT — not a static README. Agents update it after every task
cycle with new discoveries and constraints; engineers seed it at project setup with known
pitfalls and architecture.

---

## Overview

Waunder is a mobile-first, single-user personal job-application assistant: it finds and
scores relevant job openings, notifies the user, drafts tailored application materials,
tracks contacts, and performs trusted application submission only after explicit per-application
approval. It is a monorepo of three services deployed on Railway — `api/` (Rails 8.1 API,
the single source of truth for all data, LLM orchestration, bounded in-process jobs, and worker dispatch),
`web/` (a Vite + React + TypeScript PWA served by Caddy, which reverse-proxies `/api/*`
and the Resend inbound webhook path to Rails — no business logic), and `workers/` (a Node +
Playwright worker that executes only pre-approved structured submit tasks). Agents implement
workboard tasks: features, fixes, schema migrations, and infra changes. The canonical task queue
is `docs/workboard.json`, and skills are available at `.claude/skills/` (synced from ag.dev).

---

## Quick Start

Prerequisites: Ruby 3.2.3, Node 22, PostgreSQL.

```bash
# --- api/ (Rails 8.1 API) ---
cd api && bin/setup          # install gems, prepare the database
bin/rails s                  # start the API server
bundle exec rspec            # run the test suite

# --- web/ (Vite + React PWA) ---
cd web && npm ci             # install dependencies
npm run dev                  # Vite on :8000, proxying /api to API_INTERNAL_URL (default :3000)

# --- workers/ (Node + Playwright) ---
cd workers && npm install    # install dependencies
npm run dev                  # run the worker (tsx watch)
npm test                     # run worker tests

# --- Lint / typecheck ---
cd api && bin/rubocop        # Ruby lint (rubocop-rails-omakase)
cd web && npm run typecheck && npm run lint  # TypeScript + ESLint
cd workers && npm run typecheck  # TypeScript type check
```

---

## Build & Verification Commands

Run the fast checks for whichever service you touched before marking a task done. Never skip
a fast check. Skip slow checks only when the task says so.

| Command | What it checks | Speed |
|---------|---------------|-------|
| `cd api && bundle exec rspec` | Rails request / model / job specs | fast |
| `cd api && bin/rubocop` | Ruby lint (rubocop-rails-omakase) | fast |
| `cd workers && npm test` | Worker safety / unit tests | fast |
| `cd workers && npm run typecheck` | TypeScript types (`tsc --noEmit`) | fast |
| `cd web && npm test` | Frontend tests (Vitest + jsdom + MSW) | fast |
| `cd web && npm run typecheck` | Frontend types (`tsc --noEmit`) | fast |
| `cd web && npm run lint` | Frontend lint (`eslint .`) | fast |
| `cd web && npm run build` | Frontend production build (`vite build`) | fast |
| `cd api && bin/ci` | Full CI incl. brakeman + bundler-audit | slow |
| `cd web && npm run check:problem-checks` | Blind 75 default checks compile as Python expressions | slow |
| `bash web/scripts/container-smoke.sh` | Build + run the Caddy web image; proxy, SPA fallback, compression | slow |

---

## Repository Structure

```
web/           Vite + React + TypeScript PWA, served by Caddy
  index.html      Vite entry
  vite.config.ts  Dev server + /api and Resend-webhook proxy + PWA manifest + Vitest config
  Caddyfile       Static files + SPA fallback + /api and Resend webhook proxy to Rails
  public/         app.css, fonts/, icons/, icon.svg, app-worker.js (legacy-worker kill switch)
  src/            api/ (zod + fetch), components/, lib/, sw.ts, colocated *.test.ts(x)
api/           Rails 8.1 API-only app (single source of truth)
  app/controllers/api/  Client-facing JSON endpoints (under /api)
  app/jobs/             Active Job background work (bounded async in production)
  config/routes.rb      Route definitions
  spec/                 RSpec test suite
workers/       Node + TypeScript + Playwright automation worker
  src/index.ts    Worker entrypoint
  src/worker.ts   Task execution loop
  src/safety.ts   Unknown/sensitive-field gating
  src/types.ts    Shared task/payload types
  src/config.ts   Worker configuration
  src/ats/        Per-ATS form-fill logic
deploy/        Root-context Railway Dockerfiles (railway-web.Dockerfile: Node build -> Caddy)
docs/          Project docs and task queue
  INDEX.md        Documentation navigation map
  PRD.md          Product requirements and scope
  ARCHITECTURE.md System topology and boundaries
  CONVENTIONS.md  Coding standards and patterns
  DECISIONS.md    Architectural decision log
  ENV_VARS.md     Environment variable matrix
  PRODUCTION_SETUP.md Production setup runbook and non-secret live integration facts
  TESTING.md      Test strategy and inventory
  workboard.json  Canonical task queue
  workboard.schema.json JSON Schema for task queue
  workboard.md    Workboard field definitions and usage rules
initial_plan.md  Authoritative original build plan
README.md      Repository overview
.claude/       Claude harness config
  skills/      Synced skills (do not edit here — edit source in ag.dev), except the
               repo-local apply-session skill (also mirrored in .agents/ and .codex/)
.apply-session/  Gitignored local apply-session data: standing answers, CV, cover letters, screenshots
```

Docs navigation: [`docs/INDEX.md`](docs/INDEX.md)

---

## Architecture

- Rails (`api/`) is the single source of truth: it owns all data, LLM orchestration (OpenRouter), background jobs, Resend inbound webhooks, web-push dispatch, and worker dispatch.
- The web service (`web/`, React PWA behind Caddy) is app-shell + `/api` and Resend webhook reverse proxy only. It holds no business logic and no database access.
- The browser only ever talks to the `web` origin. `/api/*` and the Resend inbound webhook path are proxied server-side to Rails over Railway's private network — no CORS, and Rails has no public domain.
- Database schema changes happen exclusively through Rails migrations. Never alter tables directly.
- Sensitive resume/profile fields are encrypted at rest with Active Record Encryption.
- Configuration is read from environment variables only. No hardcoded URLs, keys, or model names.
- The worker (`workers/`) executes only pre-approved structured submit tasks and pauses/fails safely on unknown or sensitive fields.

Full topology, component responsibilities, data flow, and deployment targets: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)

**Frontend migration complete (RESOLVED-24, 2026-09-14):** Go was removed; `web/` is the Vite +
React + TypeScript app. `app.css` and class names are verbatim from the Go build; styling upgrades
are the `UI-*` chain. Migration record: [`docs/GO_MIGRATION.md`](docs/GO_MIGRATION.md).

---

## Code Style & Constraints

### Never

- Never commit secrets or credentials.
- Never bulk-rewrite `docs/workboard.json`; use targeted edits only.
- Never put business logic in the web frontend, its Caddy server, or the worker — all logic and data live in Rails.
- Never auto-submit an application without explicit per-application user approval.
- Never auto-answer unknown or sensitive fields (legal, demographic, salary, disability, sponsorship, identity) unless the user explicitly provided and approved those answers.
- Never store sensitive resume/profile fields unencrypted.
- Never auto-send LinkedIn messages; outreach is prefilled for manual sending only.
- Never retry a write to Rails automatically; a replayed write can re-dispatch a trusted submit.

### Always

- Always run the fast verification suite before marking a task done.
- Always update relevant `docs/` files when behavior changes.
- Always prefer deterministic scripts over LLM calls where input formats are predictable (ATS detection, known-sender email parsing, route ranking, supported-ATS form fill).
- Always return an auditable worker status (screenshots and logs) for every submit attempt.
- Always keep the frontend same-origin by routing through the `/api` proxy.
- Always update the relevant `docs/` file in the same commit as a behavior change.

### Patterns

- API endpoints live under the `/api` namespace in `api/config/routes.rb` and controllers in `app/controllers/api/`.
- Background work goes through Active Job classes in `app/jobs/`, not inline in controllers;
  production uses a bounded in-process async adapter for low idle memory.
- Worker tasks flow through `src/safety.ts` gating before any form interaction; per-ATS logic lives in `src/ats/`.

Full convention guide: [`docs/CONVENTIONS.md`](docs/CONVENTIONS.md)

---

## Maintaining Docs

Docs must stay current with the code. Update the relevant doc in the **same commit** as
the code change — never defer a doc update to a follow-up task.

| What changed | Doc to update |
|---|---|
| System topology, services, auth, data flow, deployment | [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| Coding pattern, naming rule, or never/always constraint | [`docs/CONVENTIONS.md`](docs/CONVENTIONS.md) |
| Env var added, removed, renamed, or changed | [`docs/ENV_VARS.md`](docs/ENV_VARS.md) |
| New architectural question raised | [`docs/DECISIONS.md`](docs/DECISIONS.md) — add OPEN-XX |
| Architectural decision resolved | [`docs/DECISIONS.md`](docs/DECISIONS.md) — move to Resolved |
| Test file added, removed, or pattern changed | [`docs/TESTING.md`](docs/TESTING.md) |
| Product scope, users, or success criteria changed | [`docs/PRD.md`](docs/PRD.md) |
| Any doc added, removed, renamed, or moved | [`docs/INDEX.md`](docs/INDEX.md) — always |
| Constraint or gotcha discovered during a task | This file (`AGENTS.md`) — append to Discoveries |
| Frontend migration status, scope, or decision | [`docs/GO_MIGRATION.md`](docs/GO_MIGRATION.md) |

**Rule:** If a section in `AGENTS.md` summarizes something, and the full doc changes, update
both the summary here and the full doc in the same commit.

---

## Workboard

The canonical task queue is `docs/workboard.json`.
Schema and usage contract: [`docs/workboard.md`](docs/workboard.md).
Machine validation schema: [`docs/workboard.schema.json`](docs/workboard.schema.json).

Use the `/query-workboard` skill to inspect it. Use the `/start-task` skill to execute
a task end-to-end. Never dump the full board into context — use targeted `jq` queries.

A task is startable when:
- `status == "todo"`
- `blocked_by` is empty or missing
- all `depends_on` tasks have `status == "done"`

Targeted edit rules:
- Never rewrite the full `workboard.json`.
- Only update the status fields of the task currently being worked.
- Roll back `in_progress → todo` if blocked mid-task and unresolved.

---

## Agent Workflow

Standard task cycle for this project:

1. Read this file (`AGENTS.md` / `CLAUDE.md`) at the start of every session.
2. Run `/query-workboard` to find the next startable task.
3. Run `/start-task` to execute it (reads docs, implements, verifies, updates board).
4. Update this file if you discovered a constraint, pattern, or pitfall worth encoding.
5. Commit changes. Summarize: what was done, what was skipped, what is next.

For multi-task runs: `/ralphloop start-task iterations:N`.

Skills are sourced from ag.dev and synced into `.claude/skills/`.

### Stopping Conditions

Stop and report (do not continue) when:
- No startable task exists (all are blocked or done).
- A verification command fails and the fix is not obvious.
- An irreversible action (migration, destructive write, external publish) is required
  and the task does not explicitly authorize it.
- Before any real trusted-submit run that lacks explicit per-application user approval.
- When a worker task encounters unknown or sensitive fields (legal, demographic, salary, disability, sponsorship, identity).
- Before introducing Redis/Sidekiq (OPEN-01) without explicit owner instruction. (The auth/session model is resolved — RESOLVED-14: shared-secret session cookie + worker bearer token.)
- Before sending a real web-push notification or incurring real LLM spend in a test context. (Waunder sends no outbound email — Resend is inbound-only.)

---

## Debugging & Gotchas

- `web/Caddyfile` reads `API_INTERNAL_URL` to proxy `/api/*` and `/webhooks/resend/inbound`, preserving the browser's `Host` header (Go used to rewrite it). In local dev, Vite's `server.proxy` does the same from `API_INTERNAL_URL` (default `http://localhost:3000`).
- Caddy listens on `$PORT` (container default 8080; Vite dev uses 8000) with automatic HTTPS off, since Railway terminates TLS.
- Keep `web/public/app-worker.js` deployed forever: it retires go-app's cache-first service worker on devices that have not opened the app since cutover.
- There is no staging environment: only Production (Railway) and local dev.

---

## Environment Variables

Names agents commonly need (no values here): `API_INTERNAL_URL` (Rails base URL for the web
proxy), `PORT` (web Caddy port, container default 8080), `OPENROUTER_*` (LLM gateway + `OPENROUTER_MODEL`),
VAPID keys (web push), Active Record Encryption keys, auth secrets (`APP_SHARED_SECRET`,
`SESSION_SECRET`, `WORKER_SERVICE_TOKEN`), `RESEND_WEBHOOK_SECRET` (inbound email), `DATABASE_URL`,
`ACTIVE_JOB_MAX_THREADS` (low-cost queue concurrency), and a conditional `REDIS_URL` (only if a
resident durable queue is introduced — see OPEN-01).

See [`docs/ENV_VARS.md`](docs/ENV_VARS.md) for the canonical variable and secret matrix.

---

## Testing

Before marking any task done, run the fast checks for the service you changed: `cd api &&
bundle exec rspec` and `cd api && bin/rubocop` for Rails; `cd workers && npm test` and `npm run
typecheck` for the worker; `cd web && go test ./...` and `go vet ./...` for the web service;
`cd client && npm test`, `npm run typecheck`, `npm run lint`, and `npm run build` for the
shadow frontend.

Full test strategy, file inventory, and patterns for writing new tests: [`docs/TESTING.md`](docs/TESTING.md)

---

## Deployment

Deployment target is Railway: three services (`web`, `api`, `worker`) in one project plus
managed PostgreSQL, communicating over Railway's private network. There is no staging — only
Production and local dev. Agents must not deploy or perform irreversible production actions
(migrations against production, destructive writes, external publishes) unless a task explicitly
authorizes it.

---

## Living Document

This file is a running notebook of agent discoveries. After each task cycle, update
this file if you found:

- A constraint that would have saved time if it were written here.
- A debugging tip that resolves a non-obvious failure.
- A pattern that should be followed for consistency.
- A "never do X" rule that emerged from a near-miss.

Append under `## Discoveries` below. Keep each entry to 2–3 sentences with a date.
Do not reorganize or rewrite existing entries — append only.

```
### YYYY-MM-DD — <short title>
<What you found and why future agents working here should know it.>
```

---

## Discoveries

Agents: append new discoveries here after each task cycle, one entry each, using the
`### YYYY-MM-DD — <short title>` format described above. Append only; do not rewrite existing
entries.

### 2026-06-09 — Rails encryption init output
`bin/rails db:encryption:init` emits nested `active_record_encryption` YAML keys (`primary_key`,
`deterministic_key`, and `key_derivation_salt`), not the uppercase env var names. Redirect the
command to a private temp file and map those keys into `ACTIVE_RECORD_ENCRYPTION_*` values without
printing the generated secrets.

### 2026-06-09 — Railway blank variable writes
`railway variable set KEY --stdin --skip-deploys` fails when stdin is empty. During provisioning,
set only populated values and explicit Railway references; leave blank optional `.env` keys unset
until real integration secrets exist.

### 2026-06-09 — Rails JSON default validations
Rails `presence` validation treats empty JSON arrays and objects (`[]`/`{}`) as blank. For JSONB
columns that default to empty payloads, validate the Ruby shape (`Array`/`Hash`) instead of
requiring presence.

### 2026-06-09 — Svix Ruby verified payload keys
The `svix` Ruby gem verifies Resend webhook signatures against the raw request body, but the
verified JSON payload may come back with symbol keys. Normalize the verified event with
`deep_stringify_keys` before checking Resend fields like `type`, `id`, and `data`.

### 2026-06-10 — Inbound parse fallback flag without a migration
Inbound email parsing flags LLM fallback by writing a `parse_result` object into the existing
`inbound_emails.raw_payload` jsonb (no schema change), keeping the raw content persisted. Service
objects under `app/services/inbound_email_parsers/` autoload via Zeitwerk — do NOT add
`require_relative` between them or you get "already loaded" / redefinition errors; rely on the
namespace-matching path (`linked_in.rb` → `InboundEmailParsers::LinkedIn`).

### 2026-06-10 — ApplicationRoute schema already complete; no migration for ROUTE-01
The `application_routes` table already ships every column route resolution needs (`route_type`
default `unknown` + check constraint, `route_confidence` decimal(4,3) range constraint,
`recommended_route`, `application_url`, `canonical_posting_url`, `source_url`), so deterministic
resolution (`ApplicationRouteResolver`) needs no migration. Note `route_type` uses the
`*_easy_apply`/`*_apply` enum values (`linkedin_easy_apply`, `indeed_apply`, `glassdoor_apply`),
while `recommended_route` is a separate free string capturing *how* to apply (`direct_ats`,
`job_board_apply`, `manual`). Resolution is hooked into `InboundEmailParser#persist` right after
JobPost creation.

### 2026-06-10 — JobPost scoring fields already exist; no migration for LLM-02
The `job_posts` table already has every scoring column (`summary`, `match_score` with a 0–100
check constraint, `relevant_requirements`/`missing_requirements`/`red_flags` jsonb arrays,
`resume_alignment_notes`, `application_strategy`, `scoring_status` default `pending`, `scored_at`),
so `JobScorer`/`ScoreJobPostJob` needed no migration. `scoring_status` is a free string column —
the values in use are `pending` (set at ingest), `scored`, `skipped` (no API key), and `failed`
(client error). The repo has no FactoryBot; job/service specs build records with plain
`Model.create!` and inject a mocked client via the `client:` keyword (mirroring the
OpenrouterClient fake-transport seam).

### 2026-06-10 — Resume ingested from the portfolio's JSON Resume, not parsed from PDF
The resume's source of truth is the external `My_Portfolio` repo, which maintains a JSON Resume
(`src/data/resume.json`) and pushes it + the exported `cv.pdf`/`CV_AG.md` to `POST /api/profile/resume`
on every export (`scripts/sync-resume.js` → `npm run sync:resume`). `ResumeJsonImporter` maps it
deterministically (no LLM/OCR) into the singleton `Profile` + a primary `ResumeDocument`; the JSON is
`parsed_structure`, markdown is `raw_text`, PDF is an Active Storage attachment (`has_one_attached
:file`). Active Storage was NOT installed before this — run `bin/rails active_storage:install` + migrate
(done). The ingest reuses the shared-secret session (the portfolio logs in via `POST /api/session`),
so no new auth surface. Profile reads expose encrypted PII as presence flags only, never the raw value.
Cross-repo: changes to `My_Portfolio` are documented in ITS docs (ENV_VARS/ARCHITECTURE/Discoveries) too.

### 2026-06-10 — OpenrouterClient uses stdlib net/http (no Faraday/HTTParty in bundle)
The api/ Gemfile has no HTTP client gem, so `OpenrouterClient` uses stdlib `Net::HTTP`. Tests must
not hit the network: the client exposes an `http:` transport seam so specs inject a fake transport
returning canned responses — there is no WebMock/VCR in this repo. Class name is `OpenrouterClient`
(Zeitwerk-cased from `openrouter_client.rb`). The route-resolver determinism spec was updated to
assert `OpenrouterClient` is never `.new`'d rather than asserting the constant is undefined.

### 2026-06-10 — Active Record Encryption was unwired until DATA-03
The `ACTIVE_RECORD_ENCRYPTION_*` env vars existed in `.env` but Rails read none of them (no dotenv
gem, `.env` not auto-loaded, keys not in credentials). `config/initializers/active_record_encryption.rb`
now maps those env vars into `config.active_record.encryption` and provides fixed non-secret
fallback keys in the test env so the suite is hermetic. To encrypt a JSON field, store it in a
`text` column with `serialize :col, coder: JSON` declared *before* `encrypts :col` — encrypting a
`jsonb` column fails because ciphertext is not valid JSON. Verify encryption-at-rest in specs by
selecting the column via raw SQL and asserting the plaintext is absent.

### 2026-06-10 — ApplicationDraft autofill payload mirrors the worker, not the ATS form
The `application_drafts.autofill_payload` jsonb is worker-shaped (`application_id`, `ats`,
`apply_url`, `answers: [{field, value}]`, optional `resume_ref`), matching `workers/src/types.ts`
`ApplicationTask`. `ats` is the worker `AtsKind` (`greenhouse`/`lever`/`ashby`/`linkedin_easy_apply`),
NOT every `ApplicationRoute#route_type` — `ApplicationDraftGenerator::ATS_BY_ROUTE_TYPE` maps only
those four and falls back to `"manual"` for everything else (workday, unknown, job boards). Profile
contact/URL fields are merged into `answers` deterministically (never via the LLM), and the system
prompt instructs the model to OMIT sensitive questions so they never reach the payload. The generator
creates no draft and never raises when no API key is configured (returns a `skipped` Result).

### 2026-06-11 — Use ::Application in API controllers
The Rails domain model is named `Application`, which can be ambiguous from controller/request
contexts because Rails also has application-level helpers. In API controllers that load job
applications, reference the model as `::Application` to avoid accidentally resolving through the
Rails app object.

### 2026-06-11 — Worker report API metadata follows Rails params coercion
`Api::WorkerTasksController#report` stores worker screenshots/logs directly as audit arrays, but
JSON-ish metadata submitted as normal Rails request params may have scalar values coerced to
strings in request specs. Assert metadata keys/values the way Rails receives them unless the
endpoint is explicitly changed to parse a raw JSON body.

### 2026-06-11 — ATS handler registration avoids top-level await cycles
Worker ATS handlers import the registry from `workers/src/ats/registry.ts`; `workers/src/ats/index.ts`
then imports handler modules for side-effect registration and re-exports registry helpers. Do not
register handlers by dynamically importing from `index.ts` with top-level await, because Node's test
runner can exit with an unsettled top-level await cycle.

### 2026-06-12 — Web Push uses the `web-push` gem behind a transport seam
PUSH-02 added the `web-push` gem (3.1.0; pulls in `jwt`/`openssl`) — the first real push dependency.
`WebPushDispatcher` wraps `WebPush.payload_send` in a `WebPushTransport` and exposes a `transport:`
seam (same pattern as `OpenrouterClient`'s `http:`) so specs inject a fake transport and never send a
real push. Live sends are guarded behind `VAPID_PUBLIC_KEY` + `VAPID_PRIVATE_KEY` presence (no key or
no subscriptions ⇒ `skipped` Result, no raise). Dead endpoints raise `WebPush::ExpiredSubscription`/
`InvalidSubscription` and are pruned; that error's `.new(response, host)` reads `response.body`, so a
test double must stub `code`/`message`/`body`. `DailyDigestBuilder` reads only already-scored JobPosts
(never calls the LLM); the recurring schedule lives under the `production:` key in
`config/recurring.yml` (`DailyDigestJob`, `every day at 8am`).

### 2026-06-12 — Outreach generation is synchronous (controller), unlike scoring/drafts
CONTACT-01's `OutreachDraftGenerator` runs inline in `Api::OutreachDraftsController#create` (no
ActiveJob), because the client wants the draft back in the response. It mirrors
`ApplicationDraftGenerator`'s OpenRouter seam (`client:` kwarg, `OpenrouterClient::MissingApiKeyError`
⇒ skip), but the controller maps `skipped`⇒`503 llm_unavailable` and `failed`⇒`502 generation_failed`
so the caller learns the LLM is unavailable rather than getting a silent no-op. Specs stub
`OpenrouterClient.new` (not a `client:` injection, since the controller builds it) to a fake
responding to `complete_json` — never hits the network and never sends the message anywhere. Routes
are nested: `contact_candidates` under `job_posts`, `outreach_drafts` under `contact_candidates`.

### 2026-06-12 — go-app render tests fire OnPreRender, not OnMount; load data in both
The go-app `app.NewTestEngine()` harness runs in server mode (`app.IsServer == true`), so it invokes
`OnPreRender` — NOT `OnMount`. Data screens that fetch on entry must implement BOTH `OnMount` (live
client/WASM) and `OnPreRender` (SSR + tests) calling the same `load`. `engine.ConsumeAll()` drains the
`ctx.Async` goroutine and its `ctx.Dispatch`, so async fetches settle before `app.PrintHTML(&sb, c)`
(`PrintHTML` takes `(w, ui)` and returns nothing; there is no `NewClientTester`). `app.Context` embeds
`context.Context`, so pass `ctx` itself where a `context.Context` is needed (capture
`reqCtx := ctx.Context` before `ctx.Async`) — there is no `ctx.Context()` method. Component re-renders
use `ctx.Update()`, not a `compo.Update()`. WEB-02's screens fetch through a `components.RailsClient`
interface (mock in tests; `httpRailsClient` over stdlib net/http maps to browser fetch in WASM) and
target `GET /api/job_posts`, `GET /api/job_posts/:id`, `GET /api/digest` — read endpoints Rails does
NOT yet expose (only the write/auth surface exists), so those are a pending API-side contract.

### 2026-06-13 — go-app OnClick handlers aren't directly testable; split the body out
The public `app.TestEngine` (from `app.NewTestEngine()`) exposes only `Load`/`ConsumeNext`/
`ConsumeAll` — there is NO way to obtain an `app.Context` to invoke an `OnClick(handler)` from a
test, and `app.PrintHTML` spins up its own engine that re-runs `OnPreRender` (resetting any
post-action state, e.g. it flips a data screen back to `loadLoading` and hides content gated on
`loadDone`). To test an explicit user action (WEB-03's approve+submit), extract the action body
into a plain method that takes a `context.Context` (`doSubmit(ctx)`) plus a pure state-applier
(`applySubmitResult(res, err)`); the `OnClick` handler stays a thin `ctx.Async`/`ctx.Dispatch`
wrapper around them. Tests then call the plain method directly and assert on component state and
the label helpers, and render submit-state chrome via `PrintHTML(r.renderSubmit())` (a sub-UI,
not the whole component, to dodge the OnPreRender reset). The "never submit on mount" safety rule
is covered by asserting the mock's submit-call count is 0 after a full `renderHTML` lifecycle.

### 2026-06-13 — go-app render assertions must match HTML-escaped text; share Push mock
WEB-04's `PushToggle` reuses the WEB-03 pattern (`OnClick` → thin `ctx.Async`/`ctx.Dispatch` over a
plain `doSubscribe(ctx)`/`doUnsubscribe(ctx)` + pure `applySubscribe`/`applyUnsubscribe` appliers),
so the subscribe/unsubscribe flows are unit-tested with no engine and the "never auto-subscribe on
render" rule is asserted by a 0 subscribe/persist count after a full `renderHTML` lifecycle. Two
gotchas: (1) `app.PrintHTML` HTML-escapes apostrophes (`aren't` → `aren&#39;t`), so render-substring
assertions must avoid raw apostrophes or match an escape-free fragment. (2) The browser Push API
mock (`mockPusher`, implementing `PushSubscriber`) lives in `push_test.go` but is also used by
`profile_test.go` (ProfileView embeds a PushToggle) — keep one shared mock in the package, not one
per file, to avoid duplicate-type redefinition.

### 2026-06-13 — go-app Textarea has no Value(); clipboard via app.Window() JS shim
WEB-05's `ContactsView` reuses the action-handler split (`OnClick` → thin `ctx.Async`/`ctx.Dispatch`
over a plain `doGenerate(ctx, idStr, tmpl)` + pure `applyGenerateResult`), and asserts the
manual-send-only rule with a 0 `GenerateOutreach` count after a full `renderHTML` lifecycle plus a
"no send affordance in the rendered HTML" test. Two go-app gotchas: (1) `app.HTMLTextarea` has NO
`.Value()` method (unlike `app.HTMLInput`) — set its content with `.Text(...)` or the build fails.
(2) For browser clipboard copy use `app.Window().Get("navigator").Get("clipboard")` guarded by
`.Truthy()` then `.Call("writeText", text)`; on the server/SSR + test build go-app's JS shim makes
this inert (no real DOM), so render tests exercise the copy handler safely and the WASM build still
compiles. Per-candidate generate state is held in a `map[int]*outreachGen` keyed by candidate id,
lazily created via a `genFor(id)` helper so `renderContact` and the handlers share one instance.

### 2026-06-13 — Manual entry form mirrors the existing do*/apply* + trim-only client pattern
WEB-06's `components.ManualEntry` posts to the existing MANUAL-01 `POST /api/job_posts` via a new
`RailsClient.CreateJobPost(ctx, ManualJobInput)` (request wrapped as `{job_post: {...}}`, response
read from `{job_post: {...}}`). The web layer does ONLY a "URL or text present" client hint and
trims fields before sending — all real validation (HTTP(S)-URL check), normalization, route
resolution, and scoring stay in Rails. The new `CreateJobPost` mock method goes on the shared
`mockClient` in `jobs_test.go` (one mock for the whole package), and the click handler body is
extracted into a context-only `doSubmit` + pure `applyCreateResult` so it is unit-testable without
the go-app engine. Route `/jobs/new` is added before the `^/jobs/\d+$` regexp route — exact routes
win over regexps and "new" is not `\d+`, so no collision.

### 2026-06-17 — Resend webhook reaches Rails through the web proxy
Rails remains private in production, so the public Resend webhook URL must use the `web` service
domain at `/webhooks/resend/inbound`. `web/main.go` proxies that exact path to `API_INTERNAL_URL`
alongside `/api/*`; do not add a public Railway domain directly to `api` just for Resend.

### 2026-06-17 — Production multi-db config must explicitly use DATABASE_URL
The Rails production `database.yml` has primary/cache/queue/cable entries, so Railway's
`DATABASE_URL` was not being applied implicitly at boot and Rails tried a local Postgres socket
during `db:prepare`. Keep `url: <%= ENV["DATABASE_URL"] %>` on the shared production base config
unless the app is deliberately split across separate managed databases.

### 2026-06-17 — UI handoff is reference-only except CSS/assets
The frontend design handoff lives at `reference/design_handoff_waunder_css/` and targets the
existing go-app class names. Do not copy the static wrapper HTML into the app; ship styling through
`web/web/app.css` loaded by `app.Handler.Styles`, and self-host fonts or use system fallbacks for
the offline-tolerant PWA shell.

### 2026-06-18 — app.Handler.Styles wired; server tests of it need a registered route
WEB-07 copied `reference/design_handoff_waunder_css/app.css` to `web/web/app.css` and added
`Styles: []string{"/web/app.css"}` to the `app.Handler` built by a new `newAppHandler()` helper in
`web/main.go` (extracted from `main()` so it's directly testable). Dropped the reference file's
live `@import url("https://fonts.googleapis.com/...")` for Hanken Grotesk and its mention in
`--font-sans` — STYLE_GUIDE.md/CONVENTIONS.md call for a self-hosted WOFF2 or system fallback for
the offline-tolerant PWA shell, and no WOFF2 asset was added in this pass, so `--font-sans` now
lists only the system-font fallback stack. Gotcha: `app.Handler.ServeHTTP` 404s on any path unless
`routes.routed(path)` is true, i.e. an `app.Route(...)` was registered for it — this registration
normally happens in `main()` before `RunWhenOnBrowser()`, so a server test that builds the handler
directly (e.g. `httptest.NewServer(newAppHandler())`) must also call `app.Route("/", ...)` itself
(it's a process-global, idempotent for an already-registered path) before hitting `GET /`, or every
request 404s and the rendered `<link rel="stylesheet">` markup never appears in the body.

### 2026-06-18 — WEB-09 styling gap audit: diff emitted classes against app.css, don't eyeball screens
To find every go-app class lacking an intentional style for WEB-09, grep all `.Class("literal")`
call sites across `web/components/*.go` (covers `app.Foo().Class("x")` and chained
`.Class("x").` on the next line — both patterns appear) into a sorted unique list, then diff
against `web/web/app.css` selectors; `class` *variables* passed into shared helpers
(`requirementList(heading, class string, ...)`, `answerList`, `textField`) are call-site
literals already covered by the same grep, so no special-casing needed. The only real gaps were
the three empty-feed states (`.digest-empty`/`.job-list-empty`/`.contacts-empty` — JobList,
DigestView, ContactsView all render an empty-state `<p>` when their slice is length 0, but no
rule existed) and the still-reachable `InstallGuide` block (`Home` renders it directly off `/`;
`.install-guide`/`.enable-notifications`/`.install-status` had zero coverage). Resume-meta list
items (`.profile-resume-title/-status/-file`) and `.contact-outreach-error` looked "missing" by
exact-class grep but already inherit from a parent/group selector (`.profile-resume-meta li`,
the shared error-message selector list) — verify inheritance before adding a redundant rule.

### 2026-06-18 — Digest/jobs/login screens already matched the reference; one real focus-ring gap
WEB-10's comparison pass found the digest/jobs/login markup and CSS already byte-identical to the
reference handoff for row rhythm, score pills, mobile/desktop spacing, and the auth-error/empty
states (verified by proxying the live PWA through a throwaway local mock JSON server via
`API_INTERNAL_URL` and screenshotting with the `playwright` package already vendored in
`workers/node_modules`, since the MCP Playwright tool requires a browser extension not present in
this environment). The one real, reproducible gap: the global `:focus-visible { box-shadow:
var(--focus-ring); }` rule renders the sage-tinted ring almost invisible against the sage-filled
primary buttons (e.g. `.login-submit`) because ring and fill share the same hue/lightness family —
confirm with `getComputedStyle` + a `page.keyboard.press('Tab')` walk, not a same-frame screenshot
right after `.focus()`, since the box-shadow has a 140ms transition and an immediate screenshot
under-reports it. Fixed narrowly for `.login-submit:focus-visible` with a two-layer ring (light
inset + darker sage outer) rather than touching the shared button selector group, since the other
primary buttons it's grouped with (manual entry, draft submit, profile save, outreach generate,
push enable) belong to WEB-11/12/13's scope, not WEB-10's files list.

### 2026-06-18 — Hanken Grotesk self-hosted as one variable-font WOFF2
WEB-08 self-hosted Hanken Grotesk at `web/web/fonts/hanken-grotesk.woff2` (latin subset) and
added a single `@font-face { font-weight: 400 700; }` in `web/web/app.css`, because Google Fonts
serves Hanken Grotesk as a **variable font**: requesting the `css2` family endpoint for distinct
static weights (400/500/600/700) returns the *same* underlying woff2 URL for the latin subset
for every weight — the file itself encodes the full weight axis, so one file covers all four
tokens correctly (confirmed via `file` reporting a valid WOFF2/TrueType blob, not a per-weight
duplicate-name bug). No `Gemfile`/`go.mod`/`package.json` change was needed: go-app's `app.Handler`
already serves the whole `./web` directory tree under `/web/` by default (no embed directive, no
explicit static route registration needed for new files dropped under `web/web/`), so
`web/web/fonts/hanken-grotesk.woff2` is reachable at `/web/fonts/hanken-grotesk.woff2` with zero
`main.go` changes. `--font-sans` now lists `"Hanken Grotesk"` first with the system stack retained
as the fallback for the brief load window / asset-unavailable case, satisfying STYLE_GUIDE.md's
"self-hosted WOFF2 ... or documented system-font fallback" guidance with both layered together.

### 2026-06-18 — job-detail/draft-review markup already matched reference; CSS had one real gap
For WEB-11, rendering the reference `screens/job-detail.html`/`draft-review.html` fixtures
through the *production* `web/web/app.css` (via a local static server + a cached Playwright
Chromium binary, since the `mcp__playwright__browser_*` tools require a Chrome extension not
installed in this sandbox — point `chromium.launch({ executablePath, args: ['--no-sandbox'] })`
at `~/.cache/ms-playwright/chromium-<rev>/chrome-linux64/chrome` directly instead) showed pixel
parity with the reference screenshots already, since WEB-09/WEB-10 had carried this CSS over
essentially verbatim. The one real gap found by stress-testing long LLM-generated text (an
unbroken token with no spaces, e.g. a bare URL) was that `.job-summary`/`.job-alignment` etc. had
no wrap protection and overflowed the card horizontally at mobile width — fixed with a base-reset
`overflow-wrap: break-word` on `p,li,h1,h2,span` (see STYLE_GUIDE.md). Stress-testing the literal
*static* button/link text (`.job-route-link`, `.job-contacts-link`) with a fake long URL was a
red herring: those components render fixed labels ("Open application"), never the raw URL, so
only `.draft-autofill-url` (which renders the URL itself as link text) needed `word-break`.

### 2026-06-18 — PushToggle's OnMount/OnPreRender clobbers a hand-set test state via the mock pusher
For WEB-12, a render test that constructs `&PushToggle{state: pushOn, ...}` and calls the shared
`renderHTML` helper does NOT show the "on" markup: `start()` (wired to both `OnMount` and
`OnPreRender`) unconditionally calls `refresh()`, which re-derives state from
`t.Pusher.CurrentEndpoint()` — with a zero-value `mockPusher{}` that's `supported: false`, so it
overwrites the hand-set state to `pushUnsupported` before `Render()` ever runs. To unit-test a
specific render branch of a component whose `OnMount`/`OnPreRender` re-fetches state, call the
pure render helper (`renderPushControl(toggle)`) directly and pipe it through `app.PrintHTML`,
bypassing the engine/lifecycle entirely (mirrors the WEB-03/WEB-04 "render a sub-UI, not the
whole component" pattern for dodging the OnPreRender reset). Also added a shared quiet
status-pill idiom (success-soft tint, `--radius-pill`, `--text-xs`) for "fact" indicators next to
an action control — `.profile-resume-status-{parsed,pending}` and `.push-toggle-status-on` —
distinct from the existing score/route pill (sage-soft) and error/success message pills.

### 2026-06-18 — Manual entry/contacts CSS was already a pixel-exact reference copy; the real gap was textareas
WEB-13 found that `web/web/app.css`'s `.manual-entry-*`/`.contact-*`/`.contact-outreach-*` rules
(input sizing, focus rings, error/success panels, contact cards, outreach draft wells, copy
button) were already byte-for-byte identical to `reference/design_handoff_waunder_css/app.css`
for these selectors — WEB-07's wholesale stylesheet copy covered them completely, and the Go
markup classes in `manual_entry.go`/`contacts.go` already matched the reference HTML 1:1. The one
real gap: WEB-11's global `overflow-wrap: break-word` reset only targets `p`/`li`/`h1`/`h2`/`span`,
which never reaches `<textarea>` — so `.manual-entry-text` (pasted posting text) and
`.contact-outreach-template`/`.contact-outreach-message` (generated outreach drafts) needed the
same rule applied directly to stay wrap-safe on mobile for an unbroken long token (e.g. a pasted
URL). When a styling task's CSS/markup diff against the reference comes back empty, check
non-`p/li/h1/h2/span` text containers (textareas, inputs) before concluding there is nothing to do.

### 2026-06-18 — Railway GitHub auto-deploy needs root-context Dockerfiles
Connecting the monorepo services to GitHub via `railway service source connect --repo AG9898/Waunder
--branch main` enables push-triggered deployments, but Railway's GitHub builds used the repo root
as Docker context even after service `rootDirectory` was set. Do not point GitHub deploys at
`api/Dockerfile`, `web/Dockerfile`, or `workers/Dockerfile` directly because those Dockerfiles
assume their service directory is the build context; instead use the root-context files under
`deploy/` and set each service's `RAILWAY_DOCKERFILE_PATH` to the matching
`deploy/railway-*.Dockerfile`.

### 2026-06-18 — Rails passphrase logging needs an explicit filter
Rails' default-ish `:passw` parameter filter does not match `passphrase`, so `/api/session`
requests logged the owner passphrase in production until `:passphrase` was added explicitly to
`api/config/initializers/filter_parameter_logging.rb`. When adding auth-like form keys, verify the
exact parameter name is filtered before running live login smoke tests.

### 2026-06-19 — Resend email.received has no top-level "id"; use the svix-id header
A live inbound test (real Resend `email.received`) revealed `Webhooks::ResendController#inbound`
was rejecting valid payloads with `KeyError` → 400 because it read `event.fetch("id")`, but
Resend's `email.received` body only has `created_at`/`data`/`type` — there is NO top-level `id`.
The unique, retry-stable identifier is the **`svix-id` request header** (Svix message id), which
now feeds `inbound_emails.event_id` (and makes Svix redeliveries idempotent via the
`[provider, event_id]` unique index). The old request spec passed only because its fixture
injected a fake top-level `id: "evt_123"`; the spec now mirrors the real body (no top-level `id`)
and asserts `event_id == svix-id`. When testing a webhook controller against a provider, verify
the fixture matches the provider's *actual* payload shape — a green spec can still mask a field
the provider never sends. End-to-end the Resend switch to `adenguo.com` works: DNS/MX, Resend
inbound, the web proxy, and Svix signature verification all succeeded; only this body-shape bug
was dropping the email.

### 2026-06-19 — Solid Queue/Cache/Cable schemas weren't provisioned in prod; in-Puma not enabled
With the webhook fix in place, the first real inbound `email.received` then 500'd on
`PG::UndefinedTable: relation "solid_queue_jobs" does not exist`: the `InboundEmail` row saved
(primary DB) but `ParseInboundEmailJob.perform_later` couldn't enqueue. Root cause: production
runs four databases (primary/cache/queue/cable), and `db:prepare` only loads a database's schema
when it *creates* that database — the Solid DBs have empty/absent `migrations_paths`
(`db/queue_migrate` etc. don't exist), so once they exist-but-empty `db:migrate` is a no-op and
`db/queue_schema.rb`/`cache_schema.rb`/`cable_schema.rb` never load. Fix: `api/bin/docker-entrypoint`
now, after `db:prepare`, loads each Solid schema through the *same named connection the app uses*
(`establish_connection(:queue)` etc., matching `config.solid_queue.connects_to`), guarded on the
marker table (`solid_queue_jobs`/`solid_cache_entries`/`solid_cable_messages`) so it's idempotent
and never drops data — and is robust whether the Solid DBs are separate or collapse onto the same
physical DB. Second gap: jobs still wouldn't *run* because Solid Queue only executes inside Puma
when `SOLID_QUEUE_IN_PUMA` is set (`config/puma.rb`), and the Railway `worker` service is the
Node/Playwright submit worker, NOT a Rails job runner — so `SOLID_QUEUE_IN_PUMA=true` is now set on
the `api` service (in-Puma is the right call for this single-user, no-Redis app). The entrypoint
guard also broadened to fire when the final arg is `server` (covers the `./bin/thrust ./bin/rails
server` CMD).

### 2026-06-22 — Resend webhook delivers no body; fetch it via the receiving API
The Resend `email.received` webhook payload contains only metadata — `from`/`to`/`subject`/
`email_id`/`attachments`, NO `text`/`html`. The original code stored `raw_payload: event` and the
parsers read the body from `data["text"]`/`["html"]`, which are always nil, so EVERY inbound email
extracted zero postings → flagged `needs_llm_fallback` → and that flag had no consumer, so 0
JobPosts were ever created from real email. Fixes (INBOUND pipeline): (1) `ResendInboundClient`
fetches the body via `GET https://api.resend.com/emails/receiving/{email_id}` with `RESEND_API_KEY`
(stdlib Net::HTTP behind an `http:` seam, `MissingApiKeyError` guard — same shape as
`OpenrouterClient`); `ParseInboundEmailJob#hydrate_body!` merges it onto `raw_payload["data"]`
before parsing. (2) `InboundEmailParser#select_parser` is now forward-aware — it matches the
envelope From AND any `From: ... <addr@domain>` in the forwarded body, because a forwarded/auto-
forwarded LinkedIn alert arrives with the forwarder's address as the envelope From. (3)
`InboundEmailLlmExtractor` is the actual `needs_llm_fallback` consumer — it asks the LLM for a
`{postings:[...]}` JSON list and materializes each (skips gracefully with no `OPENROUTER_API_KEY`,
idempotent on `llm_parsed`). (4) Both paths persist through the shared `JobPostMaterializer`
(dedupes by `posting_url`, so job retries / repeat alerts don't duplicate) and `ParseInboundEmailJob`
now enqueues `ScoreJobPostJob` for every created JobPost — previously inbound-created posts were
never scored (scoring was only wired into the manual `Api::JobPostsController`). To retrieve any
inbound body by hand: `resend emails receiving get <email_id>` (CLI), or `... receiving list`.

### 2026-06-22 — Real LinkedIn job-alert digests need order-agnostic parsing
The original LinkedIn parser assumed clean `linkedin.com/jobs/view/<id>` URLs with the layout
`title / Company·Location / URL`. Real LinkedIn job-alert **digest** emails don't match: they use
tracked `/comm/jobs/view/<id>` links, wrap them in `<...>`, pad with the `͏` (U+034F) filler char
and `[image: X]` alt lines, and order each posting block as `title / URL / "Company · Location"`
(URL BEFORE the pair). The rewritten `InboundEmailParsers::LinkedIn` anchors on the `Company ·
Location` line (a spaced middle-dot pair), takes the title from the nearest preceding text line,
and attaches the job id from the nearest `/jobs/view/(\d+)` link searching outward (handles URL
before OR after the pair, so it still parses the old/simple format too). The 6 job ids in a digest
also appear in the `originToLandingJobPostings=<id,id,...>` query param of the alert's search link —
a useful cross-check. Verified deterministically against a live forwarded digest: 6/6 postings with
correct title/company/location/canonical URL, no LLM. Scoring (ScoreJobPostJob → OpenRouter) is
still a separate step and the free-tier model (`google/gemma-4-31b-it:free`) was 429-rate-limited
during testing — ingestion now creates the JobPosts regardless.

### 2026-06-22 — OpenRouter free tier collapsed; default model moved off Gemma
The `google/gemma-4-31b-it:free` default became persistently 429 rate-limited (not transient — it
failed across the client's full retry/backoff), so every real inbound JobPost scored `failed`. A
live probe of OpenRouter's `/models` filtered to free (prompt+completion price 0) found most free
slugs now 404 (moved to paid) or 429; only `openai/gpt-oss-120b:free` (and `gpt-oss-20b:free`) were
responding. Default is now `openai/gpt-oss-120b:free` (env `OPENROUTER_MODEL` + code `DEFAULT_MODEL`
+ RESOLVED-17). It does NOT honor strict `response_format` json_object (returns the JSON as prose),
but `OpenrouterClient`'s parse-fallback extracts the first balanced JSON object, so `complete_json`
still yields a full scoring object — verified end-to-end (match_score 10–85 across 12 real posts).
`google/gemini-2.5-flash-lite` is the documented cheap *paid* fallback (works cleanly, ~cents/digest)
if the free tier degrades again. OpenRouter's free tier is volatile — re-probe `/models` when the
configured free model starts 429-ing rather than assuming a specific slug stays free.

### 2026-06-22 — LinkedIn has a SECOND native digest layout; parser now anchors on the job id
A real direct (non-forwarded) LinkedIn alert from `jobalerts-noreply@linkedin.com` uses a different
plain-text template than the forwarded one above: the `email_job_alert_digest_01` layout puts
`title / company / location` on THREE separate lines (no `Company · Location` middle-dot pair) and
prefixes the link with `View job: https://…/comm/jobs/view/<id>` (URL not at line start). The
pair-anchored parser matched the sender but extracted 0 → fell back to the LLM (which got 6/6, so it
*looked* fine in the JobPost feed but silently burned an LLM call). `InboundEmailParsers::LinkedIn`
is now re-anchored on the **job-view id** (`/jobs/view/(\d+)`), the only element common to every
template, with two passes over one token stream: pass 1 = the existing pair-anchored layout
(unchanged), pass 2 = id-anchored native layout (reads up to 3 text lines preceding each link as
location/company/title, nearest-first, bounded by the previous block's link so blocks don't bleed).
The tokenizer now also detects mid-line `View job:` URLs, drops `---` divider rules, drops promo
lines (`PROMO` regex: "This company is actively hiring", "N school alumni", header lines, "See all
jobs"), and guards `Company · Location` pairs against `http` so the footer unsubscribe/help line (a
` · ` separated pair of URLs) isn't mistaken for a posting. Verified against the REAL production
inbound #6 body: 6/6 deterministic, identical to the LLM result, no LLM call. Lesson: a known-sender
parser that matches the sender but returns 0 postings routes silently to the LLM — when adding/
extending a parser, test it against a real captured body of EACH template, not one hand-written
fixture.

### 2026-06-22 — Apply flow front-door + single-click approve+submit were the missing wiring
The trusted-submit back half (draft generator, `ApplicationSubmitDispatcher`, worker, ATS handlers)
shipped complete, but NOTHING created an `Application`, enqueued `GenerateApplicationDraftJob`, or set
`approved`/`approved_at` — so `/applications/:id` was unreachable and the job-detail "Apply" only opened
the external LinkedIn URL (the `renderRoute` "Open application" link). Wired it end-to-end: `POST
/api/applications` (`Api::ApplicationsController#create`, `{application: {job_post_id}}`) creates/reuses a
draft-status Application (idempotent: reuses the latest `draft`/`approved` one, re-enqueues draft gen only
when `application_draft` is nil) and the new `JobDetailView` Apply button navigates to the review screen.
Per RESOLVED-19 the submit endpoint is now **single-click approve+submit**: `#submit` marks the app
`approved`/`approved_at` (unless already `submitted`) before calling the dispatcher — the dispatcher's
supported-ATS + clean-payload gates remain the real safety boundary, so the controller-side approve is
safe. This flipped the old "rejects submit without approval ⇒ approval_required" request spec, which now
asserts a draft submit auto-approves and dispatches. `LINKEDIN_EASY_APPLY_ENABLED` is now `true` in
`api/.env` to include LinkedIn Easy Apply in trusted submit; **production must set it on the api+worker
Railway services too** (the dispatcher's `supported_ats` reads it at runtime; specs leave it default-false
so the greenhouse-only expectations are unaffected). Go side: `RailsClient.CreateApplication` + the
`do*`/`apply*` handler split (test via `doApply` directly; assert `createAppCalls==0` after a full render to
prove "never apply on mount").

### 2026-06-22 — Draft preview is an editable Rails-owned submit contract
`GET /api/applications/:id` now returns `draft_ready`, `autofill_warnings`, `failure_reason`, and
latest worker report context along with the worker-shaped `autofill_payload`; `PATCH
/api/applications/:id/draft` updates only reviewed `answers` and preserves Rails-owned ATS/apply
URL/resume metadata. Keep the PWA submit button disabled until the draft is ready and warnings are
clear, and remember the Rails dispatcher is still the final safety gate. The submit dispatcher's
age-sensitive regex must use `\bage\b`; a plain `age` alternative false-positives on fields like
`programming languages`.

### 2026-06-22 — Playwright image must exactly match the worker package
Railway worker crashes can come from a Playwright package/image mismatch before the code reaches the
normal task-report path (`chromium.launch` throws if the browser executable baked into the image is
for an older package). Pin `workers/package.json` and both worker Dockerfiles to the same Playwright
version, and keep `processTask` catching page-factory/browser-launch errors so Rails still receives a
failed worker report instead of the process crash-looping. Do not let `browser.close()` errors escape
either; cleanup failures should be appended to result logs so the worker can still POST the terminal
status.

### 2026-06-22 — Application tracker status is separate from worker status
`applications.status` remains the trusted-submit/worker lifecycle (`draft`/`approved`/`submitted`/
`paused`/`failed`), while the user-facing tracker uses `pipeline_status` plus optional
`pipeline_stage` (`applied` + `waiting` means submitted but awaiting a response). Manual tracker
changes (`PATCH /api/applications/:id/status`, `PATCH /api/job_posts/:id/application_status`) must
never enqueue worker jobs; successful submit/report syncs the tracker to applied/waiting, and
paused/failed worker reports sync it to needs_review.

### 2026-06-22 — Glassdoor parser rewrite + provider attribution surfaced to UI
Real Glassdoor "Jobs for You" alerts (incl. manually forwarded ones) use a `Company <rating> ★` /
title / location / salary / `Easy Apply` / age block ending in a `partner/jobListing.htm?...&jobListingId=<id>`
link on the `.ca` (or any) Glassdoor TLD — NOT the `title / Company — Location / URL` shape the old
`InboundEmailParsers::Glassdoor` assumed, and NOT `.com` only. The old parser matched the sender but
extracted 0 → silent LLM fallback (same trap as the LinkedIn digest). Rewrote it to anchor on the
job link, walk back to the nearest `★` company line (bounded by the previous block's link), and read
title/location/salary; kept a `legacy_block` fallback for the rating-less `Company — Location` layout
so the old synthetic spec still passes. Verified 5/5 against the REAL production body (IE 7) — anchor
on `jobListingId=` excludes the header `/Job/jobs.htm` search link. Also: (1) `ApplicationRouteResolver`
glassdoor matcher now includes `glassdoor.ca` (was `.com` + `.co.<tld>` only, so every `.ca` posting
resolved to `unknown`/manual). (2) Added a `compensation:` field through the `Base#posting` helper →
`JobPostMaterializer` → `job_posts.compensation` (Glassdoor carries salary; LinkedIn usually doesn't).
(3) Provider attribution now survives the LLM fallback: `InboundEmailLlmExtractor` sets `source` from
`parse_result["parser"]` (linkedin/glassdoor) instead of always "inbound_llm" — only truly unknown
senders stay "inbound_llm". (4) `source` (+ detail `compensation`) is now in the `Api::JobPostsController`
read serializers and rendered as an origin tag in the PWA (`SourceLabel` in web/components/client.go,
`.job-source` styles). NOTE: nothing here changes the apply flow — the user applies LinkedIn/Glassdoor
manually for now. Pre-existing 6 JobPosts labeled "inbound_llm" (all really LinkedIn) are NOT backfilled.

### 2026-06-22 — Color-coded score pills + self-hosted source brand logos
Match-score pills are now color-coded by band (`MatchScoreBand` in web/components/client.go →
`.job-score--high|mid|low|pending` classes): high ≥75 (success-soft), mid 50–74 (new
`--color-warning*` amber token), low <50 (danger-soft), pending = neutral sunken. The band class
owns the pill color in BOTH list/digest rows AND the job detail — so the base `.job-list-link
.job-score`/`.job-detail .job-score` rules had their hardcoded `background`/`color` REMOVED (every
pill always carries a band class now); leaving them set would have beaten the 0,1,0 band selectors
via the 0,2,0 `.job-detail .job-score` context rule. In the list grid the score pill moved from
`grid-row: 1 / span 2` (vertically centered, looked "floating") to `grid-row: 1` so it sits inline
with the title. This deliberately overrides the old STYLE_GUIDE rule "do not color-code match
scores" (updated in the same change at the user's request). Source origin pills now lead with the
official brand logo for LinkedIn/Glassdoor/Indeed, self-hosted as SVGs under `web/web/icons/`
(vendored from Simple Icons, brand hex baked into the path `fill` — NOT a live CDN, matching the
self-hosted-WOFF2 font policy; go-app serves `web/web/` under `/web/` so `/web/icons/*.svg` needs
no main.go route). NOTE: Simple Icons REMOVED `linkedin.svg` from its current set over a trademark
request — pull it from a pinned older release (used `simple-icons@9.21.0` via jsdelivr); glassdoor/
indeed are still in `develop`. Non-branded sources (manual ✍️, inbound/email 📧) use an emoji
marker via `SourceEmoji`; `SourceIconPath` returns "" for them. The shared `sourceIcon(source)`
helper in jobs.go renders logo-or-emoji-or-nothing and the source pill is `display:flex; gap` so
the marker sits inline before the label.

### 2026-06-22 — Applications tab: view selector + all-jobs table + header stats
`ApplicationsView` (web/components/applications.go) now has a segmented view selector toggling
the pipeline cards (`viewApplications`, default) and an all-jobs `.jobs-table` (`viewTable`) — an
in-app spreadsheet tracker rendering every JobPost via the existing `Jobs()` endpoint, each row
linking back to `/jobs/:id` (title link + trailing "View" link). The header pairs the title with a
top-right stats cluster (`.applications-stats`) showing the total for the active view (tracked
apps vs jobs). Jobs are fetched LAZILY on first table open (`showTable`→`loadJobs`), so the default
view costs no extra request — `view`/`jobs`/`jobsState` are separate from the applications
`state`, and OnPreRender's `load` only touches the applications state, so a render test can pre-set
`view: viewTable, jobsState: loadDone, jobs: [...]` and render `c.renderTable()` directly (the
draft/push "render a sub-UI" pattern) without the lifecycle resetting it. Reused the `do*`/`apply*`
split for the lazy load (`doShowTable`/`applyJobsResult`) so the fetch+state transition is
unit-testable without the go-app engine; mockClient gained `jobsCalls` to assert "no jobs fetch on
mount". The table reuses the feed's `.job-score--<band>` and source-pill idioms but needs its own
`.jobs-table .job-score`/`.job-source` shape rules (the feed pill shape is scoped to
`.job-list-link`/`.digest-link`/`.job-detail`, not the table). NOTE: wrapping the `<h1>` in
`.applications-header` broke the `.applications > h1` title selector — retargeted it to
`.applications-header h1`. GOTCHA (pre-existing, surfaced here): go-app renders element attributes
from a Go MAP, so attribute ORDER is nondeterministic across process runs (you can see
`selected="false"` land before/after `value` in one render). Any test asserting a multi-attribute
substring like `class="..." href="..."` is therefore flaky (~30% here) — assert each attribute
substring separately. Filtering/sorting for the table AND the main Jobs feed is documented as
planned but NOT implemented (PRD.md, STYLE_GUIDE.md).

### 2026-06-23 — Session cookie was browser-session-scoped; now 90-day persistent
The owner session cookie (`waunder_session`, signed `{"session"=>"owner"}` via `SESSION_SECRET`)
was set in `Api::BaseController#create_session_cookie!` with NO `expires`/`max_age`, making it a
browser-session cookie. On mobile the OS evicts the backgrounded PWA and drops session cookies, so
the user got auto-signed-out "after a while" — not a server-side TTL (the `MessageVerifier` cookie
never expires). Fix: set both `max_age:` and `expires:` to `AUTH_COOKIE_MAX_AGE` (90 days) — both,
because some mobile browsers honor one over the other. The cookie stays `httponly` + signed +
`secure` (prod), so a long lifetime doesn't weaken this single-user app. No worker/bearer change.

### 2026-06-23 — Native Glassdoor digests have rated AND unrated blocks; old parser produced garbage
The REAL auto-delivered Glassdoor alerts (`noreply@glassdoor.com`, subjects like "X at Y and N more
jobs in <city>… Apply Now.") use a native template the old parser silently mis-read: it MATCHED the
sender + extracted *something*, so it never fell back to the LLM, but produced garbage (title="Easy
Apply" / the salary, company="5d"/"9h"/"Just posted") — ~106 such rows in prod, most already scored
on junk. Two block shapes per digest: (1) RATED — preceded by `avatar` + a company-logo image, then
`Company<NBSP>rating ★` / title / location / salary / `Easy Apply` / age; (2) UNRATED (no Glassdoor
rating) — no avatar/★, positional `Company / title / location / salary / Easy Apply / age`. The
end-of-block anchor is the `[https://…/partner/jobListing.htm?…jobListingId=<id>]` link (now
BRACKETED `[...]`, not `<...>` — JOB_URL gained a `\]` exclusion). Gotchas baked into the rewrite
(`InboundEmailParsers::Glassdoor`): the company↔rating gap is a NON-BREAKING space (U+00A0) that `\s`
won't match → `cleaned_lines` normalizes U+00A0/2007/2009/202F to a plain space (`NBSP`); logo/avatar/
icon/brand-view-pixel lines are whole-line bracketed URLs (`[https://…]`) dropped via `IMAGE_OR_PIXEL`
unless they carry a job link; the footer "related jobs" `…/job-listing/api/rjtRedirect?…` links match
the job-path but are NOT postings (skipped via `REDIRECT`); rated blocks anchor on the ★ line and read
forward so the email preamble is ignored, while unrated blocks read the LAST 3 content lines before
the link so the preamble can't leak into the first block. `JobPostMaterializer` dedups by
`posting_url` and returns existing rows UNCHANGED, so fixing already-ingested bad rows requires an
explicit upsert/correct + re-score pass, not just re-running `ParseInboundEmailJob` (which would dedup
against the garbage). Verified deterministically against 6 real production digest bodies (64 postings,
0 LLM calls). Re-probe `resend emails receiving get <id>` for new template variants.

### 2026-06-23 — Landing screen is now ingestion batches, not a daily-digest top-5
The `/` landing (`components.DigestView`) was a top-5-scored-in-24h list, so it only ever showed
"yesterday's best" and hid everything ingested since. It now renders ingestion HISTORY: recently
created JobPosts grouped into batches (one alert/digest email per batch) by date, newest first, via
`GET /api/ingestion_batches` (`IngestionBatchesController` → `IngestionBatchBuilder`). There is NO
persisted link between a JobPost and its inbound email, so a "batch" is DERIVED deterministically:
postings sharing a `source` AND created within `IngestionBatchBuilder::GAP` (3 min) are one batch —
one `ParseInboundEmailJob` materializes a whole digest's postings within seconds, while distinct
alerts arrive minutes+ apart. No migration, and it surfaces ALL historical posts retroactively. The
builder returns plain Hashes (synthetic `id` = `source-<first_created_epoch>`) with the postings
nested, so the UI drills in without a second request and needs no stable server id. Web side uses a
native `<details>/<summary>` (`app.Details()/app.Summary()`) for the collapsible batch — zero JS,
trivially testable (postings are always in the rendered HTML; no OnClick handler to invoke). The old
`GET /api/digest` + `DailyDigestBuilder` are UNCHANGED — that builder still backs the once-a-day Web
Push notification (a separate concern from the on-screen landing). `Render()` keeps the "digest" tab
id and `.digest*` CSS classes; only the screen heading changed to "Recent ingestions".

### 2026-06-23 — Intake daily active cap lives in the inbound job, not JobPostTriage.call
INTAKE-04's auto-backlog has two paths in `ParseInboundEmailJob#triage_and_maybe_score` (not inside
`JobPostTriage#call`, which only writes triage_* fields): (1) triage-rejected posts get
`lifecycle_state: "backlog"` alongside `scoring_status: "filtered"`; (2) eligible posts past
`JobPostTriage.daily_active_limit` (env `JOB_INTAKE_DAILY_ACTIVE_LIMIT`, default 30) flip to
`backlog`. The active-cap counter (`active_inbound_today`) counts same-day, non-manual,
`triage_status: eligible` + `lifecycle_state: active` posts excluding the current one — it is
INDEPENDENT of the scoring budget counter (`auto_scores_today`), so a backlogged post can still be
`pending`/`deferred` for scoring. New JobPosts default to `active`, so the cap only ever flips
over-budget posts to backlog; manual posts (`source: "manual"`) never run through this job.

### 2026-06-23 — Inbound scoring is gated by deterministic triage
Bulk inbound jobs now run through `JobPostTriage` before any OpenRouter scoring: target title
signals plus Vancouver/Calgary/remote location priority decide whether a post is `eligible` or
`rejected`, and `JOB_TRIAGE_AUTO_SCORE_DAILY_LIMIT` caps eligible auto-scoring per day. Preserve the
distinction between `scoring_status: "filtered"` (triage rejected), `"deferred"` (eligible but
budget-held), and `"pending"` (explicitly queued); manual entries and `POST /api/job_posts/:id/score`
bypass the inbound budget.

### 2026-06-23 — job_posts feed filter/sort/paginate (INTAKE-02)
`Api::JobPostsController#index` now filters/sorts/paginates server-side: `status` (scored default |
unscored), `state` (active default | backlog | removed — uses the JobPost `.active/.backlog/.removed`
scopes), `sort` (oldest default = `created_at ASC` | `score`), `score_band` (high≥75 | mid 50–74 |
low≤49 | unscored=`match_score IS NULL`), `source` (exact), `location` (`ILIKE %...%`), and
`date_from`/`date_to` (`created_at` day range, silently ignored if unparseable). Filters AND-combine,
default state is active, and rows wrap in `{job_posts:[...], page:{number,size,total,has_next}}`. Page
size is `JobPostsController.page_size` (env `JOBS_PAGE_SIZE`, default 30); `has_next` is computed from
`offset + rows.length < total`, NOT a separate count query. The contract was already documented by
INTAKE-01 (ARCHITECTURE/CONVENTIONS/ENV_VARS), so this pass only added the TESTING.md spec-row update.
NOTE: this repo has no ClimateControl/WebMock — toggle `ENV["JOBS_PAGE_SIZE"]` directly in specs with
an `ensure` restore (mirrors the existing auth-env around-hook pattern).

### 2026-06-24 — Jobs feed UI refinement: manage bar, status pill, collapsible filters
Three mobile-UX fixes to the jobs feed/digest (`web/components/jobs.go` + `web/web/app.css`):
(1) The per-row selection checkbox was a bare grid child floating above the card — it now lives in
a `.job-list-actions` manage bar grouped with the lifecycle buttons (`.job-select-label` "Select"),
and `.job-list-item` is a simple flex column (the old `.job-list-row` grid was removed; nothing
else referenced it except one wide-screen media query). (2) A lifecycle status pill
(`.job-status--active|backlog|removed`) now renders next to the score in a shared `.job-pills`
column on BOTH feed rows and digest items via the shared `lifecycleStatusPill()` helper +
`LifecycleLabel()` in client.go — mainly for the ingestion landing where rows aren't bin-filtered.
NOTE the ingestion-batch serializer (`app/services/ingestion_batch_builder.rb`) did NOT include
`lifecycle_state` and had to be added for the digest pill to populate (the `/api/job_posts`
serializer already had it). (3) Filters moved into a collapsed-by-default `.job-filters-panel`
(`<details>`/`<summary>` "Filters & sort") with an active-filter count badge and a 2-up grid, so
they no longer push the feed down on mobile. go-app `app.PrintHTML` HTML-escapes `&`, so a render
test asserting the summary text must match `Filters &amp; sort`.

### 2026-06-24 — go-app omits value="" so an "All" <option> reports its TEXT as the value
The jobs-feed Source filter showed "No scored jobs yet" after picking a source then re-selecting
"All": go-app drops an empty `value` attribute (`app.Option().Value("")` renders `<option>All</option>`),
and an HTML `<option>` with no `value` returns its **text** as `.value` — so `OnChange` read
`"All"` and the feed queried `source=All`, which matches nothing. Initial load worked because it
reads Go state (`j.source == ""`), never the DOM. Fix (`web/components/jobs.go`): the shared
`scoreBandOption` renders the empty/no-filter choice with a real `allOption` ("all") sentinel value,
and `setSource`/`setScoreBand` pass the read value through `optionValue()` which maps the sentinel
back to `""`. Any future go-app `<select>` whose "all/none" choice is the empty string needs the
same sentinel-on-render + normalize-on-read treatment — never rely on a bare `Value("")` option.

### 2026-07-06 — Jobs feed filters persist via ctx.LocalStorage(), which is safe in every context
INTAKE follow-up: the jobs feed (`web/components/jobs.go`) is recreated from scratch by the router
factory on every navigation to `/jobs` (`app.Route("/jobs", func() app.Composer { return
&components.JobList{} })` in `main.go`), so its filter/bin/sort/page fields were wiped whenever the
user clicked into a job and came back. Fixed by persisting the selection to `ctx.LocalStorage()`
(JSON-encoded under `waunder.jobFilters`) from `load()` on every fetch, and restoring it in `OnMount`
before the first fetch. Two go-app facts made this safe without any nil/environment guard: (1)
`ctx.LocalStorage()` (a *method* on `app.Context`) is **never nil** — `newEngine` backs it with a
real `jsStorage` in the browser and an in-memory `memoryStorage` under `IsServer` (native binary or
`go test`), unlike the *package-level* `app.LocalStorage`/`app.SessionStorage` vars some go-app docs
reference, which are wasm-only and nil elsewhere. (2) Each server-side prerender request (and each
`app.NewTestEngine()` in tests) gets its own fresh `memoryStorage`, so calling it from `OnPreRender`
is a harmless no-op (nothing was ever saved there) — only the real browser tab's storage persists
across the client-side navigations this feature targets. `restoreFilters`/`persistFilters` take an
`app.BrowserStorage` directly (not `app.Context`) so they're unit-testable with a small fake
implementing the 7-method interface, mirroring the existing mockClient/mockPusher seam pattern —
`OnMount` is never invoked by `app.NewTestEngine()` (only `OnPreRender` is, per the 2026-06-12
discovery below), so there was no other way to exercise this without the seam. The "Reset filters"
button clears only the filter controls (score band/source/location/date range/sort) via
`applyResetFilters`, deliberately leaving the scored/unscored view and lifecycle bin tabs alone since
those are separate navigational controls, not filters.

### 2026-07-06 — Railway idle-cost controls: submit worker exits, Solid Queue polls slowly
The Node/Playwright `worker` Railway service is only needed while a trusted submit is actively being
processed; for idle production cost control, leave `API_INTERNAL_URL` unset on `worker` so
`workers/src/index.ts` exits cleanly instead of polling Rails every 15 seconds (restore the private
API URL before testing auto-submit). Rails still drains background jobs inside the `api` process via
`SOLID_QUEUE_IN_PUMA`, but `api/config/queue.yml` now defaults to one job thread and 5-second
dispatcher/worker polling instead of a 3-thread worker polling Postgres every 0.1s.

### 2026-07-13 — Low-cost intake uses one in-process job thread
Railway metrics showed the resident Solid Queue supervisor/dispatcher/worker stack made the Rails
API average roughly 0.79 GB, while the Go shell used about 20 MB. Production now uses one bounded
in-process Active Job thread and a persistent intake toggle: paused Resend events are held without
body retrieval/parsing/LLM work, and resume requeues them; in-flight async work is intentionally
retryable rather than durable. Explicitly removed JobPosts use `expires_at` for a 30-day purge
deadline, but maintenance never purges backlog rows or any post with an Application.

### 2026-09-08 — Production snapshots need a matching PostgreSQL client
Railway Postgres currently runs PostgreSQL 18 while the `api` Docker image ships PostgreSQL 15
client tools, so `pg_dump` from `api` fails on the server-version mismatch. Before a production
reset, run and validate the dump through `railway ssh --service Postgres` (`pg_restore --list`),
then keep the resulting archive outside the repository with owner-only permissions.

### 2026-09-08 — Layout preference is independent of PWA installation
`AppChrome` stores Auto/Desktop/Mobile in `waunder.layout` and applies `data-layout` to the document
root; CSS resolves Auto at 960px, so resizing works without JS listeners. Keep desktop variable
overrides identical for explicit Desktop and Auto's wide-screen media query, and reserve bottom
navigation plus safe-area space in mobile screens.

### 2026-09-08 — Manual application controls use tracker endpoints only
The job-detail quick action writes applied/waiting through the existing application-status
endpoint; it must never call draft creation or submit. Status updates omit untouched notes and
follow-up dates to preserve them, and an empty stage uses the `none` select sentinel because
go-app omits empty option values.
Stage-change handlers read the current tracker at click time: go-app compares handler function
pointers and can retain a closure across renders, including its stale captured status.

### 2026-09-08 — URL identity keys preserve unknown job parameters
`JobUrlIdentity.key(url)` is a pure Rails service with no persistence or network access: LinkedIn
listing variants resolve to `linkedin:<id>`, while other HTTP(S) URLs use `url:<normalized-url>`.
It strips only its explicit tracking-parameter allowlist; preserve every other path, query, and
fragment component so an ATS's job-defining parameters cannot be over-normalized.

### 2026-09-08 — JobPost identity ownership allows same-post aliases
`JobPostUrlIdentity` uses a PostgreSQL `btree_gist` exclusion constraint on identity key plus a
different JobPost id, rather than a globally unique key, so source/posting/application aliases on
one JobPost can share a stable identity. The DATA-06 backfill chooses the lowest id for historical
cross-post collisions and records each discarded loser alias in `JobPostAuditEvent`.

### 2026-09-08 — Manual imports match aliases before scoring
`ManualJobPostImporter` locks `JobPostUrlIdentity` rows and writes aliases in the same transaction,
so exact URL imports reuse the existing JobPost and never enqueue duplicate scoring. A supplied
`application_url` is an alias plus the preferred deterministic route candidate only; it is never fetched or scraped.

### 2026-09-08 — Manual import envelope is separate from the JobPost payload
`POST /api/job_posts` returns `{job_post, import}` rather than nesting import state inside the job.
The Go client must decode the top-level `import` envelope into its typed manual-import result before
the form can render new/tracked/submitted outcomes; keep matching and its status decision in Rails.

### 2026-09-08 — Inbound aliases register at materialization and route resolution
`JobPostMaterializer` writes stable source/posting aliases before `ApplicationRouteResolver` writes
the resolved application alias; both use `JobUrlIdentity.key`, so registration is idempotent and never fetches or calls the LLM.

### 2026-09-08 — The Applications table was empty because the feed defaults to scored-only
`Api::JobPostsController#index`'s `status_scoped` had no "all" branch: its `else` forced
`scoring_status = 'scored'`. `ApplicationsView.tableParams()` left `Status` unset on purpose,
with a comment claiming that meant "every job" — it actually got the scored-only default. Since
deterministic triage leaves most inbound postings `deferred`/`filtered` (production had 5 active
jobs, **0** scored), the all-jobs table rendered "No jobs yet." while the API answered 200. A
green request spec masked it because every fixture set `scoring_status: "scored"`. Lesson: when a
client relies on a server default meaning "no filter", assert that default in a spec — a param the
client omits is invisible in both the request log and the response.

### 2026-09-08 — Application tracker is one feed query, not a second endpoint
TRACK-01 replaced the Applications/All-jobs toggle with one table over `GET /api/job_posts`
(`status=all`, `state=open`). Rails attaches each job's latest Application through
`LATEST_APPLICATION_JOIN` (`LEFT JOIN LATERAL … ORDER BY created_at DESC LIMIT 1`) — one row per
job post, so `application` group filtering, `sort=activity`, `page.total`, and the new
`application_counts` tally all stay exact even when a job has several applications. Counts are
taken over every filter EXCEPT `application`, so the group tabs can show their own totals.
Group membership lives only in `APPLICATION_GROUPS` (Rails); the Go `TrackerGroup` mirrors it for
row tinting only. Row writes go through `PATCH /api/job_posts/:id/application_status` (it creates
the Application on first use, so an untouched posting can be marked applied) and are followed by a
refetch rather than a local patch, because a status change can move the row out of the active tab.
`GET /api/applications` + `PATCH /api/applications/:id/status` still exist in Rails but no screen
consumes them, so `RailsClient.Applications`/`UpdateApplicationStatus` were removed.

### 2026-09-08 — One table markup, two layouts, via the existing container query
The tracker renders a single `<table>` that is a stack of self-labelling cards on mobile
(`thead` visually hidden, `tr`/`td` set to `display: block`, each cell's `data-label` painted by
`::before`) and reverts to real `table`/`table-row`/`table-cell` display inside the existing
`@container (min-width: 800px)` block — the workspaces already set `container-type: inline-size`,
so this follows the selected Auto/Desktop/Mobile layout rather than the viewport. Two gotchas: set
the desktop display values explicitly rather than `revert` (`revert` on `tbody`/`tr` is
unreliable across engines here), and a group tint cannot be a `border-left` on a `tr` under
`border-collapse` — paint it as an inset `box-shadow` on the leading cell instead.

### 2026-09-08 — Shipped PWA changes are invisible until reload; go-app SW is cache-first
A deployed change appeared to "not work" for the owner while the same URL served the new build to
a fresh client. Cause: go-app's generated `app-worker.js` is **cache-first with no revalidation**
(`fetchWithCache` returns any cache hit and never refetches), and `/web/app.wasm` is a constant,
non-hashed URL. `app.Handler.Version` is unset, so go-app derives it from process start time —
the version does change per deploy, and the new worker `skipWaiting()`s and claims clients, but
the **already-loaded page keeps running the old WebAssembly until it is reloaded**. For an
installed PWA resumed from memory, that reload may never happen on its own. Nothing implemented
go-app's `AppUpdater`, so the update was fetched and then silently dropped. `AppChrome` now
implements `OnAppUpdate` (plus `ctx.AppUpdateAvailable()` on mount, since the event can fire
before the chrome mounts) and shows a Reload banner, and calls the `goappTryUpdate()` JS hook on
mount so in-app navigation re-checks. **Verification trap:** Playwright's `serviceWorkers: 'block'`
(used by `web/scripts/layout-smoke.cjs` and any ad-hoc probe) bypasses this entirely, so a
screenshot can look perfect while every real returning browser shows the old build — use
`launchPersistentContext` without that option to exercise the real caching path.

### 2026-09-09 — LinkedIn's guest endpoint is the only anonymous read of a job page
`https://www.linkedin.com/jobs/view/<id>` redirects an anonymous fetch to the authwall, but
`https://www.linkedin.com/jobs-guest/jobs/api/jobPosting/<id>` returns the full top card (title in
`.topcard__title`, company in `.topcard__org-name-link`, location in `.topcard__flavor--bullet`,
body in `.show-more-less-html__markup`) with no session — so `PostingMetadataFetcher` maps the job
id onto it. That markup block contains nested `<div>`s, so a non-greedy `(.*?)</div>` truncates the
description; cut at the following `<section>` instead. Greenhouse/Lever/Ashby are read through
their public board APIs rather than their pages (Ashby's job page is entirely client-rendered — no
`og:` tags, `<title>` is just "Jobs"), and the Ashby board listing can exceed 2 MB, so the response
size cap has to clear that. Greenhouse returns its description as entity-escaped HTML inside JSON:
unescape before stripping tags, or the "text" comes back full of literal markup.

### 2026-09-09 — Manual entry's optional title/company were host placeholders, not autofill
`ManualJobPostImporter` falls back to the humanized URL host for both title and company, so a
URL-only import became "Linkedin / Linkedin" with an empty description and then scored `failed`
(the scorer had no body). The fetch could not go into the importer — MANUAL-01 guarantees identity
matching and normalization never touch the network — so it lives in `PostingMetadataFetcher`, used
from `POST /api/job_posts/lookup` (prefill, persists nothing) and from `EnrichJobPostJob` after an
import the owner did not fill in. `Result#enrichable?` is the hand-off: true when a URL was
supplied but title (and pasted text), company, or body were not. When it fires the controller
enqueues `EnrichJobPostJob` INSTEAD of `ScoreJobPostJob`, and the enrich job enqueues scoring
itself — otherwise the scorer races ahead and scores the placeholder. Guard the fetch against
private/loopback addresses: it is the one place the API requests a user-supplied host.

### 2026-09-09 — Resume sync reads its credentials from the invoking environment
`My_Portfolio/scripts/sync-resume.js` reads `WAUNDER_BASE_URL` and `WAUNDER_APP_SECRET` directly
from its process environment; it does not load `.env.local`. When running it from the portfolio
checkout, source Waunder's ignored `api/.env` using an absolute path and never print the secret.
A successful sync reports only the parse status and whether the PDF was attached.

### 2026-09-09 — Nex N2.5 Pro must disable its high-reasoning default for short drafts
OpenRouter lists `nex-agi/nex-n2.5-pro:free` as a free 262K structured-output model, but its
metadata defaults to `high` reasoning. A real resume-plus-live-job cover-letter probe timed out
with that default and returned valid JSON in 13.8 seconds with `reasoning.effort: "none"`; keep
that default in `OpenrouterClient` and use `OPENROUTER_REASONING_EFFORT` only for a deliberate
override.

### 2026-09-10 — Frontend migrating off Go/go-app; work in `client/`, never edit `web/`
RESOLVED-24 replaces the `web/` Go + go-app WASM frontend with Vite + React + TypeScript served by
Caddy, removing Go from the repo. The chain (FE-01…FE-30) builds in a shadow `client/` directory
because Railway auto-deploys every push to `main` — `web/` keeps serving production until the single
atomic cutover task, so do not edit or delete `web/` before then. `app.css` and every class name are
carried over verbatim so the port is screenshot-verifiable; Tailwind/component-library work is the
separate UI-01…UI-05 chain. Three non-obvious facts found while scoping, all detailed in
[`docs/GO_MIGRATION.md`](docs/GO_MIGRATION.md): go-app serves `app.wasm` through plain
`http.FileServer` with **no compression** (16 MB uncompressed per cold cache); go-app's cache-first
service worker at `/app-worker.js` can pin an installed PWA to the old build **forever** after
cutover unless the new deployment serves a kill switch at that exact path; and Rails' push payload
(`{title, body, data:{url}}`) never matched what go-app's worker reads (`notification.path`, and it
overwrites `data`), so the digest notification's click target has been dead — the new service worker
reads `data.url` and Rails still does not change.

### 2026-09-10 — client/ scaffold: pinned toolchain and the dev proxy that mirrors Caddy
FE-01 created the shadow `client/` project (Vite 8 + React 19 + TS 5.9 + Vitest 5 + jsdom +
Testing Library, ESLint 10 flat config + Prettier 3), standalone like `workers/` — no monorepo
workspace. Two version traps: npm's latest `typescript` is now **7.x** (the native port) but
`typescript-eslint` peers at `<6.1.0`, so pin TS `~5.9`; and `@eslint/js` tops out at `10.0.1`
while `eslint` itself is at `10.10.0`, so the two are not version-locked. `vite.config.ts` reads
`API_INTERNAL_URL` (default `http://localhost:3000`) Node-side only — never a `VITE_*` var — and
proxies both `/api` and `/webhooks/resend/inbound` with `changeOrigin: false`, so Rails sees the
browser's original `Host` exactly as it will behind Caddy (the Go server rewrote it). Verify the
proxy by pointing `API_INTERNAL_URL` at a throwaway node server echoing `req.url` +
`req.headers.host`; verify the default with no server at all via vite's `loadConfigFromFile` and
printing `config.server.proxy`. TS is strict + `noUncheckedIndexedAccess`, so array/record
indexing yields `T | undefined` — ported Go code cannot assume a zero value. ESLint is
deliberately syntactic (`tseslint.configs.recommended`, not type-checked) since `npm run
typecheck` owns type errors.

### 2026-09-10 — Verbatim app.css copy needs a Prettier ignore, and Vite's public/ drops the /web prefix
FE-02 copied `web/web/{app.css,fonts/,icons/,icon.svg}` into `client/public/`. Vite serves
`public/` at the **site root**, so every go-app `/web/<path>` URL becomes `/<path>` (the mapping
table is in `docs/GO_MIGRATION.md`) — the later `SourceIconPath` port must emit `/icons/x.svg`, and
a stale `/web/` prefix 404s silently, dropping only the logo from the origin pill. `app.css` is
linked from `index.html`, NOT imported from `src/`, so it keeps the constant `/app.css` URL instead
of a hashed asset name (`FE-26`'s precache list must name it explicitly — it is not in the module
graph). Gotcha: `npm run format` (`prettier --write .`) reformats the 2,284-line stylesheet and
silently destroys the byte-for-byte parity the screenshot gate depends on, so `public/app.css` is
listed in `client/.prettierignore`. Verify the copy with `diff -u web/web/app.css
client/public/app.css` — it should show exactly four changed lines (the `@font-face` `src` plus
three go-app wiring comments) — and confirm the URLs resolve in both `vite` and `vite preview` with
`curl -o /dev/null -w '%{http_code} %{content_type} %{size_download}'`, comparing sizes against the
originals.

### 2026-09-10 — Zod 4 object-key optionality: `.nullish().transform()` is the only form that works
FE-03's `client/src/api/schemas.ts` reproduces Go's `json.Unmarshal` semantics (missing key ==
`null` == zero value; `*int`/`*T` stay `null`; wrong type fails) with helpers built on
`z.string().nullish().transform((v) => v ?? "")`. Zod 4 decides whether an object key may be
**absent** from `_zod.optin`, which propagates through `ZodPipe` — so `.nullish().transform()`
(and `.nullable().default(null).transform()`) accept a missing key, but the otherwise-equivalent
`z.union([z.string(), z.null(), z.undefined()]).transform(...)` does **not**: it fails a missing
key with "expected nonoptional, received undefined". Probe any new combinator against `{}` before
trusting it. Zod objects strip unknown keys by default, which is the behavior we want (Rails sends
`profile.work_history` and `contact_candidates[].created_at`, which no Go struct declared) — never
add `.strict()` to a response schema. `expectTypeOf` from Vitest is checked by plain
`tsc --noEmit`, so type-level assertions live in the normal test file and need no `vitest typecheck`.

### 2026-09-10 — MSW harness must not be named `use*`; jsdom + Node fetch is what MSW intercepts
FE-04's shared MSW harness (`client/src/test/msw.ts`) was first written as `useMockApi()` and
failed `npm run lint`: the `react-hooks/rules-of-hooks` rule treats any `use*` identifier as a hook
and rejects a top-level call, which is exactly how a test-file lifecycle installer must be used.
Renamed to `installMockApi()`. Two things that DO work without configuration: MSW's `msw/node`
`setupServer` intercepts the request even though the Vitest environment is jsdom (jsdom ships no
`fetch`, so Vitest leaves Node's global `fetch` in place and MSW patches that), and relative
handler paths (`http.get("/api/intake", …)`) resolve against jsdom's `window.location.origin`, so
no host is hardcoded anywhere. Also: a test that greps the source tree for a forbidden token (here
`document.cookie`, since the session cookie is httponly) must exclude `*.test.ts` — the assertion
file necessarily contains the token it forbids, and so does any doc comment explaining the rule,
which is why `http.ts`'s comment says "the browser's cookie jar" instead.

### 2026-09-10 — Endpoint port: Go's query encoder differs from URLSearchParams in five characters
FE-05 ported all 25 `RailsClient` methods into `client/src/api/endpoints.ts`, and the only real
trap was `JobFeedParams.query().Encode()`. `URLSearchParams.toString()` is NOT a drop-in
replacement: Go's `url.Values.Encode` **sorts keys** (URLSearchParams preserves insertion order)
and its `QueryEscape` percent-encodes `!*'()` while leaving `~` literal — `encodeURIComponent` does
the exact opposite on all five. `jobFeedQuery` therefore builds pairs by hand, sorts them byte-wise,
and post-processes `encodeURIComponent` output (escape `!*'()`, then `%20` → `+`). Two Go semantics
that look like bugs but are intentional: a filter is omitted when `TrimSpace(val) == ""` yet the
value sent is the **untrimmed** original, and `page` is sent only above 1. The expectations in
`endpoints.test.ts` were generated by actually running the Go method in a throwaway `go run`
program and pasting its output, which is the only way that block is evidence rather than a mirror
of the TypeScript — do the same if the encoder is ever touched. Also: TanStack Query's default
`retry: 3` is wrong for this app in two directions — it would retry a 401 three times before the
login redirect, and retrying any mutation could re-dispatch a trusted submit — so
`query-client.ts` sets `mutations.retry = false` for every write and retries reads only on a
transport failure or a Rails 5xx.

### 2026-09-10 — Ported label helpers are a CSS contract; test them against their real sources
FE-06 moved the seven pure display helpers into `client/src/lib/labels.ts` (`matchScoreLabel`,
`matchScoreBand`, `sourceLabel`, `sourceIconPath`, `sourceEmoji`, `lifecycleLabel`,
`trackerGroup`). Their return values are not prose: they are the `.job-score--<band>`,
`.job-status--<state>`, and `.tracker-row--<group>` class suffixes and the `/icons/*.svg` asset
paths, so a reworded label is a silent unstyled pill and the `FE-28` screenshot gate reads it as a
regression. Three things learned worth reusing: (1) `sourceIconPath` is where the migration's
`/web/` prefix drop becomes code, and a string-only assertion cannot catch a stale prefix — the
test resolves each returned path against `client/public/` with `existsSync`, which works because a
jsdom Vitest test still runs in Node. (2) `trackerGroup` mirrors Rails' `APPLICATION_GROUPS`, so
the test *parses that constant out of* `api/app/controllers/api/job_posts_controller.rb` (regex,
resolving `UNTRACKED_GROUP` from its own assignment) instead of hand-copying it a second time —
with a key-set guard so a moved or renamed constant fails loudly rather than asserting over an
empty map. (3) Go's `MatchScoreBand(score, scoringStatus)` ignored its second argument, and
`noUnusedParameters` rejects carrying a dead parameter across, so the TS version takes only the
score; the Go case table is still run with its status column to prove the result never depended on
it. Note the two vocabularies that look interchangeable: the unscored *band* is `pending`
(a CSS state) while the unscored *feed filter* is `score_band=unscored` (a Rails query value).

### 2026-09-10 — React Router ranks routes by specificity, so go-app's order rule doesn't carry over
FE-07's route table (`client/src/routes.tsx`) ports the nine go-app paths, and the migration note that
"`/jobs/new` must resolve before `/jobs/:id`" is a go-app carryover: go-app tested exact routes before
`RouteWithRegexp`, but React Router 7 *ranks* matches by specificity and a static segment always
outranks a dynamic one — verified by reversing the whole array and re-asserting, not assumed. Two other
findings: (1) `eslint-plugin-react-refresh` warns on a module that merely *defines* capitalized
components while exporting only data, so the placeholder screens are lowercase element factories
(`placeholder(...)`, `notFoundScreen()`) — honest, since they run once at module init and have no
render of their own — which keeps `npm run lint` at zero warnings without a disable comment.
(2) The durable per-path assertion is the screen's `app.css` page-container root class (`.digest`,
`.login-screen`, `.job-list`, `.manual-entry`, `.job-detail`, `.contacts-view`, `.applications`,
`.draft-review`, `.profile`), transcribed from `web/components/*.go`: placeholders carry it, so FE-08…FE-26
each swap one line in `routes.tsx` and change nothing in `routes.test.tsx`, and a ported screen that
drops its root class fails the route test rather than the FE-28 screenshot gate. Also note `\d+` → `:id`
widens matching — `/jobs/abc` now reaches job detail and gets its not-found state from Rails' 404.

### 2026-09-10 — go-app stored localStorage values JSON-encoded, so a Go string is quoted on disk
FE-08 ported the chrome + layout preference (`client/src/components/app-chrome.tsx`,
`client/src/lib/layout.ts`). go-app's `BrowserStorage` `json.Marshal`s everything it writes
(`pkg/app/storage.go` `jsStorage.Set`), so the owner's browsers hold `waunder.layout` as `"desktop"`
**with quotes** — the port must write `JSON.stringify` and accept the quoted form on read, or the
preference silently resets (and it resets in both directions, because the Go build is still
production on the same devices until FE-30). `waunder.jobFilters` (FE-16) is unaffected: it stored a
struct, and Go's marshalled object already matches `JSON.stringify`. Two more facts: the chrome must
render as the **first child of each screen's page container** (as `renderAppTabs()` did) because the
containers' `container-type: inline-size` is what makes them the containing block for the
`position: fixed` bottom bar and they own the `padding-bottom: var(--screen-bottom)` safe-area
reservation — a route-layout wrapper would break both; and **jsdom implements no `window.matchMedia`
at all** (`vi.spyOn(window, "matchMedia")` fails with "can only spy on a function"), so assert
"Auto is CSS-only, no JS breakpoint" by installing a `vi.stubGlobal("matchMedia", vi.fn())` and
checking it was never called, with `vi.unstubAllGlobals()` in `afterEach`.

### 2026-09-10 — The 401 boundary hangs off the router object; TanStack caches the passphrase
FE-09 ported the login screen (`client/src/components/login.tsx`) plus the auth boundary
(`client/src/lib/auth.ts`). Two React-specific traps. (1) **Login must not use `useMutation`**:
TanStack keeps a mutation's last `variables` in its cache (and exposes them to devtools), so the
owner's passphrase would sit in memory for the life of the tab — the screen instead reads an
*uncontrolled* input once on submit, resets the form, and keeps only `submitting`/`status` in state
(the same two fields `login.go` had). (2) `installUnauthorizedRedirect(queryClient, router)`
subscribes to `getQueryCache()` + `getMutationCache()` and calls `router.navigate("/login", {replace:
true})` — it takes the **router object** from `createBrowserRouter`, not `useNavigate`, so it needs no
layout route, no tree re-render, and the test drives a `createMemoryRouter` over the app's own
`routes` array through the same function `main.tsx` calls. Read only the terminal `updated`/`error`
cache action (a retried read also dispatches `failed` per attempt). Testing notes: a hook using
router hooks cannot be rendered beside `<RouterProvider>` (`useNavigate` throws "may be used only in
the context of a <Router>") — swap one element into a copy of the real route table instead; and wrap
a `client.fetchQuery` that triggers the redirect in `act()` or React warns about the out-of-band
state update. Also: `DELETE /api/session` was never called by any Go screen, so sign-out is new
(`useSignOut`, rendered by FE-25) — and because `destroy` is session-guarded, a 401 from it means
"already signed out" and must be treated as success, not as an error.

### 2026-09-10 — go-app manifest parity needs four same-source icon records
go-app emits four manifest icons from its default, large, SVG, and maskable handler fields even
when every field points to the same SVG: maskable 512 PNG-labelled, SVG any, large 512 PNG-labelled,
and default 192 PNG-labelled. Preserve those records plus the absent `id` in the Vite manifest;
one modern-looking SVG icon entry changes the installed PWA's manifest contract during cutover.

### 2026-09-11 — Handoff verification needs Playwright WebKit system dependencies
`client/scripts/handoff-check.cjs` runs the legacy-worker retirement flow through both Chromium and
Playwright WebKit from `workers/node_modules`. On a fresh Debian/Ubuntu host, install WebKit's system
libraries with `cd workers && sudo npx playwright install-deps webkit` before the check; a passing
desktop WebKit run is useful evidence but cannot replace the post-cutover owner iOS home-screen check.

### 2026-09-11 — A custom service worker must restate what vite-plugin-pwa generated
FE-11 switched `client/` from the plugin's `generateSW` strategy to `injectManifest` over
`client/src/sw.ts`, because push/notificationclick handlers cannot be expressed in generated
config. `generateSW`'s defaults are not inherited: `precacheAndRoute`, `cleanupOutdatedCaches`, the
`navigateFallback: "index.html"` route, and — easiest to miss — the `{type: "SKIP_WAITING"}`
message handler must all be written by hand, or `registerType: "prompt"` silently breaks (FE-10's
banner posts that message and nothing acts on it). Keep worker logic in a plain module that takes
the scope as an argument (`src/lib/sw-nav.ts`) and declare only the slice of
`ServiceWorkerGlobalScope` it uses: adding `/// <reference lib="webworker" />` would pull the
WebWorker lib into the same TypeScript program as the DOM lib the app needs.

### 2026-09-11 — React 19's lint rules reject two habits the Go-era port reaches for
FE-13's `PushToggle` tripped `react-hooks/set-state-in-effect` and `react-hooks/refs` at
`npm run lint` even though `npm run typecheck` and `npm test` were green, so run lint before
believing a ported screen is done. Both fixes are worth copying: a `setState` called
*synchronously* in an effect body is rejected, so branch inside the effect's async IIFE instead
(`await (supported ? pusher.currentEndpoint() : Promise.resolve(""))` keeps one awaited path and
feeds the pure `initialPushState` helper for both cases), and an `isMounted` ref guard around a
post-await `setState` is rejected as "cannot access refs during render" — drop it entirely, since
React 18+ made an unmounted `setState` a silent no-op. Also hoist inline JSX arrow handlers into
`useCallback`s; the rule's ref analysis follows them.

### 2026-09-11 — The browser Push API needs a seam, and jsdom answers "unsupported" for free
`client/src/lib/push.ts` replaces go-app's 157-line `FuncOf`/`Release`/promise-to-channel bridge
with a `PushEnvironment` seam — service-worker readiness, `Notification.requestPermission()`, and a
feature check — so tests drive a fake PushManager and no permission prompt or real push is ever
possible (the Go `browserPusher` had no test at all). The default environment reports `supported()
=== false` in jsdom with no stubbing, because jsdom defines no `PushManager` and no `Notification`,
so an unmocked render lands on the unsupported state rather than exploding. Two API details that
are easy to get wrong: the `p256dh`/`auth` encryption keys exist **only** on `subscription.toJSON()`,
not as properties of the subscription object, and `applicationServerKey` accepts the base64url
DOMString Rails serves — no `Uint8Array` conversion. Read `currentEndpoint` off `subscription.endpoint`
rather than through full key validation, or a browser that will not re-expose its keys flips a
working toggle to a failure the owner cannot act on.

### 2026-09-11 — iOS hides the Push API until install, so the gate checks version before capability
FE-14 ported `web/components/pwa.go` to `client/src/lib/platform.ts`. The non-obvious rule:
`evaluatePushGate` must check iOS version and home-screen-installed state **before** reading
whether the Push API exists, because Safari does not expose it to an uninstalled web app at all —
a capability-first check tells the owner their iOS 17 browser cannot do push when one "Add to Home
Screen" fixes it. Two detection traps from the transcribed Go case table: an iPad reports the
**desktop Safari user agent** (so `navigator.maxTouchPoints > 1` is the only signal, and `> 1` not
`> 0`, since a Mac with a touch peripheral reports one), and that user agent carries no OS token,
so `Mac OS X 10_15_7` must not parse as version 10.15 — the regex requires a digit immediately
after `OS `. Also found: `install_guide.go` claimed it forwarded the push subscription to Rails but
discarded it (`if _, err := ctx.Notifications().Subscribe(vapid); err != nil`), which would have
shown "notifications are on" while no digest could ever be delivered; the React port posts it to
`/api/push_subscription` like `push-toggle.tsx` does. The component was unrouted in the Go build
(`main.go` maps `/` to `DigestView`; only the dead `Home` rendered it), so it is mounted by FE-25.

### 2026-09-11 — The jobs feed carries no location, and a ported screen breaks the route test
`Api::JobPostsController#serialize_summary` emits no `location` key, so a feed row cannot render one
(FE-15's acceptance criterion named it anyway — `job-list.test.tsx` now asserts its absence in both
directions). Two React-side gotchas: the first real screen forced `client/src/routes.test.tsx` to
render through a `QueryClientProvider` plus the shared MSW handlers, because a ported screen fetches
on mount (placeholders did not); and `eslint-plugin-react-refresh` warns when a component module also
exports a constant or plain function, so pure helpers belong in `client/src/lib/` — that is why
`feedParams`/`pageIndicatorLabel` are in `lib/job-feed.ts`. Finally, an error-state test that returns
a 5xx waits out `shouldRetryQuery`'s two retries and their backoff (over a second, past
`waitFor`'s default); use a 4xx, which Rails-considered answers never retry.

### 2026-09-11 — Restore-before-first-fetch is a lazy useState, not a useEffect
FE-16's jobs-feed filters are restored with `useState(readSelection)` — the lazy initializer runs
during the first render, *before* the `useQuery` in the same render body reads the params, so the
very first request already carries the saved selection; restoring from `useEffect` instead fetches
the defaults and then corrects itself (a visible flash plus a wasted request), which a test pins as
"exactly one request, and it already has the selection". Two more things found here: jsdom's
`localStorage` survives across tests within a file, so any test file rendering a component that
persists needs `localStorage.clear()` in `beforeEach` or one test's filters become the next one's
starting state; and the go-app `allOption` sentinel (AGENTS.md 2026-06-24) must NOT be ported —
React renders `value=""` on an `<option>`, so the fix is to assert the rendered attribute is
present-and-empty rather than to add a mapping layer. Simulate a site-data-blocking browser with
`vi.spyOn(globalThis, "localStorage", "get").mockImplementation(() => { throw ... })`, which throws
from the property getter exactly as the real one does.

### 2026-09-11 — MSW handler order decides whether a bulk PATCH is ever seen
`http.patch("/api/job_posts/:id/lifecycle")` matches the **collection** path with `id="lifecycle"`,
so registering it before `http.patch("/api/job_posts/lifecycle")` silently swallows every bulk
write and the test still passes — it just proves the wrong endpoint. Register the collection route
first (`client/src/test/handlers.ts` already does; `job-actions.test.tsx` repeats it). Two other
things FE-17 settled: `setJobLifecycle` splits on **id count, not on which control was clicked**, so
a bulk action with exactly one row checked correctly uses the member endpoint — a test for "bulk uses
the collection PATCH" needs at least two selected rows. And to observe an in-flight write
deterministically, make the MSW resolver `await` a promise a test resolves (an `afterEach` release
guard), rather than leaving the request hanging: an unresolved handler outlives the component that
made it.

### 2026-09-11 — Go's bulk selection count was a lie; count the visible selection
`JobList.selectedCount()` counted every id ever checked while `selectedIDs()` returned only ids still
among the loaded rows, so switching bins or pages could leave "3 selected" on screen with an **enabled**
Remove button whose handler returned immediately on an empty list. The React port counts
`visibleSelection(jobs, selected).length` instead, so the disabled state describes what a click would
actually send; nothing prunes the selection set itself, matching Go. More generally in `client/`: a
successful mutation invalidates the query prefixes in `api/keys.ts` and never patches cached rows —
a lifecycle transition changes *which* postings belong on a paged, filtered, server-sorted page, so
Go's local splice (`applyLifecycleResult`) would render a page that no longer exists on the server.
`await` the invalidation inside `onSuccess` so `isPending` covers the refetch and controls stay
disabled through the whole transition.

### 2026-09-11 — Go's time formatters keep the written offset; JS `toLocale*` does not
FE-18's two date helpers are the only place in the port where an idiomatic JS one-liner is wrong.
Go parses a batch date with `time.Parse("2006-01-02", …)` (UTC midnight) and formats it straight
back, so `2026-09-08` always read `Tue, Sep 8`; `new Date(iso).toLocaleDateString()` renders
`Mon, Sep 7` anywhere west of UTC, which would make the landing's date header disagree with the day
`IngestionBatchBuilder` grouped on. Subtler: `time.Parse(time.RFC3339, …)` keeps the **offset
written in the string** rather than converting to local, so `…T15:04:05Z` and `…T15:04:05-07:00`
both render `3:04 PM` — a `toLocaleTimeString` port would differ per device *and* per test machine.
Port both by reading the literal components (regex + `Date.UTC` round-trip to reproduce Go's
out-of-range rejection) with fixed English `Mon`/`Jan` tables, since Go's reference layout is not
locale-aware either. Generate the expectations by running the Go original, not by restating the TS.

### 2026-09-11 — React leaves `<details open>` alone, which is what makes the batch list testable
The ingestion landing's collapsible batch is a native `<details>`/`<summary>`, so every posting is
in the DOM while collapsed and a test asserts on rows without clicking — necessary, because jsdom
implements no `<details>` activation behaviour, so a hand-rolled disclosure would put the rows out
of reach entirely. `open` is not a React-controlled property (unlike `<input>`/`<select>`), so
setting it once from `?batch=…` and never changing the prop lets a manual expand or collapse stick;
`open={false}` is safe here where go-app's `.Open(false)` was not (it emitted `open="false"`, which
a browser treats as open). Also: an in-flight button label like `Updating…` is unobservable against
MSW, which answers in the same tick — gate the handler on a promise the test resolves, rather than
deleting the assertion.

### 2026-09-11 — Reading a repo file from a jsdom Vitest test needs `import.meta.dirname`, not `import.meta.url`
FE-19's job-detail test proves the "long LLM token cannot overflow the card" rule structurally —
jsdom has no layout, so it parses the `p, li, h1, h2, span { overflow-wrap: break-word; }` reset out
of `client/public/app.css` and asserts the tag of every element holding the token. The obvious
`readFileSync(new URL("../../../public/app.css", import.meta.url))` fails with `TypeError: The URL
must be of scheme file`: Vite rewrites `import.meta.url` to an `http://` module URL in the test
module graph. Use `join(import.meta.dirname, "..", "..", "..", "public", "app.css")` instead, which
is what `lib/labels.test.ts` already does for its repo-root walk. Two other gotchas found in the
same file: `screen.getByText("Intake")` is ambiguous on ANY ported screen because `AppChrome`'s
landing tab is labelled "Intake" — scope such assertions with `within(container.querySelector(...))`;
and to assert where an in-app navigation landed, render a catch-all `<Route path="*">` whose element
prints `useLocation().pathname` into the DOM and assert on that, rather than writing a module-level
variable from a component render.

### 2026-09-11 — A pending state shorter than 50ms is invisible to `waitFor`
FE-20's "the generate button disables itself while a request is in flight" test failed against an
MSW handler that answered instantly: `waitFor` polls every 50ms, so the whole pending render came
and went between two checks, and asserting synchronously right after `fireEvent.click` fails too —
TanStack's `notifyManager` flushes observer updates on a microtask, so `isPending` is not yet true
when the handler returns. Give the handler an `await delay(200)` (from `msw`) when the in-flight
state itself is what is under test. The same microtask gap means an `if (mutation.isPending) return`
guard cannot stop two `fireEvent.click`s fired in one synchronous block — but a real browser cannot
produce those either, because a click is a discrete event whose state update is flushed before the
next one is delivered, so the `disabled` attribute is the actual protection and is what to assert.
Second sequencing trap: a mutation whose `onSuccess` **awaits** its invalidations stays `isPending`
through the refetch, so a test doing two edits in a row must wait for the control to be *enabled*
again, not just for the refetched value to appear — the value lands one render before the flag
clears.

### 2026-09-11 — Adding a screen panel breaks sibling tests in two predictable ways
Wiring FE-20's two panels into the FE-19 job detail broke two of that screen's existing tests, both
worth expecting on every remaining FE task. (1) `getByText(x, { exact: false })` is a
case-insensitive **substring** match, so the new "Offer negotiation" stage option collided with a
`<li>Go</li>` assertion ("ne**go**tiation") — scope scorer-output assertions to
`within(container.querySelector(".job-assessment"))` rather than the whole screen. (2) The
`.job-workspace-actions` children-by-class-and-order assertion is a deliberate tripwire for the
`app.css` `order` rules and must be extended (here with `job-pipeline-status` at index 1) whenever a
panel lands in the aside. Also: a test file that renders a whole ported screen should pass
`...apiHandlers()` **after** its own specific handlers in `installMockApi(...)` — MSW takes the
first match, so the specific ones still win, and a newly added fetch inside the screen (the cover
letter read here) then falls through instead of failing the file with "intercepted a request
without a matching request handler".

### 2026-09-13 — Missing client deps surface as TS2688; MSW's request log proves "nothing else was sent"
`client/node_modules` is not guaranteed to exist in a fresh worker checkout, and `npm run typecheck`
then fails with `TS2688: Cannot find type definition file for 'node'` / `'vite/client'` instead of a
module-not-found error — run `cd client && npm ci` (the lockfile is committed) before treating a type
failure as your own. For a screen whose safety rule is "nothing else leaves it" (FE-21's no-send
contacts screen), register `server.events.on("request:start", …)` in `beforeEach` with
`server.events.removeAllListeners()` in `afterEach`: it gives an ordered `METHOD /path` log of every
request the real `fetch` path sent, so the test asserts the exact sequence rather than per-handler
counts. And `client/src/api/keys.ts`'s mutation → invalidation table is a plan, not a contract: its
`generateOutreach` row named a read that never carries drafts, so check the Rails serializer before
wiring an invalidation from it.

### 2026-09-13 — Tracker port: keepPreviousData for the totals, and Go's RFC 3339 is its own dialect
FE-22's tracker keeps `application_counts` on screen during a tab switch with
`placeholderData: keepPreviousData` and renders `Loading…` for the rows while `isPlaceholderData` is
true, which reproduces Go's "rows loading, counts untouched" without showing one tab's rows under
another; its status write awaits the invalidation, so one in-flight flag disables every row's select
until the refetch lands. Running the Go original showed `time.Parse(time.RFC3339, …)` (Go 1.26)
refuses lowercase `t`/`z`, accepts a `,` fraction and offsets up to `+24:00` with a minute of 60, and
`strings.TrimSpace` strips U+00A0 but not U+FEFF — so port it with an explicit regex and a hand-rolled
trim, never `trim()` or `Date.UTC` (which maps years 0–99 onto the 1900s). `formatBatchTime` in
`client/src/lib/ingestion-batches.ts` accepts `[Tt]`/`[Zz]` where Go refuses them: harmless while Rails
sends uppercase, but not byte-for-byte Go. Go is installed at `/usr/local/go/bin/go`, not on `PATH`.

### 2026-09-13 — A `type="url"` field makes a `<form>` validate URLs unless it is `noValidate`
FE-23 found the Go manual-entry form was doing client-side URL validation without meaning to: a
`<form>` containing a `type="url"` input runs the browser's constraint validation before `submit`
fires, so a scheme-less `careers.acme.com/apply` never reached Rails, and Rails' "URL must be an HTTP
or HTTPS URL" could not be shown. jsdom 30 enforces the same check (a submit-button click dispatches
no `submit`), so set `noValidate` on any form whose validation belongs to Rails, keep `type="url"`
for the phone keyboard, and test it by sending a scheme-less value. Two related traps: render a Rails
validation sentence through `apiErrorMessage(error)`, never `APIError.message`, which falls back to
`api request failed: status N: <body>` and is never empty; and assert URL trimming on a pure helper,
because `fireEvent.change` cannot observe it — a `type="url"` input strips surrounding whitespace
from its own value.

### 2026-09-13 — "Rendered under the control" meant Go's fields; a tap blurs before it clicks
FE-24's criterion "the prefilled title and company render under the lookup control" read like a new
display, but Go's lookup control sat directly above the Title and Company inputs, so the prefill
already rendered there beside a note naming the filled fields — a separate display would need a class
`app.css` does not have and would trip the `FE-28` gate, so resolve placement wording against the Go
layout before adding markup. When one element's event starts a request another element shows the
state of (the URL field's blur, the Look up button), put both in one component that returns a
fragment (`manual-entry/lookup.tsx`), so the form's children do not change. `fireEvent.click` never
moves focus, so to reproduce a real "type, then tap Import" in a test, `fireEvent.blur` the field
first — that is how `lookup.test.tsx` proves a lookup in flight never holds up an import.

### 2026-09-13 — TanStack v5 keeps data on a failed refetch and notifies observers on a timer
FE-25's profile form surfaced two TanStack Query v5 behaviors any form screen in `client/` must
respect. After a background *refetch* fails, `isError` is `true` while `data` still holds the last
value, so the read-only screens' `isPending ? … : isError ? <LoadError/> : …` ladder would swap a
half-edited form for an error panel over a window-focus hiccup — branch on `data !== undefined`
first, seed form state once with a lazy `useState`, and reseed only from a save's own answer. In
tests, `await act(() => client.invalidateQueries(...))` does not yet show the result, because
observers are notified on a `setTimeout(0)` scheduler: wrap the DOM assertion in `waitFor`, or flush
with `await act(() => delay(20))` when nothing visible is supposed to change. Separately, never
mount `InstallGuide` unconditionally beside `PushToggle`: the guide reads notification *permission*
and the toggle reads the *subscription*, so after an unsubscribe they contradict each other
(`showInstallGuide` limits the guide to the two iOS gates).

### 2026-09-14 — React Compiler lint rejects a memoized multi-mutation handler; the chrome has a select
FE-26's approve-and-submit handler awaits two mutations in sequence, and wrapping it in `useCallback`
fails `npm run lint` with `react-hooks/preserve-manual-memoization` ("this dependency may be
modified later"); a plain `async` function in the component body is the fix, and TanStack's
`mutateAsync` keeps both errors in the mutation cache so the 401 redirect still fires. Separately,
`AppChrome` renders the layout `<select>`, so an "only these controls are editable" assertion must be
scoped below the chrome (`.draft-body`), not to the whole screen container. A screen that lets the
owner edit server-owned data should show the server's copy until the first edit rather than seeding
once, or a focus refetch that completes an in-progress draft never reaches the screen.

### 2026-09-14 — Pixel parity needs no image library; the gate diffs inside the browser
`client/scripts/parity-gate.cjs` has no `pixelmatch`/`pngjs` to use, so it loads both screenshots as
data URLs into an `OffscreenCanvas` in a Playwright page and compares `getImageData`. That also
produces the diff PNG. An exact-match result is only evidence after you view a screenshot: check
that it shows loaded content, not two identical spinners. The one real defect this found, the
bins/filters order on `/jobs`, passed every Vitest case, because no test compared sibling order
across components. Screens assembled from separately ported pieces need a DOM-order assertion.

### 2026-09-14 — Go→React cutover landed; Go-baseline gates were deleted
`FE-30` removed Go, moved `client/` to `web/`, and dropped `VAPID_PUBLIC_KEY` from the Railway `web`
service. The `FE-28` parity gate and `FE-29` handoff check were deleted, not moved, because both
build the Go app as their baseline; `web/scripts/container-smoke.sh` is the remaining container
check. Source comments citing `web/components/*.go` refer to the retired build in git history.

### 2026-09-14 — Inbound title screening now precedes JobPost materialization
Bulk alert candidates pass the versioned `JobPostTitleScreen` through `InboundPostingTitleFilter`
before `JobPostMaterializer`; rejected titles create no Company, JobPost, route, URL identity, or
scoring job, while aggregate counts/reasons remain in the inbound email `parse_result`. Manual
imports bypass the gate, and historical cleanup must begin with
`api/bin/cleanup-off-scope-job-posts --dry-run`; apply mode soft-removes only owner-untouched rows.

### 2026-09-14 — Standalone Rails executables must boot Bundler before pinned default gems
When a Gemfile pins a newer version of a Ruby default gem such as `json`, requiring it before
`config/environment` can activate the image's older default version and make Bundler abort. In
standalone `api/bin/*` Rails commands, require `config/environment` first, then `json`/other pinned
default gems; cover the actual executable with a subprocess smoke spec.

### 2026-09-15 — Lucide source markers expose stable SVG attributes, not data-lucide metadata
`lucide-react` renders the selected icon as an inline SVG with `stroke="currentColor"` and does not
add the `data-lucide` attribute used by the framework's DOM helpers. Keep source identity in the pure
`sourceIcon` mapping and test the rendered marker's SVG/currentColor contract rather than library-
specific metadata; branded source logos remain self-hosted image assets.

### 2026-09-15 — Surface v2 custom tokens need explicit Tailwind parity coverage
The Tailwind probe's value regex must include the custom `--control-h-*` namespace; otherwise the
desktop/touch control-height tokens can drift without being checked. When checking `matchAll` results
for required declarations, compare capture group 1 (`[, name]`), not the full-match element at index 0.

### 2026-09-15 — shadcn generation must preserve the native Dialog seam
The current shadcn CLI registry makes `command` pull in the Dialog primitive and prompts to overwrite the existing native `dialog.tsx`; generate with that file temporarily out of the target path, then restore it so UI-02 screens keep their native-dialog contract. The CLI also emitted a `cn` package because this repo's local `cn` helper is not resolved from the registry alias, so replace generated `cn` imports with `../../lib/cn` and remove that accidental dependency before pinning the intended Radix/cmdk packages.

### 2026-09-15 — Mobile chrome rules must account for the later tab selector
The generic `.app-chrome .app-tab` rule appears after the base `.app-tab` rule and overrides its padding, so mobile icon-nav changes must be checked against that more-specific selector. When mobile base flex or label rules change, duplicate desktop root overrides must restore the UI-12 text-nav geometry while leaving the fixed bar and `--screen-bottom` variables untouched.

### 2026-09-15 — Tracker pinning needs the row-number rail offset
UI-14 keeps the row-number rail outside TanStack's data columns, so the pinned Job column's CSS `left`
offset must add `--tracker-row-number-width` to `column.getStart("left")`. The tracker now uses one
table and one scroll panel at every width; do not reintroduce the retired `data-label` card layout.

### 2026-09-15 — cmdk status popovers need a jsdom ResizeObserver shim
`cmdk` mounts a `ResizeObserver` when a Command opens, so tracker tests that exercise `StatusCell`
in jsdom need a local no-op observer (and `scrollIntoView` stub) before opening it. Keep the shim
test-only; do not add browser API fallbacks to production components.

### 2026-09-15 — Temporary shadcn config must be removed after generation
This repo intentionally does not retain `components.json`; without a temporary CLI config, shadcn
writes an `@/` directory literally under `web/` and can install an unintended `cn` package. For a
new primitive, generate with a temporary config, restore `../../lib/cn`, pin the intended dependency,
and remove both the config and any accidental package before verification.

### 2026-09-17 — Tracker editor layout follows the root preference
The tracker status editor resolves Mobile/Desktop from the shared `data-layout` root preference and
the existing 960px Auto breakpoint, not from the user agent. A layout-sensitive editor should refresh
that signal on the opening gesture so a viewport resize or chrome selection takes effect without a
global resize listener.

### 2026-09-17 — Job detail reskin selectors need local scope
Surface v2 controls reuse classes such as `.job-route-link` and `.copy-button` on other screens, so
Job detail styling additions must be scoped under `.job-detail`. A global control-rule change can
alter draft review or contacts even when the component markup and behavior were untouched.

### 2026-09-17 — Draft review reskin keeps shared controls local
Draft review also uses shared `.job-route-link` and `.copy-button` classes, so its Surface v2 control
heights and radii must be scoped under `.draft-review`; changing the shared rules alters job detail or
contacts. The pipeline status on this screen now uses the shared `StatusChip`, with the existing stage
copy kept beside it.

### 2026-09-17 — Local apply sessions: file roots, LinkedIn redirects, unreliable autofill
The `apply-session` skill (RESOLVED-27) is repo-local, not synced from ag.dev: keep its three copies
(`.claude/`, `.agents/`, `.codex/` `skills/apply-session/`) in step, with only the harness notes and
skill path differing. The Playwright MCP only uploads files and writes screenshots under the repo
root, so the CV, cover letters, and screenshots live in the gitignored `.apply-session/`. LinkedIn's
Apply link goes through `linkedin.com/safety/go/?url=…` (decode it), Glassdoor apply hands off to
Indeed Apply, and ATS "autofill from resume" can report success while leaving fields empty, so the
agent checks every field itself. Inbound alert jobs have no stored description, so cover letters come
from the live posting rather than the in-app generator.

### 2026-09-18 — CSS dead-selector audits must account for generated class suffixes
Several live Surface v2 classes are assembled from constrained values rather than emitted as full
literals (`job-score--${band}`, `status-chip--${tone}`, lifecycle, tracker-group, and bulk-action
suffixes). Before deleting an `app.css` selector absent as a literal under `web/src/`, trace template
prefixes and their value domains; remove only hooks with no static or generated emitter.

### 2026-09-21 — Jobright.ai arrives as a LinkedIn company, not an ingestion source
Production Jobright.ai records have `source = linkedin` and `company = Jobright.ai`; their stored
source, posting, and application URLs are all the same short-lived LinkedIn listing, with no
recoverable employer/ATS destination. Block the normalized company name before materialization in
the shared inbound filter so both deterministic parsing and LLM fallback reject it.

### 2026-09-21 — Tracker Job pinning is desktop-only
The Applications tracker keeps its 34px row-number rail sticky at every width, but the 240px Job
column becomes sticky only in the `min-width: 800px` container query. Pinning both on a phone leaves
almost no visible scrolling viewport, especially after page padding and the mobile scroll fade.

### 2026-09-22 — Glassdoor company-insights emails take a separate parser path
Glassdoor's "<Company>: What You Need to Know" email (detected by that subject or its "Check out
these jobs" line) opens with research sections whose `job-listing/<slug>.htm?jl=<id>` links the
digest path turned into junk postings, and its job list uses a logo+link line plus a bare `3.7 ★`
line that the digest path mis-read as company. `InboundEmailParsers::Glassdoor#parse_company_insights`
reads only after the marker, ends each block at the whole-line bracketed link, and takes company and
location from "Company - Location" cross-checked against the company line; the digest path is unchanged.

### 2026-12-02 — `config/recurring.yml` is dead config in production; daily jobs now tick in Puma
RESOLVED-21 stopped starting the Solid Queue Puma plugin, which silently made `recurring.yml`
unread: production evidence was `solid_queue_recurring_executions` at 0 rows and `solid_queue_jobs`
empty, so `DailyDigestJob` had **never** run and no digest push had ever been delivered.
`ExpireStaleJobPostsJob` survived only because `GET /api/intake` enqueued it, and that one screen's
read had not happened since 2026-10-04 — leaving 133 `removed` JobPosts past their purge deadline.
`MaintenanceScheduler` is the trigger now (one thread, `MAINTENANCE_SCHEDULER_ENABLED=true` on the
Railway `api` service). When adding a recurring job here, add it to `MaintenanceScheduler::TASKS`,
never to `recurring.yml`, and do not enable Railway Serverless on `api` — a sleeping deployment is
not ticking.

### 2026-12-02 — America/Vancouver is UTC-7 year-round in tzdata 2026f; never pin a UTC hour in a spec
BC's permanent-DST change landed in tzdata: from 2026-11-01 `America/Vancouver` is `-07:00` and
labelled `MST`, so a December "8am Pacific" is 15:00 UTC, not 16:00. A spec asserting a hardcoded
UTC hour for a zone-local target therefore pins a tzdata release and fails on a host or image with
different data — derive it from `utc_offset` instead (`spec/services/maintenance_scheduler_spec.rb`).
The same caveat applies in reverse at runtime: the target hour resolves against the *container's*
tzdata, so a stale image can shift a scheduled job by an hour.

### 2026-12-02 — A fresh api/ checkout needs bundler 4.x and a writable gem path
`bundle install` in `api/` fails twice on a clean machine: the system bundler (2.4.19) cannot read a
lockfile generated by 4.0.13, and the default install target `/var/lib/gems` is not writable, which
surfaces as `Bundler::PermissionError` and then a misleading "An error occurred while installing
rake". Fix with `gem install bundler -v 4.0.13 --user-install` plus
`bundle config set --local path "$HOME/<dir>"` (`api/.bundle` is gitignored, so this does not dirty
the tree — do not install into `vendor/bundle`, which is not ignored). Until that is done
`bin/rubocop` and `bundle exec rspec` both abort with `Bundler::GemNotFound`, not a code error.

### 2026-12-02 — The api image's tzdata is older than the host's; check the offset it actually uses
The deployed scheduler reported `target_at: 2026-12-02T04:00:00-08:00` while the same code on a
WSL host with tzdata 2026f reported `-07:00`, because the Railway api image predates BC's
permanent-DST change. Consequence: a target hour resolves against the *container's* rules, so
"08:00 America/Vancouver" currently fires at 16:00 UTC — 09:00 on the owner's real clock. Read the
offset back from `railway ssh --service api 'bin/run-maintenance --status'` rather than assuming the
host's zoneinfo; `MAINTENANCE_TIME_ZONE=America/Phoenix` (permanently -07:00 in every tzdata
release) pins the intended hour without rebuilding the image.

### 2026-12-02 — The digest has no delivery target: zero push subscriptions in production
With the scheduler live, `DailyDigestJob` ran and logged `no-op (no recently scored posts)`: of 1,369
JobPosts only ONE is `scored` and none in the last 24h, because deterministic triage leaves inbound
postings `deferred`/`filtered` (AGENTS.md 2026-09-08 saw the same thing break the tracker). Separately
`push_subscriptions` is empty, so even a populated digest would end in `WebPushDispatcher`'s skipped
path. A green "digest ran" log line therefore proves the schedule, not delivery — check
`scoring_status` counts and `push_subscriptions` before concluding the digest works.

### 2026-12-03 — Apply-session routes: account walls decide the yield, not fit
Across 45 newest un-applied postings (Glassdoor + LinkedIn), only 22 could be applied to without
creating an account; 12 were hard walls and 6 had expired since intake. The walls are the binding
constraint on an apply session, so triage must classify route AND sign-in requirement before any
fill agent runs: Workday tenants, SAP SuccessFactors, iCIMS candidate logins, Avature (EA's "first
time applicant" path ends in required password fields), `amazon.jobs`, Oracle/Taleo, Dayforce and
bank portals all force an account, while Greenhouse, Lever, Ashby, SmartRecruiters, Workable,
Recruitee, Indeed Apply and LinkedIn Easy Apply do not. One cheap read-only scout over ~18
postings per run is far cheaper than one fill agent per job rediscovering the same block
(~145k vs ~160k tokens each, with nothing to show for a blocked one). Full hazard list is now in
the apply-session skill's `references/job-brief.md` (all three mirrored copies).

### 2026-12-03 — Indeed's stored resume can be stale while claiming "Uploaded today"
An Indeed Apply flow served a stored resume labelled "Uploaded today" whose text was the previous
CV export; the agent caught it only by reading the review page's resume preview. The old job-brief
instruction ("if its upload date matches the current CV, keep it") was therefore actively wrong and
has been replaced with a read-the-preview check. Indeed also prefills FALSE screener answers for
this owner (a "Yes" to living in Vancouver when he lives in Calgary, "2 years" of AI experience)
and leaves stray single-word leftovers in free-text boxes from earlier applications ("Python",
"React", "PostgreSQL"). Read every prefilled value, textareas included, before submitting.
Separately: a visible reCAPTCHA checkbox above Submit is **per-posting**, not per-account — the
same posting produced one on two separate attempts while other Indeed jobs the same hour submitted
through an invisible widget. Indeed still holds only one in-progress application per account, so a
parked form blocks the whole Indeed chain.

### 2026-12-03 — Résumé figures should be cumulative so they cannot go stale into a false claim
The BFR résumé entry still described the project's first 10 days and had drifted badly from
production. It now quotes cumulative, rounded-down totals (22,000+ players, 340+ guilds, 1.7M+
battles) and drops the two point-in-time numbers that can fall (requests per day, Discord member
count), keeping the launch milestone beside the current total so growth still reads without naming
a date. Source of truth is `My_Portfolio/src/data/resume.json` → `npm run publish:resume`
(`export:cv` needs the dev server up: `PORT=3111 npm run dev`, then
`CV_EXPORT_ORIGIN=http://localhost:3111 npm run export:cv`), and `sync:resume` needs
`WAUNDER_BASE_URL` + `WAUNDER_APP_SECRET` in the environment. Live BFR counts come from the
hosted Supabase REST API, which caps every response at 1000 rows no matter the `limit`, so any
aggregate needs Range-header pagination — an unpaginated `sum()` silently under-reports (it gave
146,945 battles instead of 1,716,889). The pooler's Postgres port did not answer from WSL.

### 2026-12-07 — Playwright MCP profile dirs are hash-keyed, so ATS sign-ins never survived
The apply-session skill has always required a "persistent-profile" Playwright MCP, but the plugin
server's profile lives in `~/.cache/ms-playwright-mcp/mcp-chrome-<hash>/` and the hash changed on
every recent session (Dec 2 → `ef3ada2`, Dec 3 → `18a7dc1`, Dec 7 → `a1cc237`), so a login the owner
completed was written to a directory nothing opened again. The new `playwright-apply` server in
`.mcp.json` pins `--user-data-dir ${HOME}/.waunder/apply-profile` (0700, `--browser chrome` so the
profile stays loadable); the `.claude` SKILL.md now names that server, while the Codex copies keep
their `--extension` setup, which already persists because it drives the owner's real Chrome.
`waunder-api.sh cleanup` only touches `.apply-session/` and `.playwright-mcp/`, so sign-ins are safe
— a comment in the script now says never to add the profile. Account walls split into
`needs_account: <vendor>` (still `blocked`, never create one) and `signin_required: <vendor>`
(resumable: the owner signs in, then the same subagent continues via SendMessage); bank portals stay
blocked either way. Deliberately NOT Camoufox: two back-to-back launches with identical options
re-rolled `screen.width/height` (2560×1440 → 1920×1080), `webGl:vendor` (nouveau → NVIDIA), and the
webcam/speaker labels, so a stored session returning on "new hardware" reads as account sharing —
Chromium reports the real machine identically every launch, which is what a logged-in session wants.

### 2026-12-07 — Pinned apply profile works; IBM's idle timeout takes the sign-in with it
The `playwright-apply` server's pinned `--user-data-dir` (AGENTS.md 2026-12-07 above) is confirmed in
practice: one session established LinkedIn, Indeed, Glassdoor, amazon.jobs, Intact Workday and IBMid
sign-ins and reused them across two scout passes and seven fills with zero authwalls, surviving a
`browser.close()`, a hard process kill and a full machine reboot (237M profile, cookies intact).
Clear `SingletonLock`/`SingletonCookie`/`SingletonSocket` after an unclean shutdown or Chrome will not
relaunch. One caveat worth planning around: **IBM's careers flow (careers.ibm.com + IBMid) expires well
under an hour of idle and takes the IBMid session with it, not just the wizard state** — so "agent fills,
owner finishes one field later" fails twice over. Where a form has an owner-only field, get the value
before the fill starts, not after.

### 2026-12-07 — Enterprise ATS forms can have no tailoring surface at all
Intact's Workday tenant and IBM's careers platform both have **no cover-letter upload, no "why are you
interested", and no free-text field** (IBM's only textarea is conditional on a non-Canadian work-auth
answer). On those forms the entire fit case reaches the employer through the résumé alone, so an agent
must NOT hijack a structured field to pitch — note it and tell the owner to take the story to the
recruiter instead. Related: Workday on `intactfc` allows **no guest apply** — "Apply Manually" lands on
Create Account, and the tenant's own progress bar lists "Create Account/Sign In" as step 1 of 6, so
neither "Autofill with Resume" nor "Apply With LinkedIn" (OAuth that still provisions an account) avoids
it. Both platforms' ethnicity questions offer only nationality buckets with no Asian/East Asian option;
choose prefer-not-to-answer rather than inventing a nationality, and prefer IBM's required
day-and-month-of-birth field being answered from the owner's own standing answers.

### 2026-12-07 — WSLg leaves a ghost Chrome window; the real one is still live
After a frozen headed Chrome, `browser.close()` left a dead compositor surface painted on screen while
the replacement window never raised, so the owner saw a "hung" browser and no new one. There was no
process to kill: `ps` showed only the MCP server (node) plus the new Chrome tree. Diagnose with
`xwininfo -root -children`, which names the live window and its geometry, and `xrandr`, which reveals a
multi-monitor layout the window may have opened onto. `page.setViewportSize` does NOT resize the OS
window, so it cannot force a repaint; tearing the whole Chrome tree down and relaunching does. Note
`pgrep -f "<pattern>"` matches the running script's own command line and will kill its own shell — match
on `/opt/google/chrome/chrome` and exclude `$$` instead.

### 2026-12-11 — Assessment-prep banks: YAML colons, a memoized bank, and api/.env's DATABASE_URL
The prep banks in `api/config/assessment_prep/*.yml` are plain YAML, so an unquoted list item
containing `": "` (e.g. `- rehearse this loop: run the tests`) parses as a one-key mapping, and the
PWA's zod schema then rejects the whole `/api/prep` payload as "Could not load data" — quote such
lines; `bank_spec.rb` now asserts the coding step is all strings. `AssessmentPrep::Bank` memoizes
per process, so a running `rails s` keeps serving the old bank after an edit until restarted.
For a local browser check, do NOT `source api/.env` wholesale: it carries a `DATABASE_URL` that is
not the local dev database (Rails answered `NoDatabaseError: railway`); export only
`APP_SHARED_SECRET`/`SESSION_SECRET`. Keep bank content out of chat with the owner: the keys are
practice material they asked not to see before attempting.

### 2026-12-11 — Repository-task scenarios run in Pyodide; validate them in the same runtime
The prep repository task runs pytest in the browser via Pyodide (module worker, CDN-loaded at the
version in `web/src/lib/pyodide/version.ts`, which must match the `pyodide` devDependency).
Scenarios must be stdlib-only with an injected clock, because Pyodide has no threads, network or
real sleep, and `zoneinfo` data may be missing, so use fixed-offset timezones. After editing one,
run `cd web && npm run check:repo-tasks`: it uses the browser's own `harness.py` under Node.
Hidden tests are copied flat into `_hidden/`, so their file names must be unique per scenario,
and they are named `test_bN_*` / `test_regression_*` because the scorer groups by that prefix.
Two gotchas: `sys.dont_write_bytecode` must stay on, or rewritten files can run stale `.pyc`;
and React's development double-mount disposes the runner mid-load, so a disposed run raises
`RunnerStoppedError`, which the grader treats as "retry" rather than a failing grade.

### 2026-12-13 — Subprocess bin specs need a non-transactional group; NeetCode slugs live in its bundle
A spec that runs a `bin/*` executable which writes rows (`spec/bin/prep_problems_spec.rb`) cannot
clean up with `after { Model.delete_all }`: that delete runs inside the example's transaction and
is rolled back, while the subprocess's rows (written over its own connection) persist and break
the next run. Set `self.use_transactional_tests = false` and delete in an `around` hook. Separately,
neetcode.io is a client-rendered SPA (every `/problems/<slug>` answers 200 with the same shell), so
a NeetCode slug cannot be verified by fetching its page; the authoritative mapping is the `ncLink`
field next to each problem in the site's `main.*.js` bundle (`blind75:!0` marks the list).

### 2026-12-15 — One `g` regex + recursion is an OOM, not a wrong answer
`lib/markdown.ts`'s inline scanner recurses into the content of every emphasis and link. Holding
the scanner in a module-level `const … /g` made a nested call reset `lastIndex`, so the outer loop
re-read text it had already consumed and the test run died with "Reached heap limit", 50 seconds
in, pointing at the test file rather than the parser. Build the `RegExp` from a source string
inside the function instead. Note `npx vitest run <file>` is the way to see it: the OOM kills the
worker, and the pool reports it as `SIGABRT during started state`, which reads like a harness
fault.

### 2026-12-15 — Prep notes render through a hand-rolled parser, never HTML
`components/prep/rich-text` used to show only paragraphs and fences, so a note written with `##`
headings and `-` bullets came out as one wall of text (that is what the owner saw). It now renders
`lib/markdown`'s block/inline tree as React elements — no `dangerouslySetInnerHTML`, so neither a
note nor an assistant reply can inject markup and no sanitizer is needed. `safeHref` keeps
`javascript:`/`data:` out, leaving the source visible as literal text. Keep it that way: swapping
in a Markdown library that emits HTML would make the LLM-written repo-task replies an injection
surface. Notes open rendered when there are any, and in the textarea when there are none.

### 2026-12-15 — Pyodide's second mode: one snippet plus timed checks
`harness.py` now has `run_script(code, cases)` beside `run_tests(target)`: it compiles first (so a
syntax error is reported as one, with the owner's line numbers), exec's the solution, then `eval`s
each check on its own with `perf_counter`. Two details that matter: the judge preamble
(`typing`/`collections`/`ListNode`/`TreeNode`) is exec'd into the namespace as a **separate unit**
rather than prepended to the source, or every traceback line number would be off by its length;
and per-case stdout is sliced out of the shared buffer by offset (`buffer.tell()` before, slice
after), since Pyodide has one stdout for the lot. `runner.ts`'s pending map now carries a parser
per waiter so both protocols share one timeout/termination path.

### 2026-12-15 — The two GitHub sync directions must not share a directory
NeetCode's own integration writes `Data Structures & Algorithms/<nc-slug>/submission-N.py` on a
schedule the app has no say in, so `NeetcodeSync` only ever **reads** that tree and writes under
`waunder/<category>/<slug>.py`. Pull imports only into problems whose solution here is empty —
otherwise a nightly job would replace a reworked solution with an older submission. Push compares
`GithubContentsClient.blob_sha` (Git's own `sha1("blob <len>\0" + bytes)`, computed locally)
against the SHA already in the tree, so an unchanged problem costs no request and no commit; that
is what makes a daily job safe. Reads need no token (the repo is public), so only `write` raises
`MissingTokenError` — an owner without `GITHUB_TOKEN` still gets the import half. Each path
segment is escaped separately, because that directory name really does contain a space and an `&`.

### 2026-12-15 — Complexity is the LLM half; correctness is the Pyodide half
`AssessmentPrep::SolutionAnalyzer` asks OpenRouter for time/space complexity, reasoning and
*concerns*, and is explicitly told not to claim the solution is correct — correctness comes from
the owner's checks, which actually execute in the browser. Keep that split: a model's "looks
right" rendered beside real test results makes the weaker signal look like the stronger one, and
`solution-analysis.test.tsx` asserts no verdict word reaches the DOM. The result is cached in
`prep_problem_notes.analysis` (jsonb) with a SHA-256 of the solution it read; a changed solution
shows the old analysis with a `stale` flag rather than hiding it. `normalize` drops unknown keys
and coerces types, so a model answering with a nested object cannot reach the column or the client.

### 2026-12-15 — Adding anything to MaintenanceScheduler::TASKS breaks nine specs, correctly
`spec/services/maintenance_scheduler_spec.rb` and `spec/bin/run_maintenance_spec.rb` assert the
full fired-task list, so a new `Task.new(...)` fails them whatever hour you choose — that is the
point, and the fix is to update the lists, not to pick a quiet hour. `web/` has the same shape of
tripwire in three places: `src/api/endpoints.test.ts` pins the exported endpoint names,
`src/components/ui/ui.test.tsx` pins `package.json`'s runtime dependency list, and the prep
request spec pins the serialized key set. Expect to touch all of them when adding an endpoint, a
dependency or a response field.

### 2026-12-15 — Default checks are config, validated against an answer key kept out of the repo
Each Blind 75 problem in `api/config/assessment_prep/blind75.yml` now carries `checks`: the calls
a judge would run, seeded into the Run panel so the owner never types test cases. They name
NeetCode's method and `web/src/lib/prep-checks.ts` renames the call to whatever single public
method the owner's own solution defines, so `containsDuplicate` and `hasDuplicate` both work.
Every check must be a single Python *expression* — which is what rules out a solution in disguise,
since no statement compiles in eval mode — so problems solved in place go through the preamble's
`mutate(obj, call)` and linked lists, trees and graphs through `make_*`/`read_*`. Validate with
`cd web && npm run check:problem-checks`; add `--references DIR` to run them against reference
solutions, which is the only way to know an expected value is right and is why that directory
lives outside this repository. Two traps this caught: `json.dumps(run_script(...))` double-encodes
(run_script already returns JSON) so every field reads as `undefined` and every problem passes
without running, and `sorted(map(sorted, ...))` on a list of coordinates sorts each pair, turning
row 3 column 0 into `[0, 3]` — normalise with `map(list, ...)` and sort only the outer list.

### 2026-12-15 — A nested docstring closes SCRATCH_PREAMBLE
`harness.py` holds the judge preamble as one `"""..."""` string, so a `"""docstring"""` on a
helper inside it ends the literal early and the whole module fails to import with "unterminated
string literal" pointing at a line far below the real cause. Use `#` comments inside the preamble.

### 2026-12-15 — An effect that persists state also fires on mount, which poisons a later default
The Run panel's scratch pad saved itself from `useEffect(..., [slug, scratch])`, so simply opening
a problem wrote `""` for it. That was invisible until default checks arrived and the seed read
`saved ?? defaults` — every problem the owner had ever opened now had a saved empty string that
outranked the checks, so the feature looked completely dead on exactly the problems they use most
while working perfectly in tests and on a fresh profile. Two fixes, both worth copying: persist
from the change handler (an edit is an intention; a mount is not), and treat a blank stored value
as nothing stored. When adding a default to state that was previously persisted unconditionally,
assume the old code already wrote a value for every user and decide what that value should mean.
