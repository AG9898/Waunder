# Architecture

> Canonical source for system topology, runtime boundaries, and component responsibilities.
> Other docs should link here rather than restating architecture details.

---

## Overview

Waunder is a single-user, mobile-first personal job-application assistant deployed as a
three-service monorepo on Railway. A Vite + React + TypeScript PWA served by Caddy (`web`) provides the
installable app shell and proxies `/api/*` plus the Resend inbound webhook path to a
Ruby on Rails API (`api`), which is the single source of truth for all data, LLM
orchestration, notification dispatch, and worker dispatch. A Node + Playwright
automation worker (`worker`) executes only
pre-approved, structured submit tasks against supported ATS forms. Managed PostgreSQL
backs the Rails app, including its database-backed jobs, cache, and cable.

---

## System Topology

Three Railway services in one project, plus Railway managed PostgreSQL. Services
communicate over Railway's private network (no public internet hop). Redis or a resident durable
queue is introduced only if the bounded low-cost Active Job runtime is outgrown.

- **web** (Railway — Vite + React 19 + TypeScript PWA built with Node 22, served by Caddy 2.10):
  serves the static bundle, the `vite-plugin-pwa` manifest, the custom service worker (`/sw.js`),
  and the permanent legacy-worker kill switch (`/app-worker.js`), with `zstd`/`gzip` compression
  and SPA fallback. Reverse-proxies `/api/*` and `/webhooks/resend/inbound` to the Rails `api`
  service over the private network, preserving the browser's `Host` header. Built by the
  root-context `deploy/railway-web.Dockerfile` (Node build stage → Caddy runtime). Listens on
  `$PORT` (container default `8080`).
- **api** (Railway — Rails 8.1.3 API-only, Ruby 3.2.3, Puma): owns all data, LLM
  orchestration via OpenRouter, notification dispatch, Resend inbound webhook handling,
  background jobs, and worker dispatch. Jobs run on one in-Puma async thread; cache uses
  `solid_cache` and cable uses `solid_cable`, so no Redis is required initially.
  Client-facing endpoints live under `/api` and include health, session, profile/resume,
  manual job entry, application submit, and worker task handoff/status APIs. Rails also
  exposes the `/up` boot check and the Resend webhook endpoint. It has **no public domain**
  — reachable only through `web`'s proxy on the private network.
- **worker** (Railway — Node 22 + TypeScript ESM + Playwright): polls Rails for approved
  application tasks, fills supported ATS forms (`greenhouse`, `lever`, `ashby`,
  `linkedin_easy_apply`), captures screenshots and logs, and reports status back to Rails.
  Pauses or fails safely on unknown or sensitive fields. Configured entirely from env
  (`API_INTERNAL_URL`, `WORKER_POLL_INTERVAL_MS`, `WORKER_HEADLESS`).
- **PostgreSQL** (Railway managed): single source of truth. Sensitive resume/profile fields
  are encrypted at rest via Active Record Encryption.

The full topology and the rationale for the `/api` proxy routing decision live in
[`../initial_plan.md`](../initial_plan.md).

---

## Component Responsibilities

### web (React PWA + Caddy)

The frontend replaced the Go/go-app build on 2026-09-14; the migration record (what was preserved
and why) is [`GO_MIGRATION.md`](GO_MIGRATION.md). References below to "Go" behavior describe the
retired build the port reproduced.

The web client's copy of this contract lives in `web/src/api/schemas.ts`: one zod schema
and inferred type per payload, including the response envelopes. **Rails is unchanged** — every
endpoint, query param, and JSON shape below is the same. The one behavioral difference is that
the new client *validates* at the boundary instead of decoding into a struct: a missing key or
`null` still resolves to the Go zero value (Rails' serializers legitimately vary per endpoint),
a pointer field still resolves to `null` rather than a zero (`match_score: null` is "not scored",
never `0`), and a **wrong type now fails loudly** instead of arriving somewhere downstream as an
empty string.

`web/src/api/endpoints.ts` then carries one function per `RailsClient` method with the same
method, path, and request body, `keys.ts` gives every read a hierarchical TanStack Query key so a
mutation invalidates by prefix, and `query-client.ts` sets the two policies that are safety
properties rather than tuning: a read is retried only on a transport failure or a Rails 5xx (so a
401 reaches the login redirect immediately), and **a mutation is never retried**, because
replaying `POST /api/applications/:id/submit` would re-dispatch a trusted submit.

**Writes invalidate; they never patch what the server said.** Each Go screen spliced its own
local slice after a successful write — `applyLifecycleResult` removed the transitioned rows,
`applyScoreResult` swapped one row in place. The web client instead invalidates the query
prefixes in `keys.ts` and re-asks Rails. This is a correctness rule, not a caching preference:
a lifecycle transition changes *which* postings belong on the page being shown, because
backlogging one row of a paged, filtered, server-sorted feed pulls a row forward from a later
page and shifts `page.total`. A local splice therefore renders a page that no longer exists on
the server. The same write also invalidates the digest and the ingestion batches, which render
the same postings with the same lifecycle pill. Rails is unchanged, and the endpoint split it
already offered is preserved: a single row goes through `PATCH /api/job_posts/:id/lifecycle`
and several go through the collection `PATCH /api/job_posts/lifecycle`, so a bulk transition
stays one Rails transaction rather than N requests.

Client-side routing carries over unchanged. `web/src/routes.tsx` declares the same nine paths
`main.go` registers, with go-app's three `RouteWithRegexp` patterns as ordinary React Router
params (`/jobs/:id`, `/jobs/:id/contacts`, `/applications/:id`) and a catch-all not-found screen
that go-app had no equivalent for — an SPA behind Caddy answers every path with the app shell, so
an unmatched path would otherwise render blank. `web/src/main.tsx` is the app root that mounts
the router and the TanStack Query client. The paths themselves are a preserved contract: the
manifest `start_url`, the push notification's click target, and the owner's existing history all
depend on them.

The web client's landing screen (`web/src/components/ingestion-batches/`) reproduces the
Go `DigestView` without any Rails change: `GET /api/ingestion_batches` grouped by date and
newest-first, each batch a native `<details>` block whose postings link to `/jobs/:id` carrying
`?from=digest&batch=<id>` so the batch re-expands on the way back, Prev/Next reading the server
page envelope, and the intake pause/resume panel over `GET`/`PATCH /api/intake`. Two behaviors
are load-bearing: the panel never writes intake on render (an intake write on mount would resume
a pipeline the owner paused and spend LLM budget on the held backlog), and both date and time are
rendered from the literal values Rails sent rather than converted to the browser's timezone, so
a batch's date header cannot disagree with the day `IngestionBatchBuilder` grouped on.

The assessment-prep screens (`web/src/components/prep/`, routes `/prep` and `/prep/:id`, a
fifth "Prep" nav tab) render a three-step page: coding resources (external links only), then
the work simulation and the work-style surveys. The runner shows one item at a time with no
going back, autosaves with `PATCH` on each step, counts down from Rails' `deadline_at` for the
timed simulation and submits on zero, and never retries a write. Everything it judges with
(keys, scoring, coaching) comes back from Rails only after submit.

The coding-practice checklist (`problems.tsx`, `problem-editor.tsx`, `problem-new.tsx`, routes
`/prep/problems`, `/prep/problems/new`, `/prep/problems/:slug`) lists the Blind 75 by category in
native `<details>` groups plus the owner's own problems, each with a status select that writes
one `PATCH` per change. The problem editor (CodeMirror lazy-loaded, as in the repository task)
autosaves status, notes and solution about 1.5 s after the last edit, sends one write at a time,
shows a failed save with a manual Save button, and never retries by itself. Notes open rendered
(`lib/markdown` → `components/prep/rich-text`, a React element tree — never HTML, so nothing a
model or a paste contains can inject markup), with one click to the textarea.

Under the editor the owner can **run** the solution: Pyodide in the same module worker as the
repository task evaluates each check in the scratch pad on its own line, separately timed, and
reports pass / fail / raised with its own runtime (`lib/pyodide/harness.py` `run_script`,
`components/prep/solution-runner`). The pad arrives already holding the problem's own default
checks — the bank's `checks`, the calls a judge would run — so a solution can be verified
without typing test cases; `lib/prep-checks` renames the call to whatever single public method
the owner's solution defines, since NeetCode and LeetCode disagree on several names. A pad the
owner has edited always wins, an emptied one included. `harness.py`'s preamble provides the
judge's own plumbing (`make_list`/`read_list`, `make_tree`/`read_tree`, `make_graph`/`read_graph`,
`mutate` for a problem solved in place) so every check stays a single expression. Nothing is sent
to Rails and nothing is graded.
Correctness here is the owner's own checks executing, which is why the complexity panel beside it
(`components/prep/solution-analysis`, `POST /api/prep/problems/:slug/analysis`) never renders a
correctness verdict: it reports time and space complexity, the reasoning, and concerns.

Solutions also sync both ways with the owner's public GitHub solutions repository
(`components/prep/github-sync` → `POST /api/prep/problems/sync`); see **GitHub solutions sync**
below.

The fourth step is the AI-assisted repository task (`repo-task-*.tsx`, lazy-loaded so CodeMirror
stays out of the main bundle). The owner picks a scenario and opts in to an assistant mode before
starting: chat only (sees the open file) or editing (sees the repo and may rewrite files). The IDE
runs the visible pytest suite **in the browser** with Pyodide, in a module worker
(`src/lib/pyodide/worker.ts`) that loads Pyodide from the jsDelivr CDN at the version pinned in
`src/lib/pyodide/version.ts` and is terminated after 30s for a runaway loop. Files autosave with a
debounced `PATCH`. Assistant messages go through Rails, which holds the OpenRouter key and the
transcript. Submit freezes the files (`grading`); the browser then runs the visible and hidden
suites and posts the outcomes to `grade`, and the review polls until Rails' written review lands.

The web client's job detail (`web/src/components/job-detail/`) is
`GET /api/job_posts/:id` plus a `GET /api/job_posts/:id/cover_letter_draft`, with five explicit
writes and no Rails change. Opening a posting is a read: nothing on the screen creates an
application, generates materials, or reaches the submit path on mount. `Prepare application
draft` posts `POST /api/applications` and navigates to `/applications/:id` for review — it
approves nothing, and approve-and-submit stays the separate action on that screen; the intake
controls reuse the feed's lifecycle `PATCH`. The outbound `Open application` link is filtered
through `externalApplicationURL`, which accepts only an `http(s)` URL with a host — so a
`javascript:` or relative `application_url` Rails resolved from an email renders no link at all —
and falls back to `posting_url` when the route carries none.

The manual tracker and the cover letter (`FE-20`) are the other two writes. `Mark as applied`
and all tracker cell editors share one mutation against `PATCH
/api/job_posts/:id/application_status` and reach nothing else — no draft creation, no submit —
because the owner is recording an application they made by hand; `pipeline_note` and
`next_follow_up_on` stay absent from status/stage edits so Rails keeps the values it holds, while
the Note cell sends `pipeline_note` explicitly, including an empty string when clearing it. A status
change sends a blank stage so `Application#assign_pipeline_status` applies that status's default,
and stage/follow-up changes read the status from the refetched tracker rather than from a value
captured in an earlier render. `Mark as applied` is offered only from `interested`, `drafting`,
`needs_review`, or an untracked posting, so one tap cannot walk an interviewing posting
backwards. The cover letter reads its own endpoint and generates through `POST
/api/job_posts/:id/cover_letter_draft` on an explicit click only — the one control on the screen
that spends OpenRouter budget — and keeps Rails' three answers apart: 201 with the letter, 503
`llm_unavailable` (no key configured), and 502 `generation_failed`. Generating is disabled until
the saved letter is on screen, because the `POST` replaces it.

The web client's contacts screen (`web/src/components/contacts/`) lists
`GET /api/job_posts/:id/contact_candidates` and adds the one write the Go screen never offered:
saving a contact through `POST /api/job_posts/:id/contact_candidates`, which Rails has always
served. Outreach stays prefilled for manual sending only — each candidate's draft is generated
through `POST /api/contact_candidates/:id/outreach_drafts` on an explicit click, shown read-only
with a copy control, and never sent. The screen has no form, no submit-typed control, and no
messaging link, and its test asserts that nothing leaves the screen beyond the list read, the
drafts, and the saves. Rails' 503 `llm_unavailable` and 502 `generation_failed` render as distinct
messages, and a saved contact appears by re-reading the list rather than being inserted locally.

The web client's application tracker (`web/src/components/tracker/`) is the same
`GET /api/job_posts` read the Go `ApplicationsView` makes, with `status=all` and `state=open` sent
explicitly on every request — the feed's scored-only default would otherwise hide the
triage-deferred postings the owner may still have applied to — plus the chosen group
(`application`), bin, sort, and page. The group tab totals and the header's "Applied to" / "Jobs
tracked" figures come from Rails' `application_counts`, never from counting rows. One real `<table>`
renders at every width inside the horizontal scroll panel, so it follows the selected layout rather
than the viewport. Its full row contains the source-marked Job, Company, Score, Status, Stage,
Applied, Intaked, Updated, Follow-up, and Note columns; the read-only cells sort only the loaded page
and hide their header/cell pair together. Applied and follow-up dates use Rails' literal calendar
values without timezone conversion. A row's grouped StatusChip popover writes
`PATCH /api/job_posts/:id/application_status` with a blank stage and no note or follow-up date,
reaches no draft or submit endpoint, and then invalidates and refetches the feed, because a status
change can move the row out of the active tab and changes every tab's total. The shared editor
state marks the row while open or saving and disables other cell editors during the one-write
refetch window.

The web client's manual import (`web/src/components/manual-entry/`) makes the same two
writes as the Go form, with no Rails change. `POST /api/job_posts` receives all five fields
trimmed and wrapped as `{job_post: {...}}`, and the screen renders the top-level `import` outcome
Rails returns — new, already tracked, or already submitted — each with its own sentence and a link
to the posting Rails named, so a match leads to the existing record. The client's only check is
the URL-or-text hint. The form sets `noValidate`, so the browser's own `type="url"` validation
cannot block a value before Rails judges it, and a 422 renders Rails' `invalid_input` sentence as
sent. Leaving the URL field (or pressing Look up details) calls `POST /api/job_posts/lookup`, which
persists nothing; typing into the field sends nothing. An `ok` answer fills only fields the owner
has not typed into — the title and company land in the Title and Company fields directly under
the lookup control, whose note names what was filled. `unsupported`, `unavailable`, and a failed
lookup request leave a warning and the fields as they were, and no lookup state (in flight or
failed) disables or delays the import, because Rails' `EnrichJobPostJob` reads a URL-only import in
the background anyway. Nothing is posted on render.

The web client's profile screen (`web/src/components/profile/`) reads `GET /api/profile` and
writes `PATCH /api/profile` with exactly the seven editable text/URL fields — never `email`,
`phone`, or `street_address`, which Rails' `profile_params` would accept — so the encrypted contact
details stay presence flags in both directions. The save's answer is the refreshed profile and is
written straight into the query cache; the form is seeded once and reseeded only from that answer,
so a focus refetch, or a failed one, never discards typing. A 422 renders Rails' own validation
sentence. The screen embeds the push toggle, mounts the install guide only for the iOS gates where
the owner must act outside the app (add to Home Screen, update iOS), and renders the sign-out
control. Nothing writes on render.

The web client's draft review (`web/src/components/draft-review/`) reads
`GET /api/applications/:id` and renders `draft_ready`, the autofill warnings, the worker's failure
reason and last report, and the worker-shaped preview. Only the answer values are editable, and
`PATCH /api/applications/:id/draft` carries `answers` alone, so the ATS, apply URL, and resume
reference stay Rails-owned. `POST /api/applications/:id/submit` is sent only from the explicit
approve-and-submit click, which stays disabled until the draft is ready, every answer is filled,
and Rails reports no warnings. Unsaved edits are saved first, and the submit is sent only if
Rails' saved draft still passes that check. Rails' dispatcher remains the final gate, and its
refusal codes render as sentences. Nothing is submitted or saved on render, and a non-`http(s)`
apply URL renders as text rather than a link.

The auth model is unchanged and stays entirely server-side, but the client's half of it is now in
one place. Because the session cookie is httponly, being signed out can only be derived from
responses, so `web/src/lib/auth.ts` subscribes to both TanStack caches and sends the owner to
`/login` on a 401 from any read or write — replacing the per-call-site `IsUnauthorized` checks
and "session expired" panels the Go screens each rendered by hand. A 403 does not sign anyone
out. The login screen (`web/src/components/login.tsx`) posts the passphrase to
`POST /api/session` outside the query cache and holds it in no state, and a new sign-out
(`DELETE /api/session`, which Rails always served but no Go screen ever called) clears the cached
reads and returns to the login screen.

The web client keeps a small amount of **device-local UI state** in `localStorage`, and none
of it is a source of truth: the layout preference (`waunder.layout`, `web/src/lib/layout.ts`)
and the jobs feed's filter selection (`waunder.jobFilters`, `web/src/lib/job-filters.ts` —
scored/unscored view, lifecycle bin, sort, score band, source, location, ingestion-date range,
and page). Both keys and both stored shapes are preserved from the Go build so a selection made
on the owner's devices survives the cutover in either direction. The selection only decides what
the client **asks for**: `Api::JobPostsController#index` still performs every filter, sort, and
page, and an unset filter is omitted from the query rather than sent as an empty value, so the
server can never receive a literal `""` or an "all" sentinel to match against. Every read is
total — absent, blocked, or corrupt storage resolves to the default selection.

The web client's `vite-plugin-pwa` configuration preserves the current installed app identity:
`/manifest.webmanifest` retains `Waunder`, `/`, standalone display, `#2d2c2c` colors, four
`/icon.svg` icon records, and no `id` (so identity still derives from `start_url`). Workbox
precaches content-hashed modules and revisioned constant public assets; its `needRefresh` signal
drives `web/src/components/update-banner.tsx`, which leaves activation/reload as an explicit
owner action.

The web client's service worker (`web/src/sw.ts`, built with the plugin's `injectManifest`
strategy) also fixes a live push defect without any Rails change. Rails sends
`{title, body, data: {url, count}}`, which the go-app worker discarded — it read a
`notification.path` Rails never sends and overwrote `data` — so the digest notification's click
target has been dead. The new handlers read `data.url`, resolve it against the app origin and
refuse anything that is not same-origin, show the notification with the app icon and badge, and
on click focus an open window and message it to route in place rather than reloading it (opening
a new window only when none is open). `POST`/`DELETE /api/push_subscription` and the VAPID key
endpoint are untouched.

`FE-27` supplies the Caddy container:
`web/Caddyfile` serves the built SPA with `zstd`/`gzip` compression and proxies the existing
API and Resend paths to `API_INTERNAL_URL`. Its container smoke test verifies that Caddy preserves
the original browser `Host` header.
- Serves the installable PWA: `index.html`, hashed assets, `app.css`, fonts/icons, the manifest
  (`display: standalone`, no `id`, four `/icon.svg` records to keep iOS home-screen identity), and
  `web/src/sw.ts` — a revisioned precache with an `index.html` navigation fallback, a `SKIP_WAITING`
  handler for the update banner, and Rails' `{title, body, data: {url}}` push payload handling.
- **PWA update path.** `registerType: "prompt"`: a new build raises the update banner
  (`web/src/components/update-banner.tsx`), and Reload stays an explicit user action so an
  in-progress edit is never discarded. `/app-worker.js` retires any leftover go-app worker.
- Renders the iOS install + notification-permission guide (`install-guide.tsx`, logic in
  `web/src/lib/platform.ts`), gating the permission request on iOS 16.4+ and home-screen install.
  The public VAPID key is fetched from `GET /api/push/vapid_public_key`; the subscription is posted
  to Rails through the same-origin `/api` proxy.
- Reverse-proxies `/api/*` and `/webhooks/resend/inbound` via Caddy to `API_INTERNAL_URL`.
- Renders the screens in `web/src/routes.tsx`: the ingestion-history landing (`/`), the jobs feed
  (`/jobs`, with status/bin tabs, filters, sort, pagination, bulk lifecycle actions, and
  score-on-demand), manual import (`/jobs/new`), job detail (`/jobs/:id`, with cover letter and
  manual tracker), contacts/outreach (`/jobs/:id/contacts`), the application tracker
  (`/applications`), draft review and approve+submit (`/applications/:id`), profile (`/profile`),
  and login (`/login`). All fetches go through the same-origin `/api` proxy so the signed,
  HTTP-only session cookie is carried automatically — no token handling client-side.
- Talks to Rails only through `web/src/api/endpoints.ts` (zod-validated `fetch`); tests fake Rails
  with MSW. The read shapes the client expects are `GET /api/job_posts` (the unified feed:
  `jobs(params)` carries the `status`/`state`/`sort`/`score_band`/
  `source`/`location`/`date_from`/`date_to`/`page` query params and decodes the
  `{job_posts, page, application_counts}` envelope into a `JobPage`; the unscored view is just
  `Status: "unscored"`, so there is no separate `UnscoredJobs` method — INTAKE-07; the
  application tracker is the same call with `Status: "all"` and an `Application` group — TRACK-01),
  `GET /api/job_posts/:id` (detail), `GET /api/digest` (digest), and
  `GET /api/ingestion_batches` (ingestion history — postings grouped into source+arrival-time
  batches by `IngestionBatchBuilder`, derived without any persisted batch link or migration;
  `ingestionBatches(page)` carries the 1-based `page` and decodes the
  `{batches, page}` envelope into an `IngestionBatchPage` for Prev/Next — INTAKE-09).
  Rails now serves all of these
  (READ-01): session-guarded, read-only, exposing only client-safe fields. The feed returns
  compact rows (`id`, `title`, `company`, `match_score`, `scoring_status`, `lifecycle_state`,
  triage metadata, `summary`, `created_at`, and the latest `application`). The feed is filterable and paginated (INTAKE-01): query params are
  `status` (scored default | unscored | `all`), `state` (`active` default | `open` (active +
  backlog) | `backlog` | `removed`),
  `sort` (`oldest` default — ingestion ascending — | `score`, i.e. `match_score DESC NULLS LAST`,
  `triage_score DESC NULLS LAST`, then recency | `newest` — ingestion descending — | `activity`,
  i.e. `COALESCE(latest application's last_status_change_at, job_posts.created_at) DESC`),
  `score_band` (`high`≥75 | `mid` 50–74 | `low`<50 |
  `unscored`), `source`, `location`, `date_from`/`date_to` (ingestion-date range), `application`
  (the tracker group, below), and `page`
  (1-based, **30 rows/page**). The response wraps the rows in a pagination envelope
  `{job_posts: [...], page: {number, size, total, has_next}}`. Filters AND-combine; `active` is the
  default `state`, so backlog/removed are opt-in views.
- **Application-tracker query surface (TRACK-01).** The feed doubles as the application tracker,
  so each row carries `created_at` and `application` (the job's most recent tracked `Application`,
  or `null`), and the response adds `application_counts`. The embedded application includes the
  Rails-owned `applied_at` stamp. A `LEFT JOIN LATERAL` attaches exactly
  one latest Application per job post, so filtering, sorting, and counting by tracker state all
  happen in one exact query. `application` groups over `Application#pipeline_status`
  (`Api::JobPostsController::APPLICATION_GROUPS`): `not_applied` (`interested`, `drafting`,
  `needs_review`, **and job posts with no Application at all**), `applied`, `in_progress`
  (`interviewing`, `offer`), and `closed` (`rejected`, `withdrawn`, `archived`); a blank or
  unknown value means every group. `application_counts` (`{all, not_applied, applied,
  in_progress, closed}`) is computed over every other filter but **not** the `application` filter
  itself, so the PWA's group tabs can show their totals without the client tallying anything.
  Note `status=all` matters here: the feed default is scored-only, and deterministic triage leaves
  most intaked postings `deferred`/`filtered`, so a tracker asking for "everything I intaked" must
  pass it explicitly. `GET /api/ingestion_batches` is likewise
  paginated at 30 batches/page with the same envelope. Detail adds the scored arrays/notes
  (`relevant_requirements`, `missing_requirements`, `red_flags`, `resume_alignment_notes`,
  `application_strategy`) plus the resolved `route` (`route_type`, `recommended_route`,
  `application_url`); the digest reuses `DailyDigestBuilder#posts` for the recently scored,
  top-ranked set. These reads never trigger scoring or the LLM; explicit scoring is only
  requested via `POST /api/job_posts/:id/score`, which enqueues `ScoreJobPostJob` for an
  unscored job and records a manual triage override. The owner's manual intake decision is a
  separate axis (INTAKE-01): `PATCH /api/job_posts/:id/lifecycle` (body `{lifecycle_state:
  active|backlog|removed}`) parks a job in the backlog or soft-removes it, writing a
  `JobPostAuditEvent` (`event_type: "lifecycle_changed"`, `metadata: {from, to}`); a no-op
  transition writes nothing; `removed` is a retained/restorable state for 30 days, then maintenance
  may hard-purge it only when no Application exists. `lifecycle_state` is orthogonal to `scoring_status`/`triage_status`
  (scoring-pipeline + auto-gate) and to `Application#pipeline_status` (the post-apply tracker). A
  bulk variant `PATCH /api/job_posts/lifecycle` (body `{ids: [...], lifecycle_state}`) moves many
  at once. An unknown id returns
  the standard `{error: {code: "not_found", ...}}` shape. The draft review screen additionally
  reads `GET /api/applications/:id` (the generated `ApplicationDraft`: `resume_emphasis_notes`,
  `cover_letter`, `structured_answers`, worker-shaped editable `autofill_payload`,
  `draft_ready`, `autofill_warnings`, and latest worker failure context) and can persist reviewed
  autofill answer edits via `PATCH /api/applications/:id/draft` before submit. It submits via
  `POST /api/applications/:id/submit` (already served; returns `{status: "dispatched", ...}` or
  an error). The Applications screen (`components.ApplicationsView`) is the application tracker:
  one row per intaked job post, read from `GET /api/job_posts` with `status=all` and `state=open`
  so postings triage never scored, and backlogged ones, still appear. Its group tabs, lifecycle
  bin, sort, and paging are all server-side (see the tracker query surface above); the row's
  inline status control writes through `PATCH /api/job_posts/:id/application_status`, which
  creates the `Application` on first use, and the screen then refetches so Rails stays the
  authority on group membership and counts. Rails still serves `GET /api/applications` and
  `PATCH /api/applications/:id/status` (the application-scoped tracker read/write), but no PWA
  screen consumes them since TRACK-01, so the Go client no longer declares them. These tracker
  updates never submit, never generate a draft, and never enqueue worker jobs. The submit is fired only on an explicit user click — never on mount/render — and is
  disabled until a draft/autofill payload is ready and Rails reports no manual-review warnings,
  which upholds the per-application approval rule; the dispatched ATS from the submit response is
  surfaced as the audit result. The apply flow's front door is `POST /api/applications`
  (`{application: {job_post_id}}`, served by `Api::ApplicationsController#create`): the job-detail
  screen's **Apply** button calls it, Rails creates (or reuses) a draft-status `Application` for the
  job and enqueues `GenerateApplicationDraftJob`, and the PWA navigates to `/applications/:id` to
  review the generated draft. Per RESOLVED-19 the submit endpoint is a **single-click
  approve+submit**: it marks the application `approved`/`approved_at` (the user's explicit
  per-application approval) before invoking `ApplicationSubmitDispatcher`, which still re-checks the
  supported-ATS and clean-payload (no unresolved/sensitive fields) gates and moves the user-facing
  tracker to `applied`/`waiting` on successful dispatch. Trusted auto-submit covers
  Greenhouse/Lever/Ashby, plus LinkedIn Easy Apply when `LINKEDIN_EASY_APPLY_ENABLED` is true;
  every other route stays manual via the external "Open application" link. Rails now serves `GET /api/applications/:id`:
  session-guarded, read-only, returning `{application: {application_id, job_title, company,
  status, pipeline_status, pipeline_stage, pipeline_note, last_status_change_at, applied_at,
  next_follow_up_on, resume_emphasis_notes, cover_letter, draft_ready, failure_reason,
  structured_answers, autofill_payload, autofill_warnings, worker_report}}` where
  `autofill_payload` is the
  worker-shaped preview (`ats`, `apply_url`, `answers`, `resume_ref`) the draft generator already
  built. `PATCH /api/applications/:id/draft` updates only the reviewed `answers` list, preserving
  Rails-owned ATS/routing/resume metadata. The read never generates a draft, calls the LLM, or
  submits, and an unknown id returns the standard
  `{error: {code: "not_found", ...}}` shape. The profile screen
  reads/writes `GET /api/profile` and `PATCH /api/profile` (WEB-04, both served by PROFILE-01):
  the read exposes the editable text/URL fields plus contact `*_present` presence flags and a
  `resume` summary (`title`, `parse_status`, `file_attached`, `filename`); the write only sends
  the non-sensitive `profile` text/URL fields. The push toggle fetches the public web-push key
  from `GET /api/push/vapid_public_key` (PUSH-01) — the private VAPID secret never leaves Rails —
  subscribes via the browser Push API behind the `components.PushSubscriber` abstraction (mocked
  in tests), then persists/removes the subscription with `POST`/`DELETE /api/push_subscription`.
  Subscribe and unsubscribe fire only on an explicit user click — never on mount/render — so the
  toggle never auto-subscribes; on the server/SSR build the Push API is unsupported and the toggle
  renders a guidance state.
- The contacts/outreach screen (WEB-05) reads the saved candidates with
  `GET /api/job_posts/:id/contact_candidates` (CONTACT-01 `index`: `id`, `name`, `title`,
  `company_name`, `linkedin_url`, `relevance_reason`) and generates an outreach draft on demand
  with `POST /api/contact_candidates/:id/outreach_drafts` (returns `{outreach_draft: {message,
  loose_template, ...}}`, or `503 llm_unavailable` / `502 generation_failed`). Generation fires
  only on an explicit per-candidate user click — never on mount/render — and the drafted message
  is shown read-only with a clipboard-copy affordance and explicit manual-send guidance. The UI
  exposes **no send action**: outreach is prefilled for manual sending only, upholding the
  never-auto-send-LinkedIn-outreach rule. (Outreach drafts are generated on demand; there is no
  list-drafts read endpoint.)
- The manual job import screen (WEB-06/WEB-15) writes a posting with `POST /api/job_posts`
  (MANUAL-01/MANUAL-02): the client sends a `job_post` object carrying a listing `url` and/or
  `text`, optional `application_url`, and optional `title`/`company` hints. Rails returns
  `{job_post: {...}, import: {status, application_status}}`: a no-match is `status: "new"`
  (HTTP 201) and is route-resolved/scored, while an exact URL identity is `"already_tracked"` or
  `"already_submitted"` (HTTP 200) with no duplicate score job. The optional external URL is the
  preferred route candidate for a new post. The post is created only on an explicit form submit -
  never on mount/render - and the client does no validation beyond a "URL or text present" hint
  (Rails owns normalization, the HTTP(S)-URL check, identity matching, route resolution, and
  scoring). Committing the Job URL field (or pressing **Look up details**) first calls
  `POST /api/job_posts/lookup` to prefill title, company, and posting text from the posting
  itself; the lookup persists nothing, never fires on mount/render, and never overwrites a field
  the owner typed into. On success the screen links to `/jobs/:id` so the new post can be followed into the
  feed once Rails finishes scoring it (`scoring_status` starts `pending`).
- Holds **no business logic** — it never reads the database, never calls the LLM, never scores
  or resolves routes (it only renders fields Rails owns), and stores no secrets beyond the
  proxy target.

### api (Rails API)
- Owns **all** business logic: job/company/contact/application records, application and
  outreach drafts, resume/profile storage, push subscriptions, and audit events.
- Orchestrates LLM calls through OpenRouter (structured JSON for scoring, summaries, drafts).
- Handles the Resend inbound webhook (`/webhooks/resend/inbound`, Svix-signature-validated),
  notification dispatch (web push), bounded in-process Active Job execution, and worker dispatch.
- Encrypts sensitive resume/profile fields with Active Record Encryption — never plaintext.
- Owns the database schema; all changes go through Rails migrations.
- Owns the owner-only **assessment prep** section (`GET /api/prep`, `/api/prep/attempts`):
  question banks and answer keys in `config/assessment_prep/*.yml`, deterministic sampling and
  harsh scoring in `app/services/assessment_prep/`, and every attempt stored in `prep_attempts`
  with a frozen review snapshot. An in-progress attempt never exposes keys, rationales or
  principle tags; a submitted one is immutable (409 on resubmit). The review is also served as
  Markdown (`GET /api/prep/attempts/:id/report`, `bin/prep-report`) so an agent can go over it.
  Scoring is deterministic against the stored keys. The AI-assisted repository task
  (`config/assessment_prep/repo_tasks/<slug>/`: `task.yml`, `starter/`, `hidden/`, `reference/`)
  is the one LLM user here: Rails proxies the IDE assistant (`POST .../assistant`, an OpenRouter
  call per message that sees only what its mode allows, never the task notes or hidden tests),
  releases hidden tests only once an attempt is frozen for `grading`, scores the browser's
  reported hidden-test run (`AssessmentPrep::RepoTask::Scorer`: per-behaviour credit, -10 per
  broken regression, 0 on a collection error), and has `ReviewRepoTaskJob` write the review. The
  browser reports the outcomes, which is acceptable only because this is a single-owner practice
  tool with nothing at stake.
- Owns the **coding-practice checklist** (`/api/prep/problems`): the Blind 75 list is config
  (`config/assessment_prep/blind75.yml`, read through `AssessmentPrep::Bank.blind75`) and the
  owner's progress is `prep_problem_notes`, one row per touched problem keyed by `problem_slug`
  (`source` `blind75` must match a bank slug; `source` `custom` rows carry their own title, url,
  difficulty and category, and get a server-generated slug). `AssessmentPrep::Problems` merges
  the two for `GET /api/prep/problems` (`{categories, custom, summary}`), serves `PATCH` (upsert,
  404 unknown slug, 422 bad status or text over 100 KB), `POST` (custom only) and `DELETE` (custom
  only; 422 for Blind 75), renders the Markdown export (`GET /api/prep/problems/report`,
  `bin/prep-problems`), and applies the all-or-nothing idempotent JSON import
  (`bin/prep-problems-import PATH.json`, `{version: 1, problems: [...]}`). Each Blind 75 problem
  also carries `checks`, the default calls the PWA seeds into its Run panel; a custom problem
  gets `[]`. The list, the statuses and the Markdown export involve no LLM.
- Owns the **complexity analysis** of a solution (`AssessmentPrep::SolutionAnalyzer`,
  `POST /api/prep/problems/:slug/analysis`): time and space complexity, the reasoning for each,
  the approach, and concerns, through `OpenrouterClient`. Big-O over arbitrary Python cannot be
  decided by a script, which is why this half is an LLM call while the rest of the feature is
  measured in the browser. The analyzer is told **not** to judge correctness — that comes from
  the owner's checks, which actually execute — and the result is cached in
  `prep_problem_notes.analysis` (jsonb), served with a `stale` flag once the solution's SHA-256
  no longer matches. No key configured ⇒ 503 `analysis_unavailable`, never a crash.

**GitHub solutions sync (`NeetcodeSync`, `GithubContentsClient`)**: two-way sync between the
checklist and the owner's public solutions repository (`NEETCODE_REPO`, default
`AG9898/neetcode-submissions`), over the GitHub Contents API with stdlib `Net::HTTP` behind an
`http:` seam. The two directions own different directories on purpose: NeetCode's own integration
writes `Data Structures & Algorithms/<neetcode-slug>/submission-N.py` on a schedule we do not
control, so Waunder only ever **reads** that tree and **writes** under `waunder/<category>/<slug>.py`.
Neither side can clobber the other. Pull imports the highest-numbered submission only into
problems whose solution here is still empty (the app is where the owner edits; the repo is an
archive). Push compares each file's Git blob SHA, computed locally, against the one already in the
tree, so an unchanged problem costs no request and makes no commit — running the sync twice leaves
the same repository. Reads work unauthenticated; only writes need `GITHUB_TOKEN`, so an owner
without one still gets the pull half. `POST /api/prep/problems/sync` is the owner-driven trigger
(the checklist's Push/Import buttons and one problem's Push), and `SyncNeetcodeSolutionsJob` is the
daily push through `MaintenanceScheduler`; pull stays owner-driven, because it writes to problems
in the app and should happen while the owner is looking at the result.

### worker (Node + Playwright)
- Executes **only** approved, structured submit tasks handed off by Rails.
- Fills supported ATS forms using backend-generated autofill payloads.
- Never guesses on unknown or sensitive (legal/demographic/salary/disability/sponsorship/
  identity) fields; pauses or fails safely instead.
- Produces auditable results — status, logs, and screenshots reported back to Rails.

### database (Railway managed PostgreSQL)
- Single source of truth for all application state.
- Schema is managed exclusively through Rails migrations — never `ALTER TABLE` directly.
- Also backs `solid_cache` (cache) and `solid_cable` (cable). Solid Queue tables remain available
  for a future durable/high-volume mode, but production does not run its resident processes.

---

## Data Flow

**Read request** (e.g. `GET /api/jobs`):
1. Browser issues the request to the `web` origin.
2. Caddy in `web` matches the `/api/` prefix and reverse-proxies to the `api` service over
   Railway's private network (`API_INTERNAL_URL`).
3. A Rails controller (an `Api::BaseController` subclass) handles the request.
4. Rails queries PostgreSQL and builds the JSON response.
5. The response flows back through the proxy to the browser.

**Inbound email ingestion**:
1. A forwarded job-alert email hits the Resend-verified receiving domain (`RESEND_INBOUND_DOMAIN`).
2. Resend parses it and POSTs an `email.received` event to `/webhooks/resend/inbound` on the
   public `web` service domain; `web` forwards that exact path to Rails over the private
   `API_INTERNAL_URL` proxy. The Svix signature (`svix-id`/`svix-timestamp`/`svix-signature`)
   is validated against `RESEND_WEBHOOK_SECRET`.
3. Rails stores the webhook event (metadata only — the `email.received` payload carries no body).
   `IntakeControl` is checked after signature verification: when paused the row is marked `held`,
   acknowledged with HTTP 200, and no body fetch/parser/LLM work occurs. `GET/PATCH /api/intake`
   exposes the authenticated control and held count; resume queues held references. When enabled,
   Rails enqueues `ParseInboundEmailJob`, which first **hydrates the body** by fetching text/html
   from Resend's receiving API (`ResendInboundClient` → `GET /emails/receiving/{email_id}`, using
   `RESEND_API_KEY`), then: parse alert (deterministic known-sender parsers, forward-aware via the
   in-body `From:` header) → if no postings, LLM fallback extraction (`InboundEmailLlmExtractor`)
   → apply the versioned `JobPostTitleScreen` through `InboundPostingTitleFilter`. The screen keeps
   software-development, AI/ML/LLM/agentic, platform/DevOps/SRE/cloud, and data-engineering titles;
   off-scope candidates are represented only by aggregate counts/reasons in the inbound email's
   `parse_result` and create no domain rows. Accepted candidates normalize into a `JobPost` (shared
   `JobPostMaterializer`, deduped by stable URL identity
   and registering idempotent `source`/`posting` aliases) → resolve application route (which also
   registers its stable `application` alias) → run `JobPostTriage` using the same title policy plus
   location gating. Manual imports bypass title screening. Eligible inbound posts
   are automatically enqueued for `ScoreJobPostJob` until `JOB_TRIAGE_AUTO_SCORE_DAILY_LIMIT`
   is reached; location-rejected materialized posts are marked `scoring_status: "filtered"`, and over-budget eligible
   posts are marked `scoring_status: "deferred"` for later manual scoring from the PWA. To keep the
   Active feed drainable under heavy intake (INTAKE-02), triage also sets `lifecycle_state`:
   triage-rejected posts are auto-parked in `backlog` (kept, not surfaced in the Active feed), and
   only the top `JOB_INTAKE_DAILY_ACTIVE_LIMIT` eligible posts per day (default 30, by triage rank)
   stay `active` — the remainder auto-backlog. The owner works the Active feed; the Backlog bin
   holds everything triage set aside. A maintenance sweep (`ExpireStaleJobPostsJob`, driven once a
   day by `MaintenanceScheduler` — see below) auto-backlogs `active` posts older than
   `JOB_INTAKE_STALE_AFTER_DAYS` (default 120) that the owner never actioned — "actioned" meaning
   the post has an `Application` or a `lifecycle_changed` `JobPostAuditEvent` (the audit row the
   API writes when the owner moves a post; inbound auto-backlogging writes no such row, so it never
   counts as owner action). Each transition writes a `lifecycle_changed` audit event with
   `metadata: {from: "active", to: "backlog", reason: "stale_sweep", stale_after_days}`. The job
   only reads `active` rows and excludes anything already moved, so it is idempotent and safe to
   re-run. It also assigns a 30-day `expires_at` when the owner moves a post to `removed`, then
   hard-purges expired removed rows only when no Application exists; backlog rows are never purged.
4. `DailyDigestJob` builds the digest from already-scored posts and dispatches it as a web push.
   The on-screen ingestion history remains the primary view; the push is a nudge, not the record.

**Daily schedule (`MaintenanceScheduler`)**: production runs Active Job on a bounded in-process
async adapter and does not start the Solid Queue supervisor, so `config/recurring.yml` is inert and
nothing in it ever fires. The daily jobs are driven instead by one thread inside Puma, started
from `config/initializers/maintenance_scheduler.rb` when `MAINTENANCE_SCHEDULER_ENABLED` is `true`
(set on the Railway `api` service). It wakes every `MAINTENANCE_TICK_SECONDS` (default 300) and
enqueues each task on the first tick at or after its target hour, at most once per calendar day in
`MAINTENANCE_TIME_ZONE` (default `America/Vancouver` — "8am" for a push notification means 8am where
the phone is, and the old UTC schedule meant midnight there). Targets default to 04:00 for
`ExpireStaleJobPostsJob`, 05:00 for `SyncNeetcodeSolutionsJob` (the GitHub solutions push) and
08:00 for `DailyDigestJob`, overridable per task with `MAINTENANCE_HOUR_<TASK_NAME>`.

Due-ness is claimed under a row lock in the `scheduled_tasks` table, which is the single record of
when each task last fired. `GET /api/intake` still calls `MaintenanceScheduler.run_due!` as a
fallback for the window just after a Puma restart; because both triggers claim through the same
row, a tick and a page load in the same window produce one run. A missed window is caught up by the
next tick rather than replayed per missed day, so a process that comes up after a day of downtime
runs each task once. `bin/run-maintenance` reports the schedule (`--status`) or runs it by hand
(`--force`); it performs jobs inline, because an enqueued job would die with the one-off process.

**Owner-driven age sweep (`StaleIntakeRemoval`)**: `bin/remove-stale-intake --older-than-days N
[--apply] [--skip-manual]` soft-removes every JobPost past the cutoff, including ones with an
Application — the blunt instrument for draining a feed that has grown past usefulness, as opposed
to `ExpireStaleJobPostsJob`, which only auto-backlogs untouched `active` posts at
`JOB_INTAKE_STALE_AFTER_DAYS`. Rows keep a `REMOVED_JOB_RETENTION_DAYS` restore window and each
transition writes the usual `lifecycle_changed` audit event with `reason: "age_sweep"`. Rows with an
Application are never hard-purged afterwards (RESOLVED-22), so applied history outlives the window.
Already-removed rows are skipped so a re-run cannot extend an existing purge deadline.

**Manual job import and exact-match comparison**:
1. The authenticated owner uses the PWA's persistent **Import job** action to post a job-board
   URL, optional external application URL, and/or pasted posting text to `POST /api/job_posts`
   through the same-origin web proxy. The browser only collects and renders data; Rails owns all
   identity comparison and persistence.
2. Rails represents stable job/posting/application URL aliases with `JobPostUrlIdentity` records
   owned by a `JobPost`. Each record retains the supplied `original_url`, deterministic
   `identity_key`, and role (`source`, `posting`, or `application`). The pure `JobUrlIdentity` service derives
   deterministic, host-aware keys without database or network
   access: LinkedIn `/jobs/view/:id/` variants become `linkedin:<id>`; other HTTP(S) URLs become
   `url:<normalized-url>`, removing only known tracking parameters while retaining paths and
   non-tracking query/fragment components. Invalid or non-HTTP(S) URLs have no identity key. The
   original supplied URL remains auditable. Aliases are unique per JobPost, role, and original URL;
   a PostgreSQL `btree_gist` exclusion constraint permits same-JobPost aliases to share a key but
   prevents different JobPosts from claiming one stable identity. The ownership backfill selects
   the lowest JobPost id for historical collisions and records the discarded aliases on the other
   preserved JobPost as a `url_identity_collision_resolved` audit event. This flow never fetches
   or scrapes a job-board page to discover an external apply link.
3. Rails locks and checks supplied stable identities against the stored identity set in the same
   transaction as the import. An exact match reuses the existing `JobPost`, attaches any novel
   URL alias, and records a `manual_import_matched` audit event rather than creating a duplicate
   row or score job. Its response has `import: {status, application_status}`; it returns
   `already_submitted` only when a matching `Application.status` is `submitted`; draft, approved,
   paused, and failed applications return `already_tracked` with their status. Company/title
   similarities are non-authoritative possible matches.
4. When there is no exact identity match, Rails creates a manual `JobPost`, saves its supplied
   URL identities, runs `ApplicationRouteResolver`, and enqueues scoring, so it enters the same
   route-resolution and scoring path as email-ingested postings. When the import carried no
   owner-supplied title/company and no pasted text, `EnrichJobPostJob` runs first and enqueues
   `ScoreJobPostJob` itself, so the scorer never sees a host-derived placeholder.

**Posting metadata lookup (title/company autofill)**:
1. Title and company stay optional on manual entry. Rather than filing a URL-only import under a
   placeholder derived from the URL host, `PostingMetadataFetcher` reads the posting itself and
   extracts title, company, location, compensation, and description **deterministically — never
   via the LLM**. It is the only place in the app that fetches an owner-supplied URL.
2. `POST /api/job_posts/lookup` runs that fetch on demand and **persists nothing**; it returns
   `{lookup: {status, provider, error, title, company, location, compensation, description}}`.
   `status` is `ok`, `unsupported` (not an HTTP(S) URL, or an address that resolves into a
   private/loopback/link-local range), or `unavailable` (fetch failed, or nothing extractable).
   The last two are not HTTP errors — the form stays usable and the owner types the fields.
3. The PWA calls it when the Job URL field is committed (and from an explicit **Look up details**
   button) and prefills only the fields the owner has not typed into, so a lookup never overwrites
   owner input. The import itself is unchanged and still requires an explicit submit.
4. Known job hosts are read through their own public, unauthenticated endpoints, which return
   structured data: LinkedIn `/jobs/view/:id` maps onto the guest `jobs-guest/jobs/api/jobPosting/
   :id` top card (the signed-in page redirects anonymous fetches to the authwall), Greenhouse to
   `boards-api.greenhouse.io`, Lever to `api.lever.co`, and Ashby to its board posting API. Any
   other host falls back to the page itself: schema.org `JobPosting` JSON-LD, then OpenGraph, then
   the `<title>` split on the conventional "<job title> at <company>" shapes.
5. `EnrichJobPostJob` (`JobPostEnricher`) applies the same fetch in the background after an import
   that lacked those fields. It fills only blank or placeholder values — an owner-supplied title
   or company, recorded in `source_payload.manual_entry`, is never overwritten — then enqueues
   `ScoreJobPostJob`. `ManualJobPostImporter` itself remains offline and deterministic.

**Web push subscription**:
1. The PWA reads the public VAPID key from `GET /api/push/vapid_public_key`. This value is
   public by design; Rails reads it from `VAPID_PUBLIC_KEY` and exposes no private VAPID secret.
2. After browser permission, the authenticated owner posts the browser subscription JSON to
   `POST /api/push_subscription`; Rails stores the endpoint and browser keys in
   `push_subscriptions`.
3. The authenticated owner can remove the current browser subscription with
   `DELETE /api/push_subscription`; digest dispatch jobs use the stored subscriptions later.

**Resume sync (from the portfolio project)**:
1. The external portfolio project (`My_Portfolio`, a Next.js app) maintains the resume as a
   canonical JSON Resume object (`src/data/resume.json`) and exports `cv.pdf` + `CV_AG.md`.
2. After an export, its `npm run sync:resume` step opens a Waunder session (shared secret →
   `POST /api/session`) and pushes the three artifacts to `POST /api/profile/resume`.
3. Rails maps the JSON Resume **deterministically** (no LLM, no PDF parsing) into the singleton
   `Profile` and a primary `ResumeDocument` via `ResumeJsonImporter`: structured fields +
   `parsed_structure` from the JSON, `raw_text` from the markdown, and the PDF attached via
   Active Storage (the file a worker later uploads to an ATS form). Sensitive fields stay
   encrypted at rest. Re-syncs upsert the same singleton rows. See RESOLVED-18 in
   [`DECISIONS.md`](DECISIONS.md).

**Trusted submit**:
1. User reviews and approves a prepared application in the PWA.
2. Browser may PATCH reviewed autofill answer edits to `PATCH /api/applications/:id/draft`, then
   POSTs `POST /api/applications/:id/submit` (through the proxy) to Rails.
3. Rails verifies the application has explicit approval (`status: approved` plus
   `approved_at`), the draft has a supported ATS payload, and the payload contains no blank,
   unresolved, or sensitive fields requiring manual review.
4. Rails records a `submit_dispatched` `AuditEvent` and enqueues `WorkerDispatchJob` with the
   structured autofill payload.
5. The `worker` polls `GET /api/worker_tasks` with its `WORKER_SERVICE_TOKEN` bearer. Rails
   returns approved, dispatched applications as worker-shaped tasks; the human session cookie is
   not accepted on this endpoint.
6. The worker uses Playwright to fill the supported ATS form, then posts its terminal result to
   `POST /api/worker_tasks/:id/report` with status, reason, screenshot references, and logs.
7. Rails updates the final worker automation status, records a `worker_status_reported`
   `AuditEvent` containing the audit artifacts, and syncs the user-facing tracker:
   `submitted` confirms applied/waiting while `paused` or `failed` becomes needs review.

**Supervised local apply session** (the path in use; RESOLVED-27):
1. On the owner's machine, the `apply-session` skill signs in to the `web` origin and reads the
   un-applied open queue, oldest intake first by default (`GET /api/job_posts?status=all&state=open&application=not_applied&sort=oldest`),
   or newest first when the owner chooses it (`sort=newest`).
2. The owner approves, declines (`PATCH /api/job_posts/:id/lifecycle` → `removed`), or skips each job
   in a batch.
3. For each approved job, an agent fills the application in a headed local Playwright browser using
   gitignored local standing answers, and parks it before the final submit.
4. The owner reviews and submits; the agent then writes applied/waiting through
   `PATCH /api/job_posts/:id/application_status`. Nothing runs on Railway except these reads and writes.

---

## Auth

Waunder is a single-user private app. The browser **only ever talks to the `web` origin**;
all `/api/*` traffic is forwarded server-side by the Caddy proxy to the `api` service. Because
the frontend is same-origin, there is **no CORS** to configure, the service-worker scope and
web-push registration stay clean, and Rails needs no public domain.

The owner authenticates with a single shared passphrase (`APP_SHARED_SECRET`) exchanged at
`POST /api/session` for a signed, HTTP-only session cookie (signed with `SESSION_SECRET`).
`Api::BaseController` enforces that session on every `/api` endpoint except health. The `worker`
authenticates service-to-service with a static `WORKER_SERVICE_TOKEN` bearer on its task-pull and
status-report endpoints — it does not use the human session. See RESOLVED-14 in
[`DECISIONS.md`](DECISIONS.md).

---

## External Dependencies

| Service | Purpose | Required / Optional |
|---|---|---|
| Railway managed PostgreSQL | Primary datastore; also backs solid_cache/solid_cable and retains dormant Solid Queue tables | Required |
| Resend | Inbound email for forwarded job alerts (`email.received` → `POST /webhooks/resend/inbound`, Svix-signature-validated) — the first ingestion path. Inbound-only; the app sends no email (RESOLVED-13). | Required for email ingestion |
| OpenRouter | LLM gateway for scoring, summaries, and drafts (structured JSON); model configurable by env | Required for scoring/drafting features |
| Web Push (VAPID) | Push notifications via the web app's service worker (`web/src/sw.ts`) (iOS 16.4+, PWA installed to home screen) | Required for the push digest |
| Portfolio project (`My_Portfolio`) | External source of truth for the resume; pushes its JSON Resume + exported PDF/markdown to `POST /api/profile/resume` (push-on-export). Waunder never reaches back into it. | Optional — provides the resume; manual upload is the fallback |
| Active Storage (local disk service) | Stores the resume PDF blob attached to `ResumeDocument`. On Railway the local disk is ephemeral, but the portfolio re-pushes the PDF on every export, so it self-heals (RESOLVED-18). | Required to hold the worker-uploadable resume file |
| Resident durable queue (Solid Queue or Redis/Sidekiq) | Optional replacement if bounded in-process jobs no longer meet delivery/volume needs | Optional — not active in low-cost production |

---

## Deployment Targets

There is **no staging environment** — only Production (Railway) and Local dev.

| Environment | web | api | worker | database |
|---|---|---|---|---|
| Production | Railway service `web` | Railway service `api` | Railway service `worker` | Railway managed Postgres |
| Staging | N/A (no staging) | N/A (no staging) | N/A (no staging) | N/A (no staging) |
| Local dev | `localhost:8000` (Vite dev server, `npm run dev`) | local Rails (`bin/rails s`, e.g. `:3000`) | local Node worker (`npm run dev`) | local/Docker Postgres |

See [`ENV_VARS.md`](ENV_VARS.md) for the canonical variable and secret matrix per environment.

Production uses one bounded `ActiveJob::QueueAdapters::AsyncAdapter` thread inside Puma rather
than Solid Queue supervisor/dispatcher/worker processes. This materially reduces idle memory and
lets Railway Serverless sleep the API. The accepted single-user tradeoff is that in-flight jobs
are not durable across a process restart; persisted records remain retryable, and stale intake
`processing` rows are returned to `held` on resume.

---

## Constraints

- The browser only ever talks to the `web` origin — never directly to Rails.
- All `/api` traffic and the Resend inbound webhook go through the Caddy proxy in `web`; the Rails `api`
  service has no public domain.
- Rails is the single source of truth — **no business logic in the web frontend or the worker**.
- Schema changes go through Rails migrations only — never `ALTER TABLE` or `DROP COLUMN` directly.
- Secrets are read from environment variables only — no hardcoded values anywhere.
- Sensitive resume/profile fields must be encrypted at rest (Active Record Encryption) — never plaintext.
- The worker never auto-submits and never answers unknown or sensitive fields (legal,
  demographic, salary, disability, sponsorship, identity) unless the user explicitly provided
  and approved those answers.
- Trusted submit is allowed only for supported ATS platforms and only after explicit
  per-application approval.
- Prefer deterministic scripts over LLM calls wherever input formats are predictable.
