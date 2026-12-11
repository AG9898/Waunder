# DECISIONS.md — Architectural Decision Log

> **Open decisions:** Do not resolve without explicit instruction from the project owner.
>
> **To resolve an open decision:**
> 1. Move the block to the Resolved section.
> 2. Fill in the `Resolved` date and `Decision` / `Why` fields.
> 3. Update any docs affected ([ARCHITECTURE.md](ARCHITECTURE.md), [CONVENTIONS.md](CONVENTIONS.md), etc.).
> 4. Update this file in the same commit.
>
> **To add a new open decision:** copy the template below and assign the next OPEN-XX number.
> To add a resolved decision: copy the resolved template and assign the next RESOLVED-XX number.

---

## Open Decision Template

```
### OPEN-XX — <Short Decision Title>

**Question:** <What needs to be decided? State it as a precise question.>

**Context:** <Why does this matter? What are the constraints or tradeoffs involved?
What existing code or docs does this affect?>

**Options under consideration:**
1. **Option A** — description. Tradeoff: ...
2. **Option B** — description. Tradeoff: ...

**Blocking:** <What tasks or features are blocked until this is resolved? Or "Nothing currently blocked.">

**See also:** <links to related docs or tasks>
```

---

## Resolved Decision Template

```
### RESOLVED-XX — <Short Decision Title>

**Resolved:** YYYY-MM-DD

**Decision:** <The choice that was made. State it precisely.>

**Why:** <The rationale. What constraints, data, or priorities drove this choice?>

**Alternatives rejected:** <What was considered and why it was ruled out.>

**Affects:** <Which parts of the system or which docs are impacted. Link them.>
```

---

## Open Decisions

### OPEN-01 — When to introduce a durable high-volume job backend

**Question:** When, if ever, should Waunder replace low-cost in-process Active Job execution with a resident durable queue such as Solid Queue or Redis + Sidekiq?

**Context:** RESOLVED-21 prioritizes the single-user app's idle Railway cost and uses one bounded in-process thread. Persisted domain records make owner actions and held intake retryable, but in-flight jobs are not durable across process restarts. Reopen this when volume or delivery guarantees justify resident queue memory.

**Options under consideration:**
1. **Stay on bounded async Active Job** — lowest idle memory; in-flight work is retryable but not durable.
2. **Restore Solid Queue resident processes** — durable Postgres jobs without Redis, at the measured cost of several Rails processes.
3. **Add Redis + Sidekiq** — highest throughput at the cost of another Railway service and operational surface.

**Blocking:** Nothing currently blocked.

**See also:** RESOLVED-10, RESOLVED-21, [`ARCHITECTURE.md`](ARCHITECTURE.md), [`ENV_VARS.md`](ENV_VARS.md)

---

## Resolved Decisions

### RESOLVED-01 — Frontend is a go-app WebAssembly PWA, not a native iOS app

**Resolved:** 2026-06-09

**Decision:** Build the frontend as a Go + go-app WebAssembly Progressive Web App, installable to the iPhone home screen. No native iOS build.

**Why:** Waunder is a solo, single-user app. The Apple native pipeline (Apple Developer account, macOS/Xcode signing, TestFlight distribution) buys nothing here. A PWA installs to the home screen with its own icon, runs full-screen standalone, and supports web push — without that overhead.

**Alternatives rejected:** Native iOS app distributed via the App Store / TestFlight — rejected for the toolchain and distribution cost with no single-user benefit.

**Affects:** [`ARCHITECTURE.md`](ARCHITECTURE.md), the `web/` service.

---

### RESOLVED-02 — Hosting on Railway: three services plus managed PostgreSQL

**Resolved:** 2026-06-09

**Decision:** Host on Railway as three services in one project — `web` (Go + go-app PWA server), `api` (Rails API), and `worker` (Playwright automation) — plus managed PostgreSQL, communicating over Railway's private network.

**Why:** A single Railway project keeps the three services co-located and able to talk over the private network without traversing the public internet, with managed Postgres avoiding self-hosted database operations.

**Alternatives rejected:** Multi-provider or self-managed hosting — unnecessary operational overhead for a single-user app.

**Affects:** [`ARCHITECTURE.md`](ARCHITECTURE.md) (deployment), [`ENV_VARS.md`](ENV_VARS.md).

---

### RESOLVED-03 — The web Go server reverse-proxies `/api/*` to Rails over the private network

**Resolved:** 2026-06-09

**Decision:** The `web` Go server reverse-proxies all `/api/*` requests server-side to the `api` service over Railway's private network. The browser only ever talks to the `web` origin.

**Why:** Keeps the frontend same-origin (no CORS), keeps service-worker scope and web-push registration clean, and means the Rails API needs no public domain. The Rails base URL is supplied via the `API_INTERNAL_URL` environment variable.

**Alternatives rejected:** Exposing Rails on its own public domain and having the browser call it cross-origin — would require CORS handling and complicate service-worker/push scope.

**Affects:** [`web/Caddyfile`](../web/Caddyfile) (originally `web/main.go`), [`ARCHITECTURE.md`](ARCHITECTURE.md), `API_INTERNAL_URL` in [`ENV_VARS.md`](ENV_VARS.md).

---

### RESOLVED-04 — Notifications via the Web Push API (VAPID), not FCM/APNs

**Resolved:** 2026-06-09

**Decision:** Deliver notifications through the Web Push API using VAPID keys, dispatched to the service worker that go-app generates. This replaces the earlier FCM/APNs plan.

**Why:** Web Push is PWA-native and requires no native push infrastructure. A once-daily digest fits its delivery characteristics.

**Alternatives rejected:** FCM / APNs — require native push infra and tie back to the native pipeline rejected in RESOLVED-01.

**Constraint:** iOS web push requires iOS 16.4+ and the PWA to be installed to the home screen; the notification flow must detect and guide the user through install when push is requested.

**Affects:** `web/` (push subscription flow, service worker), `api/` (push dispatch), VAPID keys in [`ENV_VARS.md`](ENV_VARS.md).

---

### RESOLVED-05 — First job-discovery path is forwarded job-alert emails via Mailgun

**Resolved:** 2026-06-09

**Decision:** The first ingestion path is forwarded job-alert emails received through Mailgun inbound routes, parsed into normalized job records. Broad scraping is out of scope as the first path.

**Why:** Forwarded alerts from known senders (LinkedIn, Indeed, Glassdoor) have stable formats that can be parsed deterministically, and avoid the fragility and policy risk of broad scraping.

**Alternatives rejected:** Broad web scraping as the first ingestion path — higher fragility, maintenance, and policy risk.

**Affects:** `api/` (Mailgun inbound webhook handling, `POST /webhooks/mailgun/inbound`), [`PRD.md`](PRD.md) scope.

**Superseded by:** RESOLVED-13 (2026-06-09) — the inbound email *provider* changed from Mailgun to Resend (`POST /webhooks/resend/inbound`, Svix-signed). The email-first, deterministic-parse ingestion principle from this decision still holds; only the vendor and webhook/signature mechanics changed.

---

### RESOLVED-06 — LLM provider is OpenRouter, model configurable by env var

**Resolved:** 2026-06-09

**Decision:** Use OpenRouter as the LLM gateway, requesting structured JSON responses where supported. The model is configurable per environment via `OPENROUTER_MODEL`.

**Why:** OpenRouter provides a single gateway across models, and keeping the model env-configurable allows cost/quality tuning without code changes.

**Alternatives rejected:** Hardcoding a single provider/model — would couple the app to one vendor and require code changes to tune.

**Affects:** `api/` (LLM orchestration), `OPENROUTER_*` in [`ENV_VARS.md`](ENV_VARS.md).

---

### RESOLVED-07 — Sensitive resume/profile fields encrypted at rest

**Resolved:** 2026-06-09

**Decision:** Encrypt sensitive resume/profile fields at rest using Active Record Encryption.

**Why:** This is a single-user private app holding personal resume/profile data; encrypting sensitive fields at rest limits exposure if the database is compromised.

**Alternatives rejected:** Storing sensitive fields in plaintext — unacceptable for personal data.

**Affects:** `api/` models, Active Record Encryption keys in [`ENV_VARS.md`](ENV_VARS.md), [`CONVENTIONS.md`](CONVENTIONS.md).

---

### RESOLVED-08 — Prefer deterministic scripts over LLM where formats are predictable

**Resolved:** 2026-06-09

**Decision:** Where input formats are predictable, use deterministic scripts rather than LLM calls — ATS route detection from URL patterns, ATS detection from careers-page content, known-sender email parsing, application route-preference ranking, and form fill for supported ATS platforms. Fall back to the LLM only when no pattern matches or the input is novel/unstructured.

**Why:** Deterministic logic is cheaper and more reliable than LLM calls for structured, recognizable input.

**Alternatives rejected:** Routing all parsing/detection through the LLM — higher cost and lower reliability for structured input.

**Affects:** `workers/` (form fill, ATS detection), `api/` (parsing, route ranking).

---

### RESOLVED-09 — Prefer canonical employer/ATS application routes over job-board automation

**Resolved:** 2026-06-09

**Decision:** Separate where a job was discovered from where it should be submitted, and prefer canonical employer/ATS routes when they can be found. Preference order: Direct ATS / company application URL > company careers page > job-board external apply URL > LinkedIn Easy Apply / Indeed Apply / Glassdoor Apply > manual apply only.

**Why:** Canonical ATS routes are more stable and lower-risk to automate than job-board account automation. Example: a Glassdoor posting that links to Greenhouse is a Glassdoor discovery source with Greenhouse as the preferred application route.

**Alternatives rejected:** Always applying through the discovery source / job-board account — more fragile and higher-risk than the underlying ATS.

**Affects:** `ApplicationRoute` resolution in `api/`, [`PRD.md`](PRD.md), [`ARCHITECTURE.md`](ARCHITECTURE.md).

---

### RESOLVED-10 — Database-backed background jobs (solid_queue) initially

**Resolved:** 2026-06-09

**Decision:** Use database-backed background jobs via solid_queue (with solid_cache and solid_cable) initially, with no Redis. Introduce Redis/Sidekiq only if job needs outgrow database-backed queuing.

**Why:** Postgres-backed queuing is sufficient for a once-daily digest and low submit volume, and avoids the cost and operational surface of an additional Redis service.

**Alternatives rejected:** Standing up Redis + Sidekiq from day one — premature infra for the current workload.

**Affects:** `api/` (jobs, cache, cable), conditional `REDIS_URL` in [`ENV_VARS.md`](ENV_VARS.md). See also OPEN-01.

---

### RESOLVED-11 — Repository is a monorepo

**Resolved:** 2026-06-09

**Decision:** Waunder is a single monorepo containing `web/`, `api/`, `workers/`, and `docs/`.

**Why:** A single repo keeps the three tightly-coupled services and shared docs versioned together for a solo project, simplifying coordination of cross-service changes.

**Alternatives rejected:** Separate repositories per service — more coordination overhead for no single-developer benefit.

**Affects:** Repository structure (see [`AGENTS.md`](../AGENTS.md)), [`ARCHITECTURE.md`](ARCHITECTURE.md).

---

### RESOLVED-12 — Trusted automated submit only after explicit per-application approval

**Resolved:** 2026-06-09

**Decision:** Automated trusted submit is allowed only when all hold: the user explicitly approves the prepared application (per application), the target platform is supported, the form contains no unknown or sensitive fields requiring manual review, and the worker can produce an auditable status result. Initial targets: Greenhouse, Lever, Ashby, and LinkedIn Easy Apply.

**Why:** Submitting an application is an irreversible, identity-bearing action; gating it on explicit per-application approval and auditable status prevents unintended or incorrect submissions. LinkedIn Easy Apply is higher-risk and sits behind an explicit feature flag (see RESOLVED-15).

**Alternatives rejected:** Fully autonomous submission without per-application approval — unacceptable risk of incorrect or unwanted applications.

**Affects:** `workers/` (safety gating), [`PRD.md`](PRD.md), [`CONVENTIONS.md`](CONVENTIONS.md). See also RESOLVED-15.

---

### RESOLVED-13 — Inbound email provider is Resend (inbound-only), replacing Mailgun

**Resolved:** 2026-06-09

**Decision:** Use Resend for inbound job-alert email ingestion. Forwarded alerts hit a Resend-verified receiving domain; Resend parses them and POSTs an `email.received` event to Rails at `POST /webhooks/resend/inbound`, verified via the Svix signature headers (`svix-id`, `svix-timestamp`, `svix-signature`). This supersedes the Mailgun choice in RESOLVED-05. Outbound email is **out of scope** for the MVP — the app sends no email (owner notifications are Web Push per RESOLVED-04, LinkedIn outreach is manual-send per RESOLVED-12), so no Resend sending domain or `RESEND_API_KEY` is configured.

**Why:** Resend supports inbound parsing with Svix-signed webhooks and durable storage if the webhook is down, with simpler DX than Mailgun for this single-user app. Since Waunder never sends email, only the inbound surface is wired.

**Alternatives rejected:** Mailgun inbound (RESOLVED-05) — superseded for DX. Adding Resend outbound — unused surface for the MVP; revisit only if an email digest fallback to Web Push is ever wanted (Phase 2).

**Affects:** `api/` (`POST /webhooks/resend/inbound`, Svix signature validation), `RESEND_WEBHOOK_SECRET` / `RESEND_INBOUND_DOMAIN` in [`ENV_VARS.md`](ENV_VARS.md), [`ARCHITECTURE.md`](ARCHITECTURE.md), [`PRD.md`](PRD.md).

---

### RESOLVED-14 — Single-user auth: shared-secret session cookie + worker bearer token

**Resolved:** 2026-06-09

**Decision:** Authenticate the single owner via a shared passphrase exchanged at `POST /api/session` for a signed, HTTP-only session cookie; `Api::BaseController` enforces the session on all `/api` endpoints except health. The worker authenticates service-to-service with a static `WORKER_SERVICE_TOKEN` bearer on its task-pull/report endpoints. This resolves the former OPEN-02 to its Option 1.

**Why:** Simplest model that fits a single-user, same-origin app behind the Go proxy. The shared secret (`APP_SHARED_SECRET`) plus a cookie-signing secret (`SESSION_SECRET`) cover the browser; a separate worker token cleanly scopes machine-to-machine access without entangling it with the human session.

**Alternatives rejected:** Single bearer token for both browser and worker (Option 2) — conflates human and machine sessions. Device-bound PWA session (Option 3) — more complex on iOS PWA for no single-user benefit.

**Affects:** `api/` (`Api::BaseController`, `POST /api/session`, worker auth guard), `APP_SHARED_SECRET` / `SESSION_SECRET` / `WORKER_SERVICE_TOKEN` in [`ENV_VARS.md`](ENV_VARS.md), [`ARCHITECTURE.md`](ARCHITECTURE.md) (Auth), [`CONVENTIONS.md`](CONVENTIONS.md).

---

### RESOLVED-15 — Ship LinkedIn Easy Apply trusted-submit behind a flag (default off) in the MVP

**Resolved:** 2026-06-09

**Decision:** Include the LinkedIn Easy Apply worker handler in the MVP codebase, gated behind `LINKEDIN_EASY_APPLY_ENABLED` (default `false`). The Greenhouse/Lever/Ashby handlers ship enabled. This resolves the former OPEN-03 to its Option 1.

**Why:** Keeps the higher-risk path present and ready to enable without exposing it by default, while the lower-risk ATS targets carry the MVP.

**Alternatives rejected:** Deferring LinkedIn Easy Apply entirely — would require a later re-integration pass; the flag default-off already neutralizes the risk.

**Affects:** `workers/` (`src/ats/`), `LINKEDIN_EASY_APPLY_ENABLED` in [`ENV_VARS.md`](ENV_VARS.md), [`PRD.md`](PRD.md). See also RESOLVED-12.

**Implemented (WORKER-03):** `workers/src/ats/linkedin_easy_apply.ts` provides the handler and `registerLinkedInEasyApplyIfEnabled(env)`; it does not self-register on import (unlike the always-on handlers). `index.ts` invokes the helper once at load, registering the handler only when `LINKEDIN_EASY_APPLY_ENABLED` is truthy. When off, the handler is absent from the registry and `processTask` fails safely as for any unsupported ATS.

---

### RESOLVED-16 — Include lightweight manual job/link entry in Phase 1

**Resolved:** 2026-06-09

**Decision:** Add a lightweight manual job/link entry path (an authenticated endpoint plus a small PWA form) in Phase 1 as a fallback to email ingestion, so the owner can capture self-found postings. The submitted URL/paste flows into the same normalize → route-resolve → score pipeline. This resolves the former OPEN-04 to its Option 1.

**Why:** Email ingestion misses postings the owner finds directly; a small manual-entry surface closes that gap immediately for little added scope.

**Alternatives rejected:** Deferring to Phase 2 — leaves an ingestion gap through the entire MVP.

**Affects:** `api/` (manual-entry endpoint), `web/` (entry form), [`PRD.md`](PRD.md).

---

### RESOLVED-17 — Single OpenRouter model; default `nex-agi/nex-n2.5-pro:free`

**Resolved:** 2026-06-09 (default model revised 2026-06-22 and 2026-09-09)

**Decision:** Use a single `OPENROUTER_MODEL` for all LLM calls (scoring, summaries, drafts, and focused cover letters) — no per-task model tiers. This resolves the former OPEN-05 to its Option 1. On 2026-09-09 Gemma's free endpoint exhausted its retries with HTTP 429 during a real cover-letter evaluation. The live OpenRouter catalog listed `nex-agi/nex-n2.5-pro:free` as a free 262K-context model supporting JSON response format and structured outputs. A bounded probe using the local portfolio resume and a live Waunder job returned valid cover-letter JSON in 13.8 seconds only when Nex's default high reasoning was disabled, so it replaces Gemma and the client defaults its reasoning effort to `none`. `OPENROUTER_REASONING_EFFORT` remains available when a deliberate override is needed. Free models remain volatile and request-limited; the client retains retry and balanced-JSON parse fallback, and the model is revisited when real generation starts failing.

**Why:** Single-user, cost-sensitive app; one model keeps configuration and routing simple, and a working free model keeps spend at zero. OpenRouter's free tier is volatile, so the choice is revisited when the configured free model starts failing.

**Alternatives rejected:** Per-task model tiers (Option 2) — extra config/routing for no current benefit. A paid default — unnecessary spend for the MVP.

**Exception (2026-12-11):** the owner-only assessment-prep repository task is not product
generation: its IDE assistant and its post-grading review deliberately use stronger paid models
(`PREP_ASSISTANT_MODEL`, default `anthropic/claude-haiku-5.5`; `PREP_REVIEW_MODEL`, default
`anthropic/claude-sonnet-5.5`), because a free model's latency and rate limits would make a timed
practice session unrealistic. Each call is owner-initiated and bounded (60 assistant messages per
attempt; one review per graded attempt). Every product LLM call still uses `OPENROUTER_MODEL`.

**Affects:** `api/` (OpenRouter client, scoring/draft jobs), `OPENROUTER_MODEL` default in [`ENV_VARS.md`](ENV_VARS.md). See also RESOLVED-06.

### RESOLVED-18 — Resume comes from the portfolio's JSON Resume via push-on-export, not PDF parsing

**Resolved:** 2026-06-10

**Decision:** The owner's external portfolio project (`My_Portfolio`, a Next.js app) is the single source of truth for the resume. It maintains a canonical JSON Resume object (`src/data/resume.json`) and exports `cv.pdf` + `CV_AG.md`. A `sync:resume` step in its export pipeline pushes all three artifacts to Waunder at `POST /api/profile/resume` (authenticated by opening a shared-secret session). Rails maps them **deterministically** into the singleton `Profile` and a primary `ResumeDocument` via `ResumeJsonImporter` — **no LLM and no PDF/OCR parsing** — because the JSON is already clean structure. The JSON becomes `parsed_structure`, the markdown becomes `raw_text`, and the PDF is attached via Active Storage as the file a worker uploads to an ATS form. This reshapes PROFILE-01 from "upload a PDF and LLM-parse it" to "ingest a JSON Resume + PDF and map it." A manual upload UI (WEB-04) remains a fallback on the same endpoint.

**Why:** The portfolio already produces clean, canonical structured data; re-deriving it by OCR/LLM-parsing the exported PDF would be strictly lossy and add cost/failure surface for no benefit. Push-on-export triggers a sync exactly when the resume changes, needs no polling job, and never exposes the resume JSON (which carries email/phone PII) at a public URL.

**Alternatives rejected:** Upload-and-parse a PDF (original PROFILE-01 scope) — lossy and unnecessary given canonical JSON exists. Pull from a published portfolio URL — requires exposing PII-bearing JSON and a polling/refresh job. Local file import (`../My_Portfolio`) — works only in dev; the portfolio repo is absent in Railway production. Active Storage local disk is ephemeral on Railway, accepted because the portfolio re-pushes the PDF on every export (self-healing); object storage is the durable upgrade if needed later.

**Affects:** `api/` (`ResumeJsonImporter`, `Api::ProfileController`, `Api::ResumeDocumentsController`, Active Storage, routes), the external `My_Portfolio` repo (`scripts/sync-resume.js`, `sync:resume`/`publish:resume` npm scripts, its own `ENV_VARS.md`/`ARCHITECTURE.md`), [`ARCHITECTURE.md`](ARCHITECTURE.md), [`CONVENTIONS.md`](CONVENTIONS.md), PROFILE-01/WEB-04 on the workboard. See also RESOLVED-07, RESOLVED-08, RESOLVED-16.

---

### RESOLVED-19 — Apply flow is wired front-to-back; submit is a single-click approve+submit

**Resolved:** 2026-06-22

**Decision:** The "apply" pipeline is fully wired: the job-detail screen's **Apply** button calls `POST /api/applications` (`{application: {job_post_id}}`), which creates (or reuses) a draft-status `Application` and enqueues `GenerateApplicationDraftJob`; the PWA then navigates to `/applications/:id` to review the generated draft. The draft-review screen's submit action is a **single-click approve+submit**: `POST /api/applications/:id/submit` marks the application `approved`/`approved_at` (the explicit per-application approval) and then runs `ApplicationSubmitDispatcher`, which still independently re-checks the supported-ATS and clean-payload (no unresolved/sensitive fields) gates before dispatching to the worker. LinkedIn Easy Apply is included in trusted auto-submit (`LINKEDIN_EASY_APPLY_ENABLED=true`); all unsupported routes remain manual via the external "Open application" link.

**Why:** The back half of the pipeline (draft generation, dispatcher, worker, ATS handlers) was already built, but nothing created an `Application`, enqueued draft generation, or set `approved` — so the flow was unreachable and "Apply" only opened the external URL. A single-click approve+submit keeps approval explicit and per-application (the click *is* the approval) while removing a redundant second tap; the dispatcher's gates remain the real safety boundary regardless of how approval is recorded. This upholds RESOLVED-12 (explicit per-application approval) without a separate approve step.

**Alternatives rejected:** A distinct two-step approve-then-submit UI — more taps for no added safety, since the dispatcher re-validates the ATS/payload at dispatch time and the submit click is itself the explicit approval. Auto-creating an `Application` at scoring/ingest time — would spawn drafts and LLM spend for jobs the user never intends to apply to.

**Affects:** `api/` (`Api::ApplicationsController#create`/`#submit`, routes), `web/` (`components.JobDetailView` Apply button, `RailsClient.CreateApplication`), `LINKEDIN_EASY_APPLY_ENABLED` in [`ENV_VARS.md`](ENV_VARS.md), [`ARCHITECTURE.md`](ARCHITECTURE.md), [`PRD.md`](PRD.md). See also RESOLVED-12, RESOLVED-15.

### RESOLVED-20 — Intake management: soft-delete remove + backlog bin, server-side pagination, oldest-first default

**Status:** Resolved (2026-06-23)

**Decision:** Add a `lifecycle_state` axis to `JobPost` (`active` default / `backlog` / `removed`), orthogonal to `scoring_status`, `triage_status`, and `Application#pipeline_status`. "Remove" is a **soft-delete** (`lifecycle_state = "removed"`): the row is retained and hidden everywhere, so `JobPostMaterializer`'s `posting_url` dedup keeps suppressing repeat alerts, and the posting is restorable from a Removed bin — the UI never hard-`destroy`s a JobPost. "Backlog" parks a job out of the working feed without discarding it. The owner moves jobs between bins from the row/detail and via a bulk multi-select action (`PATCH /api/job_posts/:id/lifecycle` and `PATCH /api/job_posts/lifecycle`), each writing an `audit_event`. The Jobs feed and all-jobs table are server-side filterable (score band, source, location, ingestion-date range, lifecycle state) and paginated at **30 rows/page**; the feed defaults to scored + active + **oldest-ingestion-first** with a score-sort toggle, so the owner drains the backlog from the bottom up. To make intake tractable, `JobPostTriage` auto-parks rejected postings in `backlog` and caps the daily active set to the top `JOB_INTAKE_DAILY_ACTIVE_LIMIT` (default 30) eligible by triage rank; `ExpireStaleJobPostsJob` auto-backlogs active postings unactioned after `JOB_INTAKE_STALE_AFTER_DAYS` (default 120).

**Why:** Inbound digest volume (LinkedIn + Glassdoor) far exceeds what a single owner can apply to, so the owner needs to discard, park, and prioritize intake, and to page through a multi-hundred-row feed. Soft-delete is chosen over hard delete specifically to preserve the `posting_url` dedup guard so a removed posting does not silently reappear from the next alert. Oldest-first default drains the oldest scored backlog first. Auto-backlog + the daily active cap keep the working feed a finite, drainable queue instead of an unbounded pile.

**Alternatives rejected:** Immediate hard-delete on remove — would reopen the posting to re-ingestion and lose audit/restore; RESOLVED-22 adds a protected 30-day retention instead. Overloading `triage_status`/`pipeline_status` for the keep/park/discard decision — conflates the scoring auto-gate and the post-apply tracker with a pre-application owner decision. Client-side slicing for pagination — does not reduce the payload of a large feed.

**Affects:** `api/` (`JobPost.lifecycle_state` migration, `Api::JobPostsController` index filters/sort/pagination + `#lifecycle` member/collection actions, `JobPostTriage`, `ExpireStaleJobPostsJob`, routes), `web/` (`components.JobList`/`ApplicationsView`/`DigestView` filters, bins, bulk actions, paging; `RailsClient` filter params + `SetJobLifecycle`), `JOBS_PAGE_SIZE`/`JOB_INTAKE_DAILY_ACTIVE_LIMIT`/`JOB_INTAKE_STALE_AFTER_DAYS` in [`ENV_VARS.md`](ENV_VARS.md), [`ARCHITECTURE.md`](ARCHITECTURE.md), [`CONVENTIONS.md`](CONVENTIONS.md), [`PRD.md`](PRD.md), [`TESTING.md`](TESTING.md). See also RESOLVED-22.

### RESOLVED-21 — Low-cost single-process Active Job runtime and owner-controlled intake

**Resolved:** 2026-07-13

**Decision:** Production runs Active Job through one bounded in-process async thread inside Puma and does not start the Solid Queue Puma plugin. The authenticated ingestion landing owns a persistent Pause/Resume control. A paused, valid Resend webhook is acknowledged and stored as a lightweight `held` InboundEmail reference without body retrieval, parsing, scoring, or LLM spend; resume queues held references. The status read schedules cleanup at most once daily.

**Why:** Railway metrics showed the API averaging roughly 0.79 GB because resident Solid Queue supervisor/dispatcher/worker processes multiplied the Ruby/Rails runtime, while the Go shell used about 20 MB. This is a single-user, intermittent application whose owner actions and inbound references are persisted and retryable, so lower idle memory is more valuable than resident queue durability.

**Tradeoff accepted:** In-flight jobs can be lost when Railway stops the Puma process. Persisted state remains retryable; stale intake rows marked `processing` are returned to `held` on resume. Restore a durable queue under OPEN-01 if volume or delivery guarantees outgrow this mode.

**Affects:** `api/config/environments/production.rb`, `api/config/puma.rb`, `IntakeControl`, `InboundEmail.intake_state`, `GET/PATCH /api/intake`, the Resend webhook, the PWA ingestion landing, [`ARCHITECTURE.md`](ARCHITECTURE.md), [`ENV_VARS.md`](ENV_VARS.md), [`PRODUCTION_SETUP.md`](PRODUCTION_SETUP.md).

### RESOLVED-22 — Purge explicitly removed, unapplied JobPosts after 30 days

**Resolved:** 2026-07-13

**Decision:** Moving a JobPost to `removed` assigns `expires_at` using `REMOVED_JOB_RETENTION_DAYS` (default 30). Maintenance hard-deletes an expired removed row only when it has no Application. Restoring the post clears the deadline. Backlog rows are never purged, and pre-policy removed rows receive a full retention window on the first maintenance sweep.

**Why:** The owner wants clearly discarded postings to stop accumulating while retaining a recovery window and protecting every posting with application history. Losing the old posting URL dedup after 30 days is acceptable for an explicitly removed, unapplied post.

**Affects:** `JobPost`, `Api::JobPostsController`, `ExpireStaleJobPostsJob`, `REMOVED_JOB_RETENTION_DAYS`, [`PRD.md`](PRD.md), [`ARCHITECTURE.md`](ARCHITECTURE.md), [`CONVENTIONS.md`](CONVENTIONS.md).

### RESOLVED-23 — Read owner-supplied posting URLs deterministically to autofill title and company

**Resolved:** 2026-09-09

**Decision:** Manual entry prefills title, company, and posting text by reading the posting behind
the supplied URL. `PostingMetadataFetcher` is the only place in the app that fetches an
owner-supplied URL, and extraction is deterministic — known job hosts through their own public,
unauthenticated endpoints (LinkedIn's guest top card, the Greenhouse/Lever/Ashby board APIs), then
schema.org `JobPosting` JSON-LD, OpenGraph, and conventional `<title>` shapes. The LLM is never
used to read a posting. `POST /api/job_posts/lookup` runs the fetch on demand and persists
nothing; the PWA calls it when the URL field is committed and fills only fields the owner has not
typed into. `EnrichJobPostJob`/`JobPostEnricher` apply the same fetch in the background after an
import that arrived without those fields, filling only blank or host-placeholder values, then
enqueue scoring. `ManualJobPostImporter` and `JobUrlIdentity` stay offline and deterministic.

**Why:** Title and company are documented as optional, but with no fetch the fallback was the
humanized URL host — a real LinkedIn import was filed as "Linkedin / Linkedin" with an empty
description, which then scored `failed` because the scorer had no posting body. Retyping what the
posting already states is exactly the manual work this app exists to remove. Doing the read in a
separate service keeps MANUAL-01's guarantee that import normalization and identity matching never
touch the network, so duplicate decisions stay pure and reproducible.

**Tradeoff accepted:** The API now makes outbound requests to owner-supplied hosts. This is
bounded: HTTP(S) only, addresses resolving into private/loopback/link-local ranges are refused so
the endpoint cannot probe Railway's private network, and redirects, timeouts, and body size are
capped. A posting that cannot be read is never an error — the lookup answers 200 with
`status: "unavailable"` and the owner types the fields, so manual entry never depends on the fetch
succeeding. Host-specific readers will need maintenance when a job board changes its public
endpoints; the generic JSON-LD/OpenGraph fallback limits the blast radius.

**Alternatives rejected:** Sending the page to the LLM to extract fields — violates the
prefer-deterministic rule, costs tokens per import, and is less reliable than the structured data
these hosts already publish. Fetching inside `ManualJobPostImporter` — would put a network call in
the identity/dedup transaction and make imports slow and non-deterministic. Leaving the fields
manual — the placeholder rows it produces are unscoreable and unsearchable.

**Affects:** `api/` (`PostingMetadataFetcher`, `JobPostEnricher`, `EnrichJobPostJob`,
`Api::JobPostsController#lookup` + import follow-up, `ManualJobPostImporter#enrichable?`, routes),
`web/` (`components.ManualEntry` lookup prefill, `RailsClient.LookupPosting`, `app.css`),
[`ARCHITECTURE.md`](ARCHITECTURE.md), [`CONVENTIONS.md`](CONVENTIONS.md), [`TESTING.md`](TESTING.md).
See also MANUAL-01, MANUAL-02, RESOLVED-20.

---

### RESOLVED-24 — Frontend moves from Go/go-app to Vite + React + TypeScript; Go is removed

**Resolved:** 2026-09-10

**Decision:** Replace the `web/` frontend implementation with a Vite + React + TypeScript SPA
(TanStack Query, React Router, `vite-plugin-pwa`, Vitest/Testing Library/MSW, zod at the API
boundary) and remove Go from the repository entirely. The app-shell/proxy server becomes a Caddyfile
that serves static files with an SPA fallback and reverse-proxies `/api/*` plus
`/webhooks/resend/inbound` to `API_INTERNAL_URL`. `api/` and `workers/` do not change: the API is
already a JSON-only contract under `/api` with an httponly signed session cookie, so a browser
`fetch()` behaves identically to the Go client. `app.css` and every class name are carried over
verbatim so the port is screenshot-verifiable; Tailwind and component libraries are a separate later
phase. The migration is built in a shadow `client/` directory with `web/` serving production
untouched, and lands in one atomic cutover commit that repoints
`deploy/railway-web.Dockerfile`, deletes `web/`, and renames `client/` to `web/` (landed 2026-09-14). Full plan of
record, port map, preserved contracts, and verification gates: [`GO_MIGRATION.md`](GO_MIGRATION.md).

**Why:** Four measured reasons. (1) go-app serves static assets through plain `http.FileServer`
with no compression, so the PWA ships a 16,047,853-byte uncompressed `app.wasm` on every cold
cache; an equivalent React build is 150–250 KB gzipped, which matters for a mobile PWA the OS
evicts from memory. (2) go-app's generated service worker is cache-first with no revalidation over
a constant, non-hashed `app.wasm` URL, which already required a hand-rolled update banner as a
workaround; Workbox gives content-hashed precaching and a real update signal as table stakes.
(3) A large share of the frontend's structure is test-harness workaround — `OnClick` handlers
cannot be invoked from a test, so every interactive component carries a `do*`/`apply*` split that
exists only to be testable, and `app.Option().Value("")` reporting an option's text as its value
already shipped a user-facing bug in the jobs-feed Source filter. (4) The screens that remain
unsatisfying (tracker tables, filter panel, interaction feedback) want mature components, and the
React ecosystem's copy-source-in model (shadcn/ui) matches the vendoring policy this repo already
follows for its font and brand logos.

**Tradeoff accepted:** `web/` gains a `node_modules` supply chain where it previously had almost no
third-party runtime dependencies, and build time grows by an `npm ci` stage. Go's compile-time
checking of the API boundary is replaced by zod validation at runtime, which is stricter than what
exists today — Go's `json.Unmarshal` silently zero-values a shape mismatch, which is how the empty
Applications table bug hid. The service-worker handoff is a real one-time risk: go-app's cache-first
worker can pin an installed PWA to the old build permanently, so the new deployment must serve a
kill switch at `/app-worker.js` indefinitely.

**Alternatives rejected:** Svelte — smaller bundles and less ceremony, but the bundle constraint is
already satisfied ~60× by leaving WASM, its Radix/shadcn/TanStack equivalents are ports that trail
upstream, and this repo is built by agents where React/TSX is far better represented. Next.js or
another Node server — SSR buys nothing for a single-user authenticated app with no SEO, and it
trades a ~20 MB resident Go process for a Node runtime. Having Rails serve the built assets —
would break the invariant that Rails has no public domain, and lose the cheap always-on shell.
In-place replacement of `web/` — work happens on `main` with Railway auto-deploying on push, so it
would leave production a dead PWA for the whole task chain. Migrating styling in the same pass —
makes a visual regression indistinguishable from a deliberate design change.

**Affects:** `web/` (entire service), `deploy/railway-web.Dockerfile`,
[`GO_MIGRATION.md`](GO_MIGRATION.md), [`ARCHITECTURE.md`](ARCHITECTURE.md),
[`CONVENTIONS.md`](CONVENTIONS.md), [`TESTING.md`](TESTING.md), [`ENV_VARS.md`](ENV_VARS.md),
[`STYLE_GUIDE.md`](STYLE_GUIDE.md), [`PRODUCTION_SETUP.md`](PRODUCTION_SETUP.md), `README.md`,
`CLAUDE.md`. Rails and the worker are unaffected. See also RESOLVED-04 (Web Push), RESOLVED-11
(monorepo), RESOLVED-14 (session cookie auth), FE-01…FE-30, UI-01…UI-05.

---

### RESOLVED-25 — Installed UI libraries replace the vendored-only primitive policy

**Resolved:** 2026-09-15

**Decision:** `web/` may install UI runtime dependencies. shadcn/ui components are generated with its
CLI into `web/src/components/ui/` over their real dependencies — Radix primitives (Popover, Dropdown
Menu), `cmdk` (Command), `vaul` (Drawer), and `react-day-picker` (Calendar) — and the generated source
is then owned and edited in the repo. Icons come from `lucide-react`. Versions are pinned through
`package-lock.json`. The existing native `<dialog>`-based `Dialog`/`Sheet` (UI-02) stay until a task
has a concrete reason to replace them. Brand logos and the Hanken Grotesk WOFF2 stay self-hosted:
that policy is about not loading assets from a live third-party host at runtime, which bundled npm
packages do not do.

**Why:** The "vendored, never installed" rule (UI-02) carried the Go-era instinct to avoid a
`node_modules` supply chain, but RESOLVED-24 already accepted that supply chain. Surface v2 (RESOLVED-26)
needs an accessible combobox-style status editor, a date picker, a mobile drawer, and a consistent
icon set; hand-rolling those over native elements is more code, weaker keyboard and screen-reader
behaviour, and more for agents to maintain than the libraries shadcn is designed around.

**Alternatives rejected:** Keep vendoring and hand-roll Popover/Command/Drawer/Calendar over native
`popover`, `<dialog>`, and `<input type="date">` — the native date input and popover positioning are
inconsistent across iOS Safari and desktop browsers, and a combobox with typeahead is not a native
element. Allow only `lucide-react` — leaves the hardest components (combobox, drawer) hand-rolled.
A full data-grid library (AG Grid, Glide Data Grid) — heavy, canvas- or theme-driven styling that
fights `app.css`, and TanStack Table already provides pinning, sizing, sorting, and visibility.

**Affects:** `web/package.json`, `web/src/components/ui/`, `web/src/components/ui/ui.test.tsx`
(its dependency pin), [`CONVENTIONS.md`](CONVENTIONS.md), [`STYLE_GUIDE.md`](STYLE_GUIDE.md),
[`TESTING.md`](TESTING.md). Supersedes the vendoring clause of UI-02. Tasks UI-06…UI-09.

---

### RESOLVED-26 — Surface v2: spreadsheet tracker grid, re-skinned shell and screens, Rails-owned applied date

**Resolved:** 2026-09-15

**Decision:** The app adopts the approved "Surface v2" design
(canvas: https://claude.ai/artifact/EejxLR8rLjxT3UzbnPbvVa) as its visual surface.

1. **Tracker.** The Applications tracker becomes a spreadsheet-style grid at every layout width:
   row numbers, gridlines, a sunken header strip with column icons and a sorted-column state, the Job
   column pinned on desktop while it scrolls with the remaining columns on mobile, and pagination
   in a footer inside the grid.
   Columns are Job (with source logo), Company, Score, Status, Stage, Applied, Updated, Follow-up,
   and Note. The mobile self-labelling card layout and its `data-label` contract are **retired**,
   not preserved. Status, stage, follow-up date, and note are editable in the cell; every edit is an
   explicit owner action written through the existing `PATCH /api/job_posts/:id/application_status`
   (never a draft, never a submit). On a mobile layout, editing a status opens a bottom drawer with
   status tiles and the stage select.
2. **Applied date.** Rails adds `applications.applied_at`, stamped by the model the first time
   `pipeline_status` becomes `applied` and never moved by later status changes; existing rows are
   backfilled from `submitted_at`, else from `last_status_change_at` for rows already at applied or
   beyond. The client never sends it.
3. **Shell and screens.** The shared chrome becomes a slim desktop top bar and a mobile icon bottom
   nav, and every other screen is re-skinned to the Surface v2 tokens and checklist in
   [`STYLE_GUIDE.md`](STYLE_GUIDE.md) without layout, copy, or behaviour changes. Pipeline statuses
   render as status chips everywhere, including two new chip hues (plum for Drafting, slate for
   Interviewing); these are chip tones, not new accent colours.

**Why:** The owner wants the tracker to read and behave like a real tracking sheet, and a card per
row on mobile hides the columns that make a sheet useful. Inline note/follow-up editing uses a write
path Rails already validates. An applied date derived from `last_status_change_at` drifts on every
later change, so the only accurate source is a stamp owned by the model.

**Alternatives rejected:** Keep mobile cards and use the grid on desktop only — two layouts to test
and a mobile view that cannot show stage, dates, or notes side by side. Derive the applied date on
the client — inaccurate and unsortable server-side. Re-skin only the tracker and shell — leaves two
visual systems in the app.

**Affects:** `api/` (migration, `Application`, job-post and application serializers, specs),
`web/src/components/tracker/`, `web/src/components/app-chrome.tsx`, every screen under
`web/src/components/`, `web/public/app.css`, `web/src/styles/tailwind.css`,
[`STYLE_GUIDE.md`](STYLE_GUIDE.md), [`ARCHITECTURE.md`](ARCHITECTURE.md),
[`CONVENTIONS.md`](CONVENTIONS.md), [`TESTING.md`](TESTING.md), [`PRD.md`](PRD.md). Supersedes the
tracker card-layout parts of UI-04 and TRACK-01. Tasks UI-10…UI-30 and TRACK-02.

### RESOLVED-27 — Supervised local apply sessions replace unattended hosted submission as the working apply path

**Resolved:** 2026-09-17

**Decision:** Job applications are filled by a coding agent (Claude Code or Codex) driving a
**headed Playwright browser on the owner's machine**, through the repo-local `apply-session` skill
(`.claude/skills/apply-session/`, mirrored in `.agents/skills/` and `.codex/skills/`).

1. **Queue.** The session works the tracker's un-applied open jobs (backlog included), **oldest
   intake first** by default, so older postings are handled before they go stale; the owner can
   choose newest-first for a session (`waunder-api.sh queue N --newest`, `sort=newest`).
2. **Approval.** Jobs are approved in batches (default 5): approve fills the form; decline sets the
   job's `lifecycle_state` to `removed` (no Application is created); skip leaves Rails untouched and
   is excluded locally.
3. **Filling.** One browser job runs at a time, preferably in a subagent so browser snapshots do not
   fill the orchestrator's context. The agent uploads the CV, verifies every field itself, and
   writes any cover letter or short answers from the live posting description.
4. **Submission.** The agent parks every form **before** its final submit; the owner reviews it,
   completes any CAPTCHA, and clicks Submit. Only then does the agent write applied/waiting through
   `PATCH /api/job_posts/:id/application_status`.
5. **Standing answers.** Owner-approved answers to demographic, work-authorization, salary,
   relocation, and similar questions live in the gitignored `.apply-session/answers.local.json` on
   the owner's machine. The agent fills them without asking — this is the explicit owner approval
   the "never auto-answer sensitive fields" rule requires. They are never committed or sent to Rails.
6. **Railway.** Rails is used only to read the queue and write status. The Rails trusted-submit
   dispatcher and the Railway `worker` service stay in place but are not part of this path.

**Why:** Unattended headless submission on Railway kept failing on things a supervised local
browser avoids: job boards that require the owner's logins (LinkedIn and Glassdoor both hide Apply
behind sign-in), Cloudflare and CAPTCHA checks, and per-ATS handlers that break whenever a form
changes. An agent reading the live form handles unfamiliar ATS layouts without new code, and the
owner stays the one who submits. A two-job trial on 2026-09-17 (Ashby via LinkedIn, Indeed Apply
via Glassdoor) completed end to end.

**Alternatives rejected:** Keep improving the hosted worker — still blocked by logins and bot checks
on a headless host. Generate cover letters with the in-app OpenRouter generator — inbound alert
jobs have no stored description, so its letters would be generic. Parallel prep subagents — with one
shared browser they reduce waiting time, not usage, and waste work on jobs the owner later declines.

**Affects:** `.claude/skills/apply-session/`, `.agents/skills/apply-session/`,
`.codex/skills/apply-session/`, `.gitignore` (`/.apply-session/`, `/.playwright-mcp/`),
[`ARCHITECTURE.md`](ARCHITECTURE.md), `AGENTS.md`. No Rails, web, or worker code changes.

---

### RESOLVED-28 — Daily jobs run from a scheduler thread inside Puma, claimed through `scheduled_tasks`

**Resolved:** 2026-12-02

**Decision:** `MaintenanceScheduler` owns the app's daily schedule: one thread started inside Puma
from `config/initializers/maintenance_scheduler.rb`, waking every `MAINTENANCE_TICK_SECONDS`
(default 300) and enqueuing each task on the first tick at or after its target hour, at most once
per calendar day in `MAINTENANCE_TIME_ZONE` (default `America/Vancouver`). Targets default to 04:00
for `ExpireStaleJobPostsJob` and 08:00 for `DailyDigestJob`.

1. **One claim per window.** Due-ness and the "it ran" write happen under a row lock on a
   `scheduled_tasks` row, the single record of when a task last fired. `GET /api/intake` keeps
   calling `MaintenanceScheduler.run_due!` as a restart-window fallback; because both triggers claim
   the same row, a tick and a page load in one window still produce one run.
2. **Catch-up, not replay.** A missed window fires once on the next tick. A process that comes up
   after a day of downtime runs each task once rather than replaying every window it missed.
3. **Claim before run.** The timestamp is written before the enqueue, so a job that raises is
   skipped until its next window instead of being retried every tick.
4. **`config/recurring.yml` no longer lists the two jobs.** Production does not run the Solid Queue
   supervisor, so that file is inert; leaving the jobs in it would double-send the digest on any day
   Solid Queue were switched back on, since Solid Queue does not share the `scheduled_tasks` claim.
5. **Manual runs** go through `bin/run-maintenance` (`--status`, or `--force`), which performs jobs
   inline because the in-process queue adapter dies with a one-off process.

**Why:** RESOLVED-21 moved production to a bounded in-process async adapter and stopped starting the
Solid Queue Puma plugin, which silently made `config/recurring.yml` dead config. `DailyDigestJob`
therefore never ran in production at all — the digest push had never been delivered — and
`ExpireStaleJobPostsJob` ran only when the owner happened to load the ingestion landing, because
`GET /api/intake` was its sole trigger. Production evidence on 2026-12-02: `solid_queue_jobs` empty,
`solid_queue_recurring_executions` 0 rows, `intake_controls.last_maintenance_at` stuck at
2026-10-04, and 133 `removed` JobPosts sitting past their purge deadline. A sweep whose trigger is
one screen's read is not a schedule.

**Alternatives rejected:** A Railway cron service — a second deploy target with a duplicated
environment and a container start per fire, for two jobs a day in a single-user app. Re-enabling
`SOLID_QUEUE_IN_PUMA` — reintroduces the resident supervisor/dispatcher/worker stack that pushed the
API to ~0.79 GB and was deliberately removed in RESOLVED-21. Keeping the schedule on the HTTP read
path alone — it is invisible when it stops working, which is exactly how this went unnoticed for two
months.

**Tradeoff accepted:** The schedule lives and dies with the web process, so a task whose window
opens while Puma is down waits for the next boot (the warmup tick is 30s, so a deploy doubles as a
catch-up run). The target hour is resolved against the container's tzdata, so a stale tzdata image
can shift the hour by one in a zone that has changed its rules — tolerable for a nudge notification
and a nightly sweep.

**Affects:** `api/app/services/maintenance_scheduler.rb`, `api/app/models/scheduled_task.rb`,
`api/app/models/intake_control.rb`, `api/config/initializers/maintenance_scheduler.rb`,
`api/config/recurring.yml`, `api/bin/run-maintenance`, the `scheduled_tasks` migration,
`MAINTENANCE_*` in [`ENV_VARS.md`](ENV_VARS.md), [`ARCHITECTURE.md`](ARCHITECTURE.md),
[`TESTING.md`](TESTING.md). See also RESOLVED-21, RESOLVED-22.
