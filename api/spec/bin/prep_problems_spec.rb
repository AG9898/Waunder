require "rails_helper"
require_relative "../support/container_gem_env"

RSpec.describe "bin/prep-problems and bin/prep-problems-import" do
  include ContainerGemEnv

  # The executables write through their own process and connection, outside any
  # example transaction, so this group runs without one and cleans up itself.
  self.use_transactional_tests = false
  around do |example|
    PrepProblemNote.delete_all
    example.run
  ensure
    PrepProblemNote.delete_all
  end

  it "imports idempotently, then prints the notes as Markdown" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "notes.json")
      File.write(path, JSON.generate(
        "version" => 1,
        "problems" => [
          { "slug" => "two-sum", "status" => "solved", "notes" => "dict", "solution" => "pass" },
          { "source" => "custom", "title" => "Koko Eating Bananas", "status" => "attempted" }
        ]
      ))

      stdout, stderr, status = run_container_executable("bin/prep-problems-import", path)
      expect(status).to be_success, stderr
      expect(JSON.parse(stdout)).to eq("created" => 2, "updated" => 0, "unchanged" => 0, "total" => 2)

      stdout, stderr, status = run_container_executable("bin/prep-problems-import", path)
      expect(status).to be_success, stderr
      expect(JSON.parse(stdout)).to include("created" => 0, "unchanged" => 2)

      stdout, stderr, status = run_container_executable("bin/prep-problems")
      expect(status).to be_success, stderr
      expect(stdout).to include("### Two Sum (easy, solved)", "```python\npass\n```", "### Koko Eating Bananas (attempted)")
    end
  end

  it "rejects a malformed file without saving anything" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.json")
      File.write(path, JSON.generate("version" => 1, "problems" => [ { "slug" => "nope", "status" => "solved" } ]))

      _stdout, stderr, status = run_container_executable("bin/prep-problems-import", path)
      expect(status).not_to be_success
      expect(stderr).to include("Import failed, nothing saved")
    end
    expect(PrepProblemNote.count).to eq(0)
  end
end
