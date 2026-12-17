# jsonapi-docs

[![CI](https://github.com/spcbeck/jsonapi-docs/actions/workflows/ci.yml/badge.svg)](https://github.com/spcbeck/jsonapi-docs/actions/workflows/ci.yml)
[![Docs](https://img.shields.io/badge/docs-github%20pages-blue)](https://spcbeck.github.io/jsonapi-docs/)
[![License](https://img.shields.io/github/license/spcbeck/jsonapi-docs)](LICENSE)

Companion OpenAPI 3.1 (JSON Schema 2020-12) generator, self-contained HTML documentation renderer, and `HTTP::Handler` for [`jsonapi-crystal`](https://github.com/spcbeck/jsonapi-crystal).

Keeps `jsonapi-crystal` lightweight with zero runtime dependencies while deriving OpenAPI schemas directly from your existing `JSONAPI::Resource` classes and `JSON::Serializable` request input structs at compile time.

## Features

- **Compile-Time `JSONAPI::Resource` Introspection:** Automatically extracts `jsonapi_type`, `jsonapi_attributes`, `jsonapi_has_one`, `jsonapi_has_many`, `jsonapi_lid`, Crystal `Enum` values, `Time`/`UUID`/`URI` formats, and nilable OpenAPI 3.1 type arrays (`["string", "null"]`).
- **`JSON::Serializable` Request Input Schemas:** Inspects `POST`/`PATCH` attribute structs (honoring `@[JSON::Field(key: ..., ignore: ..., ignore_deserialize: ...)]` and default values) to build spec-compliant request documents.
- **Shared `QueryPolicy` (Single Source of Truth):** Define `includes`, `sorts`, `filters`, `fields`, and pagination style once—emit OpenAPI query parameters *and* call `policy.validate!(query)` at runtime via `JSONAPI::QueryParams#validate!`.
- **Dotted `include` Tree Resolution:** Resolves `include` paths like `"comments.author"` across registered resources to emit exact `included` array schemas.
- **Zero-Network, Zero-JS HTML Reference:** Built-in `HTMLRenderer` produces a single self-contained HTML page with inline CSS (optional `csp_nonce`), no external CDNs, and no `<script>` tags.
- **Live `HTTP::Handler` & Static Exporter:** Serve cached `/openapi.json` (with `ETag` / `304 Not Modified` / `HEAD`) and `/docs` directly from `HTTP::Server`, or export static files during CI/builds.
- **Existing Specs & Live Sampling:** Load OpenAPI 3.1, 3.0, or Swagger 2.0 files with `OpenAPILoader`, or infer docs from a live JSON:API server with `Sampler` (personal data in sampled examples is redacted by default).
- **Spec Slicing & Compliance Notes:** Split huge vendor specs into tag-based pages with `OpenAPISlicer`, and flag JSON:API spec quirks with `ComplianceAuditor`.

## Installation

Add `jsonapi_docs` alongside `jsonapi` in your `shard.yml`:

```yaml
dependencies:
  jsonapi:
    github: spcbeck/jsonapi-crystal
    version: ~> 0.5.0
  jsonapi_docs:
    github: spcbeck/jsonapi-docs
    version: ~> 0.3.0
```

Run `shards install`, then `require "jsonapi_docs"`.

## Usage

### 1. Define Your Specification from Existing Resources

```crystal
require "jsonapi"
require "jsonapi_docs"

class AuthorResource
  include JSONAPI::Resource
  jsonapi_type "people"
  jsonapi_attributes :name, :twitter
  getter id : Int32
  getter name : String
  getter twitter : String?

  def initialize(@id : Int32, @name : String, @twitter : String? = nil)
  end
end

class ArticleResource
  include JSONAPI::Resource
  jsonapi_type "articles"
  jsonapi_attributes :title, :status
  jsonapi_has_one :author
  getter id : Int32
  getter title : String
  getter status : String
  getter author : AuthorResource | JSONAPI::ResourceRef

  def initialize(@id : Int32, @title : String, @status : String, @author : AuthorResource | JSONAPI::ResourceRef)
  end
end

struct CreateArticleAttrs
  include JSON::Serializable
  getter title : String
  getter status : String = "draft"
end

ARTICLES_QUERY = JSONAPI::Docs::QueryPolicy.new(
  includes: ["author"],
  sorts: ["title"],
  filters: {"status" => "Filter by publication status"},
  fields: {"articles" => ["title", "status"], "people" => ["name"]},
  pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
  strict_params: true,
)

api_docs = JSONAPI::Docs.build(
  title: "Blog API",
  version: "1.0.0",
  servers: ["https://api.example.com"],
) do |doc|
  doc.resource AuthorResource
  doc.resource ArticleResource, description: "Editorial articles" do |r|
    r.attribute :status, enum: ["draft", "published"], example: "published"
  end

  doc.get "/api/articles",
    summary: "List articles",
    collection: ArticleResource,
    query: ARTICLES_QUERY,
    errors: [400, 406]

  doc.get "/api/articles/{id}",
    summary: "Fetch article",
    resource: ArticleResource,
    includes: ["author"],
    errors: [404]

  doc.post "/api/articles",
    summary: "Create article",
    request_resource: ArticleResource,
    request_attributes: CreateArticleAttrs,
    resource: ArticleResource,
    errors: [400, 415, 422]
end
```

### 2. Share `QueryPolicy` with Runtime Handlers

Use the exact same `QueryPolicy` instance to validate incoming `HTTP::Request` query parameters:

```crystal
query = ARTICLES_QUERY.validate!(JSONAPI.parse_query(context.request))
```

### 3. Serve Live via `HTTP::Server`

Mount `JSONAPI::Docs::Handler` **before** `JSONAPI::MediaTypeHandler` when sharing a prefix (such as `/api`) so browser `Accept: text/html` requests to `/api/docs` succeed before JSON:API `406` content negotiation runs:

```crystal
require "http/server"

server = HTTP::Server.new([
  JSONAPI::Docs::Handler.new(api_docs, spec_path: "/api/openapi.json", docs_path: "/api/docs"),
  JSONAPI::MediaTypeHandler.new(prefix: "/api"),
]) do |context|
  # Handle /api/articles, etc.
end
```

### 4. Export Static Files (`openapi.json` & `index.html`)

```crystal
api_docs.export("public/docs")
# Writes public/docs/openapi.json and public/docs/index.html

# Optional: a short note at the bottom of the HTML page
api_docs.export("public/docs", footer_note: "Unofficial docs, not affiliated with the API provider.")
```

### 5. Documenting Someone Else's API

```crystal
# From an existing OpenAPI / Swagger file
doc = JSONAPI::Docs::OpenAPILoader.from_json(File.read("openapi.json"))

# Only the operations tagged "Profiles" or "Lists", plus the schemas they reference
sliced = JSONAPI::Docs::OpenAPISlicer.slice(File.read("huge.json"), tags: ["Profiles", "Lists"], title_suffix: "Audience")
audience = JSONAPI::Docs::OpenAPILoader.from_json(sliced)

# By sampling a live JSON:API server (emails, phones, names, and people-type resources are redacted)
live = JSONAPI::Docs::Sampler.sample_url(
  title: "Kitsu",
  base_url: "https://kitsu.app/api/edge",
  endpoints: [JSONAPI::Docs::SampleEndpoint.new(path: "/anime", query: "page[limit]=3")],
)
```

### 6. Pairing with `@spbeck/fetch-jsonapi`

Because `jsonapi-docs` emits standard OpenAPI 3.1 (`application/vnd.api+json`), you can point tools like `openapi-typescript` or Zod codegen at `/openapi.json` to generate strict attribute interfaces and Standard Schema decoders directly compatible with [`@spbeck/fetch-jsonapi`](https://github.com/spcbeck/fetch-jsonapi):

```ts
const doc = await api.getOne("/articles/1", {
  query: { include: ["author"] },
  decode: ArticleAttributesSchema,
});
const article = hydrateOne(doc, { decoders: { people: PersonAttributesSchema } });
```

## Development & Testing

```sh
shards install
crystal spec --order=random
crystal tool format --check
ameba
crystal docs
```

## Contributing

Contributions and questions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and pull request guidelines, read our [Code of Conduct](CODE_OF_CONDUCT.md), or join [GitHub Discussions](https://github.com/spcbeck/jsonapi-docs/discussions).

## License

[MIT](LICENSE)
