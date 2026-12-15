require "rails_helper"

RSpec.describe GithubContentsClient do
  # Namespaced: openrouter_client_spec.rb defines top-level FakeResponse/FakeTransport and
  # RSpec loads every spec into one process.
  class GithubFakeResponse
    attr_reader :code, :body

    def initialize(code, body)
      @code = code.to_s
      @body = body.is_a?(String) ? body : JSON.generate(body)
    end
  end

  class GithubFakeTransport
    attr_reader :requests

    def initialize(*responses)
      @responses = responses
      @requests = []
    end

    def request(uri, request)
      @requests << [ uri, request ]
      @responses.shift || GithubFakeResponse.new(200, {})
    end
  end

  def client(transport, token: "ghp_test")
    described_class.new(token: token, repo: "owner/repo", branch: "main", http: transport)
  end

  describe "#tree" do
    it "asks for the whole tree in one recursive request and keeps only blobs" do
      transport = GithubFakeTransport.new(
        GithubFakeResponse.new(200, "tree" => [
          { "path" => "a", "type" => "tree", "sha" => "t1" },
          { "path" => "a/b.py", "type" => "blob", "sha" => "b1", "size" => 12 }
        ])
      )

      entries = client(transport).tree

      expect(entries.map { |e| e["path"] }).to eq([ "a/b.py" ])
      uri, request = transport.requests.first
      expect(uri.to_s).to eq("https://api.github.com/repos/owner/repo/git/trees/main?recursive=1")
      expect(request["Authorization"]).to eq("Bearer ghp_test")
      expect(request["Accept"]).to eq("application/vnd.github+json")
      expect(request["User-Agent"]).to eq(described_class::USER_AGENT)
    end

    it "reads a public repository with no token at all" do
      transport = GithubFakeTransport.new(GithubFakeResponse.new(200, "tree" => []))

      expect(client(transport, token: nil).tree).to eq([])
      _uri, request = transport.requests.first
      expect(request["Authorization"]).to be_nil
    end
  end

  describe "#read" do
    it "decodes the file and escapes each path segment, slashes kept" do
      transport = GithubFakeTransport.new(
        GithubFakeResponse.new(200, "type" => "file", "encoding" => "base64", "size" => 6,
                                    "content" => Base64.strict_encode64("x = 1\n"), "sha" => "abc")
      )

      result = client(transport).read("Data Structures & Algorithms/two-integer-sum/submission-0.py")

      expect(result).to eq("content" => "x = 1\n", "sha" => "abc")
      uri, = transport.requests.first
      expect(uri.to_s).to start_with(
        "https://api.github.com/repos/owner/repo/contents/Data%20Structures%20%26%20Algorithms/two-integer-sum/"
      )
      expect(uri.to_s).to end_with("submission-0.py?ref=main")
    end

    it "raises NotFoundError for a missing file, separately from other failures" do
      transport = GithubFakeTransport.new(GithubFakeResponse.new(404, "message" => "Not Found"))
      expect { client(transport).read("nope.py") }.to raise_error(described_class::NotFoundError)

      transport = GithubFakeTransport.new(GithubFakeResponse.new(500, "message" => "boom"))
      expect { client(transport).read("x.py") }.to raise_error(described_class::RequestError, /500/)
    end
  end

  describe "#write" do
    it "PUTs base64 content on the branch, quoting the blob it replaces" do
      transport = GithubFakeTransport.new(
        GithubFakeResponse.new(200, "content" => { "sha" => "new-sha" })
      )

      sha = client(transport).write(path: "waunder/a/b.py", content: "y = 2\n", message: "m", sha: "old-sha")

      expect(sha).to eq("new-sha")
      uri, request = transport.requests.first
      expect(uri.to_s).to eq("https://api.github.com/repos/owner/repo/contents/waunder/a/b.py")
      body = JSON.parse(request.body)
      expect(Base64.decode64(body.fetch("content"))).to eq("y = 2\n")
      expect(body).to include("message" => "m", "branch" => "main", "sha" => "old-sha")
    end

    it "omits sha when creating a file" do
      transport = GithubFakeTransport.new(GithubFakeResponse.new(201, "content" => { "sha" => "s" }))
      client(transport).write(path: "waunder/a/b.py", content: "x", message: "m")
      expect(JSON.parse(transport.requests.first.last.body)).not_to have_key("sha")
    end

    it "refuses to write with no token, and says so as its own error" do
      transport = GithubFakeTransport.new
      subject = client(transport, token: "  ")

      expect(subject.writable?).to be(false)
      expect { subject.write(path: "a.py", content: "x", message: "m") }
        .to raise_error(described_class::MissingTokenError)
      expect(transport.requests).to be_empty
    end
  end

  describe ".blob_sha" do
    it "matches Git's own object id, so an unchanged file needs no request" do
      # `printf 'hello\n' | git hash-object --stdin`
      expect(described_class.blob_sha("hello\n")).to eq("ce013625030ba8dba906f756967f9e9ca394464a")
      expect(described_class.blob_sha("")).to eq("e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    end

    it "counts bytes, not characters" do
      expect(described_class.blob_sha("é")).to eq(described_class.blob_sha("é".dup.force_encoding("BINARY")))
    end
  end
end
