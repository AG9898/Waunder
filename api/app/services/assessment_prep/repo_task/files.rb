module AssessmentPrep
  module RepoTask
    # The owner's working copy of a repository task, as the browser sends it.
    # Paths are kept to plain relative text-file paths inside the workspace (no
    # `..`, nothing under the runner's `_hidden/` grading directory), and the
    # whole tree is size-bounded so an autosave cannot grow without limit.
    module Files
      PATH = %r{\A(?!/)(?!.*(?:\A|/)\.\.(?:/|\z))(?!_hidden(?:/|\z))[A-Za-z0-9_][A-Za-z0-9_./-]{0,160}\z}
      MAX_FILES = 80
      MAX_FILE_BYTES = 200_000
      MAX_TOTAL_BYTES = 1_000_000

      module_function

      # Returns a path => text Hash, or nil when the payload is not a file map.
      def normalize(raw)
        hash = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw
        return nil unless hash.is_a?(Hash)

        total = 0
        hash.each_with_object({}) do |(path, text), out|
          path = path.to_s
          next unless PATH.match?(path) && text.is_a?(String)
          next if text.bytesize > MAX_FILE_BYTES || out.size >= MAX_FILES

          total += text.bytesize
          break out if total > MAX_TOTAL_BYTES

          out[path] = text
        end
      end

      # The files the owner is working on: the saved copy, or the starter repo.
      def current(attempt, task)
        saved = attempt.responses["files"]
        saved.is_a?(Hash) && saved.any? ? saved : task.fetch("starter")
      end
    end
  end
end
