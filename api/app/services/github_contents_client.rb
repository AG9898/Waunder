require "net/http"
require "json"
require "base64"
require "digest"
require "uri"

# Reads and writes single files in one GitHub repository through the Contents API.
#
# Owns every outbound GitHub call for the api/ service. The only repository it is pointed at
# is the owner's own solutions repo (NEETCODE_REPO), which is how practice solutions written
# in the PWA reach GitHub and how submissions synced there by NeetCode reach the checklist.
#
# Guardrails, mirroring OpenrouterClient and ResendInboundClient:
# - Reads work without a token, because the repository is public and an unauthenticated read
#   is enough to pull submissions; only writes raise MissingTokenError, so an owner who has
#   not set GITHUB_TOKEN still gets the pull half rather than an error on every sync.
# - Exposes an `http:` transport seam so specs never hit the network.
# - Never logs file contents or the token; only metadata (path, status, repo).
# - Writes carry the blob SHA they are replacing, so a concurrent change on GitHub is
#   rejected by GitHub itself (409) instead of being silently overwritten.
class GithubContentsClient
  API_ROOT = "https://api.github.com".freeze
  DEFAULT_REPO = "AG9898/neetcode-submissions".freeze
  DEFAULT_BRANCH = "main".freeze
  USER_AGENT = "Waunder/1.0 (+https://github.com/AG9898/Waunder)".freeze
  API_VERSION = "2022-11-28".freeze
  OPEN_TIMEOUT = 10
  READ_TIMEOUT = 30
  # A file bigger than this is not a practice solution; refuse rather than hold it in memory.
  MAX_FILE_BYTES = 512.kilobytes

  # Base error so callers can rescue any GitHub failure with one class.
  class Error < StandardError; end

  # Raised when a write is attempted with no GITHUB_TOKEN configured.
  class MissingTokenError < Error; end

  # Raised on a non-success response or a transport failure.
  class RequestError < Error
    attr_reader :status

    def initialize(message, status: nil)
      super(message)
      @status = status
    end
  end

  # Raised when a file is absent; separate from RequestError so a caller can treat
  # "not there yet" as the ordinary first-write case rather than a failure.
  class NotFoundError < Error; end

  def initialize(token: ENV["GITHUB_TOKEN"], repo: nil, branch: nil, http: nil)
    @token = token.to_s.strip
    @repo = (repo.presence || ENV["NEETCODE_REPO"].presence || DEFAULT_REPO).to_s.strip
    @branch = (branch.presence || ENV["NEETCODE_REPO_BRANCH"].presence || DEFAULT_BRANCH).to_s.strip
    @http = http
  end

  attr_reader :repo, :branch

  def writable?
    @token.present?
  end

  # Every blob in the repository at `branch`: [{ "path" =>, "sha" =>, "size" => }, ...].
  # One request for the whole tree, so a sync costs one read however many files it compares.
  def tree
    body = get("/repos/#{@repo}/git/trees/#{URI.encode_www_form_component(@branch)}?recursive=1")
    entries = body["tree"]
    raise RequestError, "GitHub tree response had no tree" unless entries.is_a?(Array)

    log("tree", entries: entries.size, truncated: body["truncated"]) if body["truncated"]
    entries.select { |entry| entry["type"] == "blob" }
  end

  # The decoded text of one file, with the blob SHA a later write must quote.
  def read(path)
    body = get("/repos/#{@repo}/contents/#{escape_path(path)}?ref=#{URI.encode_www_form_component(@branch)}")
    raise RequestError, "#{path} is not a file" unless body["type"] == "file"

    { "content" => decode(body), "sha" => body["sha"] }
  end

  # Create or replace one file. `sha` is the blob being replaced (nil to create). Returns the
  # new blob SHA, or nil when GitHub reported no change.
  def write(path:, content:, message:, sha: nil)
    raise MissingTokenError, "GITHUB_TOKEN is not configured" unless writable?
    raise RequestError, "#{path} is too large to write" if content.to_s.bytesize > MAX_FILE_BYTES

    payload = {
      message: message,
      content: Base64.strict_encode64(content.to_s),
      branch: @branch
    }
    payload[:sha] = sha if sha.present?

    body = put("/repos/#{@repo}/contents/#{escape_path(path)}", payload)
    log("wrote", path: path)
    body.dig("content", "sha")
  end

  # Git's own object id for a blob, computed locally. Comparing this with the SHA in `tree`
  # tells us whether a file already holds exactly these bytes, so an unchanged solution costs
  # no request at all and a repeated sync makes no commit.
  def self.blob_sha(content)
    bytes = content.to_s.dup.force_encoding(Encoding::BINARY)
    Digest::SHA1.hexdigest("blob #{bytes.bytesize}\0#{bytes}")
  end

  private

  # Each segment is escaped on its own: the repository really does have a directory called
  # "Data Structures & Algorithms", and its slashes must stay slashes.
  def escape_path(path)
    path.to_s.split("/").map { |segment| URI.encode_www_form_component(segment).gsub("+", "%20") }.join("/")
  end

  def decode(body)
    raise RequestError, "#{body['path']} is too large to read" if body["size"].to_i > MAX_FILE_BYTES
    return body["content"].to_s if body["encoding"] == "none"
    raise RequestError, "unexpected encoding #{body['encoding'].inspect}" unless body["encoding"] == "base64"

    Base64.decode64(body["content"].to_s).force_encoding(Encoding::UTF_8).scrub
  end

  def get(path)
    request = Net::HTTP::Get.new(URI("#{API_ROOT}#{path}"))
    perform(request)
  end

  def put(path, payload)
    request = Net::HTTP::Put.new(URI("#{API_ROOT}#{path}"))
    request["Content-Type"] = "application/json"
    request.body = JSON.generate(payload)
    perform(request)
  end

  def perform(request)
    uri = request.uri
    request["Accept"] = "application/vnd.github+json"
    request["X-GitHub-Api-Version"] = API_VERSION
    request["User-Agent"] = USER_AGENT
    request["Authorization"] = "Bearer #{@token}" if @token.present?

    response = client.request(uri, request)
    status = response.code.to_i
    raise NotFoundError, "#{request.path.split('?').first} is not in #{@repo}" if status == 404
    unless status.between?(200, 299)
      log("request_failed", status: status, path: uri.path)
      raise RequestError.new("GitHub request failed with status #{status}", status: status)
    end

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise RequestError, "GitHub returned invalid JSON"
  rescue Timeout::Error, IOError, SystemCallError => e
    raise RequestError, "GitHub request failed: #{e.class.name}"
  end

  # Thin seam so tests can inject a fake transport without live calls.
  def client
    @http || NetHttpTransport
  end

  # Default transport using stdlib Net::HTTP with timeouts.
  module NetHttpTransport
    module_function

    def request(uri, request)
      Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: OPEN_TIMEOUT,
        read_timeout: READ_TIMEOUT
      ) { |http| http.request(request) }
    end
  end

  # Logs metadata only — never file contents, and never the token.
  def log(event, **fields)
    detail = fields.map { |k, v| "#{k}=#{v}" }.join(" ")
    Rails.logger.info("GithubContentsClient #{event} repo=#{@repo} #{detail}".strip)
  end
end
