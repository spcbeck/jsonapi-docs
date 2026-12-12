require "./jsonapi_docs/version"
require "./jsonapi_docs/schema"
require "./jsonapi_docs/type_schema"
require "./jsonapi_docs/introspection"
require "./jsonapi_docs/endpoint"
require "./jsonapi_docs/query_policy"
require "./jsonapi_docs/compliance"
require "./jsonapi_docs/example_generator"
require "./jsonapi_docs/html_renderer"
require "./jsonapi_docs/document"
require "./jsonapi_docs/openapi_loader"
require "./jsonapi_docs/openapi_slicer"
require "./jsonapi_docs/sampler"
require "./jsonapi_docs/handler"

module JSONAPI
  # OpenAPI 3.1 generator, self-contained HTML documentation renderer, and `HTTP::Handler`
  # companion shard for [`jsonapi-crystal`](https://github.com/spcbeck/jsonapi-crystal).
  module Docs
    # Builds a `JSONAPI::Docs::Document` using a declarative DSL block.
    def self.build(
      title : String,
      version : String = "1.0.0",
      description : String? = nil,
      servers : Enumerable(String | Server) = [] of Server,
      tags : Array(Tag) = [] of Tag,
      contact : Contact? = nil,
      license : License? = nil,
      & : Document ->
    ) : Document
      doc = Document.new(
        title: title,
        version: version,
        description: description,
        servers: servers,
        tags: tags,
        contact: contact,
        license: license,
      )
      yield doc
      doc
    end
  end
end
