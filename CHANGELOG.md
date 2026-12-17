# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.3.1] - 2026-12-16

### Fixed
- Widened the `jsonapi` shard dependency constraint from `~> 0.3.0` to `>= 0.3.0, < 1.0.0` so `jsonapi-docs` resolves cleanly alongside `jsonapi-crystal` `0.4.x` and `0.5.x`.

## [0.3.0] - 2026-12-16

### Changed
- **Breaking:** `QueryPolicy#validate!` no longer converts empty `includes`, `sorts`, `filters`, or `fields` allowlists to `nil` (disallowed parameters are now rejected) and now validates `page[...]` parameters against `PaginationStyle` and `max_page_size`.

### Added
- `default_page_size` and `max_page_size` options on `QueryPolicy` (and inline `Document` endpoint helpers), enforced at runtime and emitted as `default`, `maximum`, and `example` in OpenAPI.
- Resource-derived sparse fieldsets via `Introspection.extract_field_names`, `QueryPolicy.fields_for`, and passing resource classes (single class, tuple, or array) directly to `fields:`.
- `@[JSONAPI::Docs::Field(...)]` struct annotations, `InputSchemaBuilder` (`TypeSchema.for` / `TypeSchema.for_input` blocks and `Document#input`), `Schema` support on `request_attributes:`, and `require_attributes:` on endpoint helpers.
- Typed top-level `response_meta:` (accepting a `Schema` or `JSON::Serializable` class) and `require_meta:` on single, collection, and linkage endpoints.
- `HeaderSpec` and `ResponseSpec#headers` with `response_headers:` and `headers_by_status:` on `Document` endpoint helpers, plus round-tripping in `OpenAPILoader` and header tables in `HTMLRenderer`.
- Mixed `Hash(String, String | FilterSpec)` support for `filters:` (inheriting the hash key when `FilterSpec#name` is omitted).
- Additional `HTTP_STATUS_DESCRIPTIONS` entries (`405`, `410`, `412`, `501`, `502`, `503`, `504`).
- `ETag` and `If-None-Match` (`304 Not Modified`) handling for static cached HTML on `/docs` in `JSONAPI::Docs::Handler` (skipped when using a dynamic `csp_nonce` proc).

## [0.2.0] - 2026-12-13

### Added
- Optional `subtitle_tooltip` field on `CatalogEntry` to render hover tooltips and subtle dotted underlines on catalog sidebar source badges.

## [0.1.0] - 2026-12-11

### Added
- Compile-time OpenAPI 3.1 (JSON Schema 2020-12) type and `JSONAPI::Resource` introspection (`TypeSchema`, `Introspection`, `ResourceSpec`).
- Shared `QueryPolicy` bridging OpenAPI query parameter generation and `JSONAPI::QueryParams#validate!`.
- Framework-agnostic `JSONAPI::Docs.build` DSL for endpoints, JSON:API envelopes, compound `included` resolution, relationship linkage, meta-only responses, and error documents.
- Self-contained, zero-CDN, zero-JS HTML documentation renderer (`HTMLRenderer`) with optional CSP nonce support.
- `JSONAPI::Docs::Handler` (`HTTP::Handler`) with pre-rendered `openapi.json`, `ETag` / `304 Not Modified`, `HEAD` support, and HTML docs serving.
- Static file export helpers (`write_openapi`, `write_html`, `export`), with an optional `footer_note`.
- `OpenAPILoader` for OpenAPI 3.1, OpenAPI 3.0, and Swagger 2.0 JSON, including reusable parameter and response `$ref`s.
- `Sampler` for inferring docs from live JSON:API responses, with custom `Accept` and extra headers. Personal data in sampled examples is redacted by default (`redact_personal_data: false` turns it off).
- `OpenAPISlicer` for cutting large specs down to a set of tags while pruning unreferenced components.
- `ComplianceAuditor` with `Strict`, `MinorQuirk`, and `Partial` levels, shown in the HTML hero and catalog.
- Categorized catalog sidebar (`CatalogEntry`) for linking several generated doc pages together.
- Synthesized example payloads, clickable `$ref` links, and a component schemas section in the HTML renderer.
