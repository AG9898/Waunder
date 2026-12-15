# Publishes the coding-practice solutions written in the PWA to the owner's GitHub solutions
# repository once a day (MaintenanceScheduler's `neetcode_sync` task), so a solution reaches
# the repo even when the owner never presses Push on the problem screen.
#
# Push only. The pull direction (importing NeetCode's own submissions) stays owner-driven,
# because it writes to problems in the app and should happen when the owner is looking at the
# result, not overnight.
#
# The job is a no-op without GITHUB_TOKEN, and NeetcodeSync#push! skips any file whose bytes
# are already in the repository, so a day with no practice makes no commit.
class SyncNeetcodeSolutionsJob < ApplicationJob
  queue_as :default

  def perform
    client = GithubContentsClient.new
    unless client.writable?
      Rails.logger.info("SyncNeetcodeSolutionsJob skipped (no GITHUB_TOKEN)")
      return
    end

    counts = NeetcodeSync.summarize(NeetcodeSync.push!(client: client)).fetch("counts")
    Rails.logger.info("SyncNeetcodeSolutionsJob repo=#{client.repo} #{counts.map { |k, v| "#{k}=#{v}" }.join(' ')}".strip)
  rescue GithubContentsClient::Error => e
    # A GitHub outage or a revoked token must not take the scheduler's tick down; the next
    # day's run (or a Push from the screen) retries on its own.
    Rails.logger.error("SyncNeetcodeSolutionsJob failed: #{e.class}: #{e.message}")
  end
end
