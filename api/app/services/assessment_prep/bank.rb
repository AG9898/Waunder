module AssessmentPrep
  # Read-only access to the assessment-prep question banks in
  # config/assessment_prep/*.yml. The banks hold the answer keys, so nothing here
  # is serialized to the client directly: AssessmentPrep::Presenter strips keys
  # before an attempt is in progress, and only a completed attempt's frozen
  # `result` carries them.
  module Bank
    DIR = Rails.root.join("config/assessment_prep")
    SIMULATION_TYPES = %w[rate mostleast choice rank].freeze
    STYLE_TYPES = %w[pair likert].freeze

    module_function

    def principles
      @principles ||= load("principles")["principles"].index_by { |p| p["key"] }.freeze
    end

    def principle_name(key)
      principles.dig(key, "name") || key.to_s.humanize
    end

    def coding
      @coding ||= load("coding").freeze
    end

    # The Blind 75 checklist (config/assessment_prep/blind75.yml): categories in
    # NeetCode's order, each with its problems. No hints or solutions, by design.
    def blind75
      @blind75 ||= load("blind75").freeze
    end

    # slug => problem, with its category name folded in.
    def blind75_problems
      @blind75_problems ||= blind75.fetch("categories").each_with_object({}) do |category, by_slug|
        category.fetch("problems").each { |problem| by_slug[problem.fetch("slug")] = problem.merge("category" => category.fetch("name")).freeze }
      end.freeze
    end

    def simulation
      @simulation ||= load("work_simulation").freeze
    end

    def style
      @style ||= load("work_style").freeze
    end

    def simulation_items
      @simulation_items ||= simulation.fetch("items").index_by { |item| item["id"] }.freeze
    end

    def style_items
      @style_items ||= style.fetch("items").index_by { |item| item["id"] }.freeze
    end

    def style_sections
      style.fetch("sections")
    end

    # The AI-assisted repository tasks, one directory each under repo_tasks/:
    # task.yml (prompt + secret behaviour notes), starter/ (the repo as handed
    # out), hidden/ (grading tests) and reference/ (the files a correct fix
    # changes). Validated by web/scripts/check-repo-tasks.mjs in Pyodide.
    def repo_tasks
      @repo_tasks ||= Dir.glob((@dir || DIR).join("repo_tasks/*/task.yml")).sort.to_h do |path|
        root = Pathname(path).dirname
        task = YAML.safe_load_file(path, permitted_classes: [], aliases: false)
        task = task.merge(
          "starter" => read_tree(root.join("starter")),
          "hidden" => read_tree(root.join("hidden")),
          "reference" => read_tree(root.join("reference"))
        )
        [ task.fetch("slug"), task.freeze ]
      end.freeze
    end

    def repo_task(slug)
      repo_tasks[slug]
    end

    def read_tree(root)
      return {} unless root.directory?

      Dir.glob(root.join("**/*")).sort.filter_map do |path|
        next if File.directory?(path) || path.include?("__pycache__")

        [ Pathname(path).relative_path_from(root).to_s, File.read(path) ]
      end.to_h
    end

    def item(kind, id)
      case kind
      when "work_simulation" then simulation_items[id]
      when "work_style" then style_items[id]
      end
    end

    # Specs point the bank at fixture YAML with `use_dir`; production never reloads.
    def use_dir(dir)
      @dir = dir.nil? ? nil : Pathname(dir)
      reset!
    end

    def reset!
      @principles = @coding = @simulation = @style = @simulation_items = @style_items = @repo_tasks = nil
      @blind75 = @blind75_problems = nil
    end

    def load(name)
      YAML.safe_load_file((@dir || DIR).join("#{name}.yml"), permitted_classes: [], aliases: false)
    end
  end
end
