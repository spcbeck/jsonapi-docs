require "./spec_helper"

private def run_handler(
  handler : HTTP::Handler,
  method : String,
  path : String,
  headers : HTTP::Headers = HTTP::Headers.new,
  &next_block : HTTP::Server::Context ->
) : HTTP::Server::Response
  request = HTTP::Request.new(method, path, headers: headers)
  io = IO::Memory.new
  response = HTTP::Server::Response.new(io)
  context = HTTP::Server::Context.new(request, response)
  handler.next = next_block
  handler.call(context)
  response.close
  response
end

describe JSONAPI::Docs::Handler do
  doc = JSONAPI::Docs.build(title: "Test API", version: "0.1.0") do |api|
    api.resource(Fixtures::AuthorResource)
    api.get("/api/authors", collection: Fixtures::AuthorResource)
  end

  it "serves OpenAPI JSON with ETag and 304 Not Modified support" do
    handler = JSONAPI::Docs::Handler.new(doc, spec_path: "/api/openapi.json", docs_path: "/api/docs")

    io = IO::Memory.new
    req = HTTP::Request.new("GET", "/api/openapi.json")
    resp = HTTP::Server::Response.new(io)
    handler.call(HTTP::Server::Context.new(req, resp))
    resp.close

    io.rewind
    raw = io.gets_to_end
    raw.should contain("HTTP/1.1 200 OK")
    raw.should contain("application/openapi+json; charset=utf-8")
    etag = resp.headers["ETag"]
    etag.should_not be_empty

    parsed_body = raw.split("\r\n\r\n", 2)[1]
    JSON.parse(parsed_body)["openapi"].should eq("3.1.0")

    io_304 = IO::Memory.new
    req_304 = HTTP::Request.new("GET", "/api/openapi.json", headers: HTTP::Headers{"If-None-Match" => etag})
    resp_304 = HTTP::Server::Response.new(io_304)
    handler.call(HTTP::Server::Context.new(req_304, resp_304))
    resp_304.close
    resp_304.status.should eq(HTTP::Status::NOT_MODIFIED)
  end

  it "serves HTML docs with optional dynamic CSP nonce and supports HEAD" do
    handler = JSONAPI::Docs::Handler.new(
      doc,
      spec_path: "/api/openapi.json",
      docs_path: "/api/docs",
      csp_nonce: ->(ctx : HTTP::Server::Context) : String? { ctx.request.headers["X-Nonce"]? },
    )

    io = IO::Memory.new
    req = HTTP::Request.new("GET", "/api/docs", headers: HTTP::Headers{"X-Nonce" => "dyn-99"})
    resp = HTTP::Server::Response.new(io)
    handler.call(HTTP::Server::Context.new(req, resp))
    resp.close

    io.rewind
    raw = io.gets_to_end
    raw.should contain("HTTP/1.1 200 OK")
    raw.should contain("text/html; charset=utf-8")
    raw.should contain(%(nonce="dyn-99"))

    head_io = IO::Memory.new
    head_req = HTTP::Request.new("HEAD", "/api/docs")
    head_resp = HTTP::Server::Response.new(head_io)
    handler.call(HTTP::Server::Context.new(head_req, head_resp))
    head_resp.close

    head_io.rewind
    head_raw = head_io.gets_to_end
    head_raw.should contain("HTTP/1.1 200 OK")
    head_raw.split("\r\n\r\n", 2)[1].should eq("")
  end

  it "works cleanly when mounted before JSONAPI::MediaTypeHandler" do
    docs_handler = JSONAPI::Docs::Handler.new(doc, spec_path: "/api/openapi.json", docs_path: "/api/docs")
    media_handler = JSONAPI::MediaTypeHandler.new(prefix: "/api")
    docs_handler.next = media_handler
    media_handler.next = ->(ctx : HTTP::Server::Context) do
      ctx.response.status = HTTP::Status::OK
      ctx.response.print("api-ok")
    end

    # Browser Accept: text/html on /api/docs succeeds even under /api prefix
    html_io = IO::Memory.new
    html_req = HTTP::Request.new("GET", "/api/docs", headers: HTTP::Headers{"Accept" => "text/html"})
    html_resp = HTTP::Server::Response.new(html_io)
    docs_handler.call(HTTP::Server::Context.new(html_req, html_resp))
    html_resp.close
    html_resp.status.should eq(HTTP::Status::OK)

    # Regular /api/authors still enforces JSON:API Accept negotiation via MediaTypeHandler
    api_io = IO::Memory.new
    api_req = HTTP::Request.new("GET", "/api/authors", headers: HTTP::Headers{"Accept" => "text/html"})
    api_resp = HTTP::Server::Response.new(api_io)
    docs_handler.call(HTTP::Server::Context.new(api_req, api_resp))
    api_resp.close
    api_resp.status.should eq(HTTP::Status::NOT_ACCEPTABLE)

    ok_io = IO::Memory.new
    ok_req = HTTP::Request.new("GET", "/api/authors", headers: HTTP::Headers{"Accept" => JSONAPI::MEDIA_TYPE})
    ok_resp = HTTP::Server::Response.new(ok_io)
    docs_handler.call(HTTP::Server::Context.new(ok_req, ok_resp))
    ok_resp.close
    ok_resp.status.should eq(HTTP::Status::OK)
  end

  it "serves static cached HTML docs with ETag and 304 Not Modified, skipping static ETag for dynamic CSP nonce" do
    static_handler = JSONAPI::Docs::Handler.new(doc, spec_path: "/api/openapi.json", docs_path: "/api/docs")

    io = IO::Memory.new
    req = HTTP::Request.new("GET", "/api/docs")
    resp = HTTP::Server::Response.new(io)
    static_handler.call(HTTP::Server::Context.new(req, resp))
    resp.close

    resp.status.should eq(HTTP::Status::OK)
    etag = resp.headers["ETag"]
    etag.should_not be_empty

    io_304 = IO::Memory.new
    req_304 = HTTP::Request.new("GET", "/api/docs", headers: HTTP::Headers{"If-None-Match" => "W/#{etag}"})
    resp_304 = HTTP::Server::Response.new(io_304)
    static_handler.call(HTTP::Server::Context.new(req_304, resp_304))
    resp_304.close
    resp_304.status.should eq(HTTP::Status::NOT_MODIFIED)

    head_304_io = IO::Memory.new
    head_304_req = HTTP::Request.new("HEAD", "/api/docs", headers: HTTP::Headers{"If-None-Match" => etag})
    head_304_resp = HTTP::Server::Response.new(head_304_io)
    static_handler.call(HTTP::Server::Context.new(head_304_req, head_304_resp))
    head_304_resp.close
    head_304_resp.status.should eq(HTTP::Status::NOT_MODIFIED)

    dynamic_handler = JSONAPI::Docs::Handler.new(
      doc,
      spec_path: "/api/openapi.json",
      docs_path: "/api/docs",
      csp_nonce: ->(_ctx : HTTP::Server::Context) : String? { "dyn-1" },
    )
    dyn_io = IO::Memory.new
    dyn_req = HTTP::Request.new("GET", "/api/docs")
    dyn_resp = HTTP::Server::Response.new(dyn_io)
    dynamic_handler.call(HTTP::Server::Context.new(dyn_req, dyn_resp))
    dyn_resp.close
    dyn_resp.status.should eq(HTTP::Status::OK)
    dyn_resp.headers["ETag"]?.should be_nil
  end
end
