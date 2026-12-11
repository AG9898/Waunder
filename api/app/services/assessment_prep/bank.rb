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
      @principles = @coding = @simulation = @style = @simulation_items = @style_items = nil
    end

    def load(name)
      YAML.safe_load_file((@dir || DIR).join("#{name}.yml"), permitted_classes: [], aliases: false)
    end
  end
end
