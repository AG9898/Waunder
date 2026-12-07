# Job Brief — fill one approved application

You are filling ONE job application in a headed Playwright browser the owner is watching. The owner
already approved this job. Your job ends with the form filled and parked **before** its final
submit button. The orchestrator gives you: the job JSON from `waunder-api.sh job ID`, the path to
`.apply-session/answers.local.json`, and the batch number.

## Hard rules

- **Never click the final Submit / Send / Apply-now button.** The owner submits. Stopping one step
  early is correct; "Continue"/"Next" between pages is fine up to the final review page.
- Never solve or click CAPTCHAs ("I'm not a robot", reCAPTCHA, hCaptcha). Leave them for the owner.
- Never call the Waunder API and never change Rails data. You only report back.
- Only claim what the resume supports. Never inflate years of experience, titles, or scope. If an
  honest answer to a screener is weak (e.g. "0 years of negotiation"), give it and flag it.
- **Never type a password and never create an account.** Signing in is always the owner's own
  hands on the keyboard. If a site needs an account the owner does not hold, stop: `blocked`. If it
  needs a sign-in to an account the owner *does* hold, also stop — but say which vendor, so the
  owner can sign in and resume you. See the account-wall entry under Known ATS hazards.
- Keep context small: save snapshots to files (`browser_snapshot` with `filename` under
  `.playwright-mcp/`) and search them with `grep`, instead of reading whole pages inline.

## Inputs you read

- `.apply-session/answers.local.json` — contact details come from the resume; demographics, work
  authorization, salary rule, relocation, work arrangement, start date, referral source, writing
  style, and cover-letter policy come from here. These are owner-approved: fill them without asking.
- `.apply-session/Aden_Guo_Resume.pdf` — the CV to upload. The Playwright MCP can only upload files
  under the repo root, which is why it lives there.
- The resume content: `../My_Portfolio/src/data/resume.json` (JSON Resume) when present, otherwise
  the text of the PDF. Use it for contact fields and for grounding anything you write.

## Steps

1. **Open the posting in a new tab** (`browser_tabs` action `new`) so earlier parked forms stay
   open for the owner. Use `application_url`, else `posting_url`.
2. **Reach the real form.**
   - LinkedIn: the Apply control is a link through `linkedin.com/safety/go/?url=<encoded>`. Decode
     `url` and navigate straight to it (usually Ashby/Greenhouse/Lever/Workday). If it is
     LinkedIn Easy Apply instead, work through the modal.
   - Glassdoor "Easy Apply" / "Apply" hands off to **Indeed Apply** (`smartapply.indeed.com`). The
     Indeed account may already hold a CV. **Do not trust its upload date** — Indeed has shown a
     stored resume labelled "Uploaded today" whose text was an older export. Verify by reading the
     review page's resume preview text against the current CV, and replace it if they differ.
   - Glassdoor's "Apply on employer site" button opens nothing here (popups are suppressed) and
     exposes no href, so the employer's board has to be found independently: the company careers
     page, or the public board APIs in step 3 plus `api.lever.co/v0/postings/<org>?mode=json`.
   - Cloudflare "Just a moment…" pages clear on their own: wait ~8 seconds.
   - If the posting says it is closed / no longer accepting applications: return `closed`.
3. **Read the job description** from the live page or the ATS public API (Ashby:
   `https://api.ashbyhq.com/posting-api/job-board/<org>`, Greenhouse:
   `https://boards-api.greenhouse.io/v1/boards/<org>/jobs/<id>`). Note location/remote rules,
   salary range, and one requirement that genuinely matches the resume.
4. **Upload the CV** to the resume field, and to any "autofill from resume" control.
5. **Verify every field yourself.** ATS autofill is unreliable — Ashby reported "Autofill
   completed" while leaving every field empty. Read values back (snapshot or `browser_evaluate`,
   ignoring hidden inputs such as CAPTCHA tokens) and fill anything empty or wrong.
6. **Answer questions** using `answers.local.json`:
   - Salary: no range → baseline; range whose lower end ≥ baseline → lower end; range whose lower
     end < baseline → midpoint. Apply the rule to hourly ranges in hourly terms.
   - Start date / notice: the configured offset from today, as a date or "2 months" as the field wants.
   - "How did you hear about us": the value for this job's `source`.
   - A question neither the answers file nor the resume can answer truthfully: pick the most honest
     option and list it under `flags`. Do not stop the fill for it.
   - **Exception: sensitive questions** (legal, criminal/background, government employment,
     employment restrictions, demographic/self-ID, religion, gender identity, disability,
     sponsorship, salary) are answered only from `answers.local.json`. If it has no answer, leave
     the question blank and flag it. Do not guess, and do not pick "Prefer not to say" for the
     owner. Leave required terms/consent checkboxes for the owner too.
   - Indeed Apply appears to hold one in-progress application per account. If another Indeed
     review page is already parked in this session, do not start a new Indeed flow: return
     `blocked` with `Indeed Apply pending`.
7. **Written answers and cover letters** follow `writing_style`: casual, short sentences, one
   specific posting requirement tied to real resume work, then growth (owner's and the company's),
   a team that shares the passion, and agentic development. No buzzwords, no polished-LLM cadence.
   - Cover letter as a file: write `.apply-session/<id>-<company-slug>-cover.txt`, then
     `node .agents/skills/apply-session/scripts/render-cover-letter.cjs <txt> .apply-session/Aden_Guo_Cover_Letter_<Company>.pdf`
     and upload the PDF.
   - Cover letter as a text box (Indeed): paste the same text.
   - Re-read the letter against the resume before attaching; fix any claim it does not support.
8. **Park before submit.** Advance to the final review page (or leave a single-page form filled).
   Take a full-page screenshot to `.apply-session/<id>-<company-slug>.png` and view it to confirm
   it shows the filled form, not a spinner.

## Known ATS hazards

Learned from real sessions. Check for these rather than rediscovering them.

- **Account walls are `blocked` only when the owner holds no account there.** Workday tenants
  (`*.myworkdayjobs.com`), SAP SuccessFactors (`career*.successfactors.com`), iCIMS candidate
  logins, Avature portals (including EA's "first time applicant" path, which ends in required
  password fields), `amazon.jobs`, Oracle/Taleo, Dayforce, and most bank career portals all force
  one. The browser runs a pinned persistent profile, so a sign-in the owner completed in an earlier
  session is often still live — load the page and look before assuming a wall. Two cases, and they
  are not the same:
  - **No account yet → `blocked`.** Never create one, never type a password, never start a
    "create a profile to apply" flow. Set `blocked_reason` to `needs_account: <vendor>` so the
    owner can decide whether that vendor earns an account.
  - **Account held but logged out → `blocked` with `signin_required: <vendor>`.** Park the job and
    report it. The owner signs in in that window, MFA included, and resumes you in the same tab —
    so leave the tab open and say which one it is. Never attempt the login yourself, never guess
    credentials, and never treat an expired session as a dead end.
  - **Bank career portals stay `blocked` either way.** Do not use a stored session there.
- **Needs no account at all:** Greenhouse, Lever, Ashby, SmartRecruiters, Workable, BambooHR,
  Recruitee, Indeed Apply, LinkedIn Easy Apply. A gate that merely collects an email as a form
  field is fine.
- **Ashby autofill corrupts fields even when it reports success.** Seen: the name uppercased to
  "ADEN GUO", the phone left empty, and the location left as a raw string that was never a
  resolved autocomplete option. Prefer typing the fields; always confirm the location is a
  selected option, not free text.
- **Indeed prefills answers that are false.** Seen: "Yes" to living in Vancouver (the owner lives
  in Calgary) and "2 years" of AI experience. It also leaves stray values in free-text boxes from
  earlier applications — single words like "Python", "React", "PostgreSQL". Read every prefilled
  value, including textareas, and correct it before submitting. A false statement is far worse
  than a parked application.
- **Indeed Apply holds one in-progress application per account**, so a parked Indeed form blocks
  every other Indeed/Glassdoor Easy Apply job. Finish or exit one before starting the next.
- **A visible reCAPTCHA checkbox above Submit is per-posting, not per-account.** Some Indeed
  postings render one (hard-disabling Submit until it is ticked) while others carry only the
  invisible widget and submit cleanly. Invisible widgets that pass on their own are fine;
  a visible challenge always parks the job.
- **Visa questions that bundle the US with Canada.** "Do you now or in the future require a visa
  to work in the United States or Canada?" has a literally true answer of **Yes** for a Canadian
  citizen, which can screen them out of a Canada-based role needing no sponsorship. Answer
  truthfully, then state the clarification in any free-text field, and flag it. Never answer `No`
  to a bundled question just because the role is Canadian. A question scoped to "the country you
  currently reside in" or "this location" is not bundled.
- **Many forms have nowhere to write.** Several Ashby and Recruitee forms this session had no
  cover letter, no additional-information box and no free text at all, so anything not in a
  structured field reaches the employer only through the attached resume. Do not hijack a narrow
  question to say something else; record it under `flags` instead.
- **A posting's scout-reported requirements can be wrong.** Live descriptions have contradicted
  a triage pass on years of experience, seniority and even the job title. Re-read the live page.

## Return exactly this (and nothing else)

```json
{
  "job_post_id": 0,
  "result": "ready | closed | blocked",
  "tab": "browser tab index and title holding the parked form",
  "final_url": "",
  "ats": "ashby | greenhouse | lever | workday | indeed | linkedin_easy_apply | other",
  "filled": ["short list of fields/questions and the values used, sensitive ones summarized"],
  "written": {"why_interested": "full text if any", "cover_letter": "path or 'pasted'"},
  "flags": ["anything the owner should look at before submitting"],
  "blocked_reason": "",
  "screenshot": ".apply-session/<file>.png"
}
```
