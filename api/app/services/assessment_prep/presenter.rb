module AssessmentPrep
  # Serializes attempts for the PWA. An in-progress attempt exposes only what the
  # real assessment shows on screen: the scenario, the prompt and the options in
  # their shuffled order. Keys, rationales, principle tags, alignment and every
  # explanation stay in Rails until the attempt is submitted, after which the
  # frozen `result` snapshot is returned instead. A repository task shows its
  # starter repo and visible tests while in progress; its hidden tests are only
  # released once the files are frozen (`grading`), and its behaviour notes and
  # reference fix only in the completed result.
  module Presenter
    KIND_META = {
      "work_simulation" => {
        "title" => "Work Simulation",
        "summary" => "A simulated workday as a new SDE: rate, choose and rank responses to emails, " \
                     "chats, tickets and dashboards. Timed at 45 minutes, one item at a time, no going back."
      },
      "work_style" => {
        "title" => "Work Style Surveys",
        "summary" => "Two short questionnaires (software development, then general). Choose which statement " \
                     "describes you and how strongly. Untimed, but the real one takes about 6 minutes; answer at pace."
      },
      "repo_task" => {
        "title" => "AI-assisted repository task",
        "summary" => "The second coding question: fix reported issues in an unfamiliar Python repository in " \
                     "60 minutes, with an AI assistant in the IDE. Run the visible tests as you go; hidden " \
                     "tests grade the result, then a written review covers your fix and how you used the assistant."
      }
    }.freeze

    ASSISTANT_MODES = [
      { "id" => "read_only", "label" => "Chat only",
        "summary" => "The assistant sees only the file you have open and answers in chat. You make every edit." },
      { "id" => "edit", "label" => "Can edit files",
        "summary" => "The assistant sees the whole repository and can rewrite files when you ask it to." }
    ].freeze

    module_function

    def summary(attempt)
      {
        id: attempt.id,
        kind: attempt.kind,
        status: attempt.status,
        score: attempt.score&.to_f,
        verdict: attempt.result.dig("verdict", "label"),
        band: attempt.result.dig("verdict", "band"),
        item_count: attempt.kind == "repo_task" ? 0 : attempt.layout.size,
        answered_count: attempt.kind == "repo_task" ? 0 : attempt.responses.size,
        scenario: attempt.kind == "repo_task" ? attempt.layout.first&.fetch("scenario", nil) : nil,
        assistant_mode: attempt.kind == "repo_task" ? attempt.layout.first&.fetch("assistant_mode", nil) : nil,
        started_at: attempt.started_at,
        completed_at: attempt.completed_at,
        duration_seconds: attempt.duration_seconds
      }
    end

    def detail(attempt)
      base = summary(attempt).merge(
        title: KIND_META.dig(attempt.kind, "title"),
        time_limit_seconds: attempt.time_limit_seconds,
        deadline_at: attempt.deadline_at,
        responses: attempt.kind == "repo_task" ? {} : attempt.responses
      )
      return base.merge(result: attempt.result) if attempt.completed?
      return base.merge(repo_task_workspace(attempt)) if attempt.kind == "repo_task"

      base.merge(intro: intro(attempt.kind), items: attempt.layout.map { |entry| present_item(attempt.kind, entry) })
    end

    def scenarios
      Bank.repo_tasks.values.map { |t| t.slice("slug", "title", "summary", "difficulty") }
    end

    def repo_task_workspace(attempt)
      task = Bank.repo_task(attempt.layout.first&.fetch("scenario", nil))
      raise KeyError, "repo task #{attempt.layout.first.inspect} is missing from the bank" if task.nil?

      workspace = {
        responses: {},
        task: task.slice("slug", "title", "difficulty", "prompt"),
        starter: task.fetch("starter"),
        files: RepoTask::Files.current(attempt, task),
        test_runs: attempt.responses["test_runs"].to_i,
        transcript: attempt.transcript.map { |m| m.slice("role", "text", "open_file", "edits", "at") }
      }
      attempt.grading? ? workspace.merge(hidden_tests: task.fetch("hidden")) : workspace
    end

    def intro(kind)
      return Bank.simulation["intro"].presence || KIND_META.dig(kind, "summary") if kind == "work_simulation"

      KIND_META.dig(kind, "summary")
    end

    def present_item(kind, entry)
      item = Bank.item(kind, entry["item_id"])
      raise KeyError, "prep item #{entry['item_id']} is missing from the #{kind} bank" if item.nil?

      kind == "work_simulation" ? simulation_item(item, entry) : style_item(item, entry)
    end

    def simulation_item(item, entry)
      options = item.fetch("options").index_by { |o| o["id"] }
      {
        id: item["id"],
        type: item["type"],
        channel: item["channel"],
        from: item["from"],
        subject: item["subject"],
        context: item["context"],
        exhibit: item["exhibit"],
        prompt: item["prompt"],
        options: entry.fetch("option_order").map { |id| { id: id, text: options.fetch(id)["text"] } }
      }
    end

    def style_item(item, entry)
      section = Bank.style_sections.find { |s| s["id"] == entry["section"] } || {}
      base = { id: item["id"], type: item["type"], section: entry["section"], section_title: section["title"],
               section_intro: section["intro"] }
      return base.merge(text: item["text"]) if item["type"] == "likert"

      left, right = entry["flip"] ? [ item["b"], item["a"] ] : [ item["a"], item["b"] ]
      base.merge(left: left, right: right)
    end
  end
end
