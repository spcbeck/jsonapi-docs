# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
