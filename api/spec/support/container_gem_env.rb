require "open3"
require "tmpdir"

# Builds a gem environment that mimics the deployed container: gems reachable
# through GEM_HOME/BUNDLE_PATH symlinks rather than this checkout's Bundler
# context. Standalone `bin/*` executables are smoke-tested through it because
# the failure it catches only happens outside `bundle exec` -- a Gemfile pin on
# a Ruby default gem (json) aborts Bundler if the executable requires that gem
# before `config/environment` (AGENTS.md 2026-09-14).
module ContainerGemEnv
  def link(target, link_path)
    FileUtils.mkdir_p(File.dirname(link_path))
    File.symlink(target, link_path) unless File.exist?(link_path)
  end

  def link_spec(spec, base_dir)
    link(spec.full_gem_path, File.join(base_dir, "gems", spec.full_name))
    link(spec.loaded_from, File.join(base_dir, "specifications", "#{spec.full_name}.gemspec"))
    return if spec.extensions.empty? || !File.directory?(spec.extension_dir)

    relative = Pathname(spec.extension_dir).relative_path_from(Pathname(spec.base_dir))
    link(spec.extension_dir, File.join(base_dir, relative))
  end

  def container_gem_env(root)
    gem_home = File.join(root, "gem_home")
    bundle_path = File.join(root, "bundle")
    bundle_gems = File.join(bundle_path, RUBY_ENGINE, RbConfig::CONFIG["ruby_version"])

    Bundler.load.specs.each do |spec|
      next if spec.default_gem?

      link_spec(spec, spec.name == "bundler" ? gem_home : bundle_gems)
    end

    {
      "GEM_HOME" => gem_home,
      "GEM_PATH" => gem_home,
      "BUNDLE_PATH" => bundle_path,
      "BUNDLE_GEMFILE" => Rails.root.join("Gemfile").to_s,
      "RAILS_ENV" => "test"
    }
  end

  # Run a repo executable the way the container would, outside Bundler.
  def run_container_executable(*args)
    Dir.mktmpdir do |root|
      env = container_gem_env(root)

      Bundler.with_unbundled_env do
        Open3.capture3(env, Rails.root.join(args.first).to_s, *args.drop(1))
      end
    end
  end
end
