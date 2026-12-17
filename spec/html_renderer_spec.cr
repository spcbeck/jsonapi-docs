require "./spec_helper"

describe JSONAPI::Docs::HTMLRenderer do
  it "renders self-contained HTML with zero external URLs, zero scripts, and proper escaping" do
    doc = JSONAPI::Docs.build(
      title: "Acme <API>",
      version: "1.0.0",
      description: %q(Docs with <script>alert(1)</script> escaping),
      servers: ["https://api.example.com"],
    ) do |api|
      api.resource(Fixtures::AuthorResource)
      api.get("/authors", summary: "List authors", collection: Fixtures::AuthorResource)
      api.post("/authors", summary: "Create author", request_type: "people", resource: Fixtures::AuthorResource)
    end

    html = doc.to_html(spec_url: "/openapi.json", csp_nonce: "nonce-123")

    html.should contain("<!doctype html>")
    html.should contain(%(<style nonce="nonce-123">))
    html.should contain("Acme &lt;API&gt;")
    html.should contain("&lt;script&gt;alert(1)&lt;/script&gt;")
    html.should_not contain("<script")
    html.should_not contain("cdn.")
    html.should_not contain("unpkg.com")
    html.should contain(%(href="/openapi.json"))
    html.should contain("m-get")
    html.should contain("m-post")
    html.should contain("/authors")
    html.should contain("AuthorResource")
    html.should_not contain("<th>Details</th>")
    html.should_not contain("<td></td>")
  end

  it "renders tag groups, synthesized examples, clickable $ref links, and valid anchors" do
    doc = JSONAPI::Docs.build(
      title: "Editorial",
      version: "1.0.0",
      tags: [JSONAPI::Docs::Tag.new(name: "Articles", description: "Article `CRUD` operations")],
    ) do |api|
      api.resource(Fixtures::AuthorResource) do |res|
        res.attribute(:name, example: "Ada Lovelace")
      end
      api.resource(Fixtures::ArticleResource) do |res|
        res.attribute(:title, description: "Headline", example: "Hello World")
        res.attribute(:word_count, schema: JSONAPI::Docs::Schema.integer(minimum: 0_i64))
        res.relationship(:author, target: Fixtures::AuthorResource, nullable: true, include_links: true)
      end

      api.get(
        "/articles",
        collection: Fixtures::ArticleResource,
        tags: ["Articles"],
        filters: {"status" => "Filter by `status` and ignore `<script>`"},
        errors: [422],
      )
    end

    html = doc.to_html

    html.should contain("<th>Details</th>")
    html.should contain("Headline")
    html.should contain("example: <code>Hello World</code>")
    html.should contain("enum: <code>draft</code>, <code>in_review</code>, <code>published</code>")
    html.should contain("format: <code>int64</code>")
    html.should contain("min: <code>0</code>")
    html.should contain("nullable &middot; includes links")
    html.should contain("Filter by <code>status</code> and ignore <code>&lt;script&gt;</code>")
    html.should_not contain("<script>")
    html.should_not contain("<td></td>")

    # Tag grouping
    html.should contain(%(id="tag-articles"))
    html.should contain("Article <code>CRUD</code> operations")

    # Synthesized example payload
    html.should contain("Example Payload")
    html.should contain("&quot;title&quot;: &quot;Hello World&quot;")

    # Clickable $ref and relationship links + matching IDs
    html.should contain(%(class="ref-link" href="#res-articles"))
    html.should contain(%(class="ref-link" href="#res-people"))
    html.should contain(%(class="ref-link" href="#schema-ErrorDocument"))
    html.should contain(%(id="schema-ErrorDocument"))

    ids = Set(String).new
    html.scan(/\bid="([^"]+)"/) { |match| ids << match[1] }
    html.scan(/href="#([^"]+)"/) { |match| ids.should contain(match[1]) }
  end

  it "renders an optional zero-JS sidebar API catalog switcher when provided" do
    doc = JSONAPI::Docs.build(title: "Demo API", version: "1.0.0") do |api|
      api.resource(Fixtures::AuthorResource)
      api.get("/authors", collection: Fixtures::AuthorResource)
    end

    doc.to_html.should_not contain("Public JSON:API Catalog")
    doc.to_html.should_not contain(%(<div class="compliance-box">))

    doc.compliance = JSONAPI::Docs::ComplianceInfo.new(
      level: JSONAPI::Docs::ComplianceLevel::MinorQuirk,
      spec_version: "1.0",
      content_type: "application/vnd.api+json; charset=utf-8",
      notes: ["Includes `charset=utf-8` parameter."],
    )

    catalog = [
      JSONAPI::Docs::CatalogEntry.new(
        title: "Demo API",
        href: "./",
        subtitle: "Crystal",
        active: true,
        category: "Reference Demo",
        compliance: JSONAPI::Docs::ComplianceLevel::Strict,
      ),
      JSONAPI::Docs::CatalogEntry.new(
        title: "Transit API",
        href: "mbta/",
        subtitle: "OpenAPI",
        category: "Transit & Developer Tools",
        compliance: JSONAPI::Docs::ComplianceLevel::Partial,
        subtitle_tooltip: "Built from <live> responses",
      ),
    ]
    with_catalog = doc.to_html(catalog: catalog)
    with_catalog.should contain("Public JSON:API Catalog")
    with_catalog.should contain("Reference Demo")
    with_catalog.should contain("Transit &amp; Developer Tools")
    with_catalog.should contain("Spec Compliance: Minor Quirk")
    with_catalog.should contain("JSON:API v1.0")
    with_catalog.should contain("compliance-dot c-strict")
    with_catalog.should contain("compliance-dot c-partial")
    with_catalog.should contain(%(class="api-link is-active" href="./"))
    with_catalog.should contain(%(class="api-link" href="mbta/"))
    with_catalog.should contain(%(<span class="api-badge" title="Built from &lt;live&gt; responses">OpenAPI</span>))
    with_catalog.should contain(%(<span class="api-badge">Crystal</span>))
    with_catalog.should contain("Transit API")
    with_catalog.should_not contain("<script")
  end

  it "renders an optional footer note at the end of the main column" do
    doc = JSONAPI::Docs.build(title: "Footer API", version: "1.0.0") do |api|
      api.resource(Fixtures::AuthorResource)
    end

    doc.to_html.should_not contain(%(<footer class="page-footer">))
    html = doc.to_html(footer_note: "Unofficial docs for `Footer API` & friends.")
    html.should contain(%(<footer class="page-footer"><p>Unofficial docs for <code>Footer API</code> &amp; friends.</p></footer>))
    html.index!("page-footer\"").should be > html.index!("<main")
  end

  it "renders response headers table inside response details" do
    doc = JSONAPI::Docs.build(title: "Headers HTML", version: "1.0.0") do |api|
      api.resource(Fixtures::AuthorResource)
      api.get(
        "/authors",
        collection: Fixtures::AuthorResource,
        errors: [429],
        response_headers: {"X-RateLimit-Remaining" => "Remaining `quota`"},
        headers_by_status: {
          429 => {
            "Retry-After" => JSONAPI::Docs::HeaderSpec.new(
              description: "Seconds to wait",
              schema: JSONAPI::Docs::Schema.integer,
              required: true,
            ),
          },
        },
      )
    end

    html = doc.to_html
    html.should contain("X-RateLimit-Remaining")
    html.should contain("Remaining <code>quota</code>")
    html.should contain("Retry-After")
    html.should contain("Seconds to wait")
  end
end
