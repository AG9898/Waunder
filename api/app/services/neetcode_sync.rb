require "digest"

# Two-way sync between the coding-practice checklist and the owner's public solutions
# repository (NEETCODE_REPO, default AG9898/neetcode-submissions).
#
# ## The two halves do not share a directory, on purpose
#
# NeetCode's own integration writes "Data Structures & Algorithms/<neetcode-slug>/submission-N.py"
# on its own schedule, and we have no say in when. Waunder only ever READS that tree, and writes
# its own solutions under `waunder/<category>/<slug>.py` — one file per problem, replaced in
# place. Neither side can clobber the other, and the two histories stay legible side by side.
#
# ## Pull never overwrites what the owner wrote here
#
# A submission is imported only into a problem whose solution in the app is still empty. The
# app is the place the owner edits; the repository is an archive of what was submitted. Without
# that rule a nightly pull would silently replace a reworked solution with an older submission.
#
# ## Push is content-addressed, so it is idempotent
#
# Each file's Git blob SHA is computed locally and compared with the one GitHub already reports
# in the tree. A problem that has not changed costs no request and makes no commit, so running
# the sync hourly, daily or twice in a row all leave the same repository.
module NeetcodeSync
  # NeetCode's own sync owns this prefix; Waunder reads it and never writes inside it.
  SUBMISSIONS_DIR = "Data Structures & Algorithms".freeze
  # Everything Waunder writes lives under here.
  PUSH_DIR = "waunder".freeze
  SUBMISSION = %r{\A#{Regexp.escape(SUBMISSIONS_DIR)}/(?<slug>[^/]+)/submission-(?<n>\d+)\.py\z}
  OTHER_CATEGORY = "other".freeze

  Outcome = Struct.new(:slug, :action, :detail, keyword_init: true) do
    def to_h = { "slug" => slug, "action" => action, "detail" => detail }.compact
  end

  module_function

  # The NeetCode slug for each Blind 75 problem, taken from the `neetcode_url` already in the
  # bank: https://neetcode.io/problems/duplicate-integer -> "duplicate-integer".
  def neetcode_slugs
    AssessmentPrep::Bank.blind75_problems.each_with_object({}) do |(slug, problem), map|
      nc = problem["neetcode_url"].to_s.split("/").last.presence
      map[nc] = slug if nc
    end
  end

  # Where one problem's solution lives in the repository.
  def push_path(problem)
    category = problem["category"].to_s.parameterize.presence || OTHER_CATEGORY
    "#{PUSH_DIR}/#{category}/#{problem['slug']}.py"
  end

  # The file as it should look in the repository: a short header naming the problem, then the
  # solution exactly as the owner wrote it.
  def push_body(problem)
    links = [ problem["leetcode_url"], problem["neetcode_url"], problem["url"] ].compact_blank
    header = [
      "# #{problem['title']}",
      ("# #{problem['difficulty'].capitalize} · #{problem['category']}" if problem["difficulty"].present?),
      *links.map { |link| "# #{link}" },
      "# Status: #{problem['status'].tr('_', ' ')}. Written in Waunder; this file is replaced on each sync."
    ].compact
    "#{header.join("\n")}\n\n#{problem['solution'].to_s.strip}\n"
  end

  # Import submissions from the repository into problems whose solution here is still empty.
  # Returns one Outcome per problem considered.
  def pull!(client: GithubContentsClient.new)
    by_neetcode = neetcode_slugs
    latest = latest_submissions(client.tree)
    rows = PrepProblemNote.where(problem_slug: by_neetcode.values).index_by(&:problem_slug)

    latest.filter_map do |neetcode_slug, entry|
      slug = by_neetcode[neetcode_slug]
      next if slug.nil?

      row = rows[slug]
      next Outcome.new(slug: slug, action: "kept", detail: "a solution is already written here") if row&.solution.present?

      body = client.read(entry.fetch("path")).fetch("content").to_s.strip
      next Outcome.new(slug: slug, action: "skipped", detail: "the submission is empty") if body.empty?

      row ||= PrepProblemNote.new(problem_slug: slug, source: "blind75")
      row.solution = "#{body}\n"
      # A submission in the repository means it was at least attempted; a status the owner has
      # already set (solved, review) is left exactly as it is.
      row.status = "attempted" if row.status == "not_started"
      row.save!
      Outcome.new(slug: slug, action: "imported", detail: entry.fetch("path"))
    rescue GithubContentsClient::NotFoundError, GithubContentsClient::RequestError => e
      Outcome.new(slug: slug, action: "failed", detail: e.message)
    end
  end

  # Write every touched problem's solution to the repository, skipping those whose bytes are
  # already there. `slug:` limits it to one problem (the screen's Push button).
  def push!(slug: nil, client: GithubContentsClient.new)
    raise GithubContentsClient::MissingTokenError, "GITHUB_TOKEN is not configured" unless client.writable?

    problems = pushable(slug)
    return [] if problems.empty?

    existing = client.tree.index_by { |entry| entry["path"] }

    problems.map do |problem|
      path = push_path(problem)
      body = push_body(problem)
      current = existing[path]
      if current && current["sha"] == GithubContentsClient.blob_sha(body)
        next Outcome.new(slug: problem["slug"], action: "unchanged", detail: path)
      end

      client.write(path: path, content: body, message: commit_message(problem), sha: current&.fetch("sha", nil))
      Outcome.new(slug: problem["slug"], action: current ? "updated" : "created", detail: path)
    rescue GithubContentsClient::RequestError => e
      Outcome.new(slug: problem["slug"], action: "failed", detail: e.message)
    end
  end

  # Problems with a solution worth publishing: everything the owner has actually written code
  # for. A problem with notes but no code has nothing to put in a .py file.
  def pushable(slug)
    data = AssessmentPrep::Problems.payload
    all = data["categories"].flat_map { |category| category["problems"] } + data["custom"]
    all.select { |problem| problem["solution"].to_s.strip.present? && (slug.nil? || problem["slug"] == slug) }
  end

  def commit_message(problem)
    "Waunder: #{problem['title']} (#{problem['slug']})"
  end

  # The highest-numbered submission per NeetCode slug — NeetCode keeps every attempt, and the
  # last one is the one worth importing.
  def latest_submissions(entries)
    entries.each_with_object({}) do |entry, best|
      match = SUBMISSION.match(entry["path"].to_s)
      next if match.nil?

      slug = match[:slug]
      number = match[:n].to_i
      best[slug] = entry.merge("number" => number) if best[slug].nil? || best[slug]["number"] < number
    end
  end

  # One report for either direction, for the API and the job log.
  def summarize(outcomes)
    outcomes.map(&:to_h).then do |list|
      { "problems" => list, "counts" => list.map { |o| o["action"] }.tally }
    end
  end
end
