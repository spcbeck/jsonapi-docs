require "file_utils"
require "json"
require "jsonapi"
require "./endpoint"
require "./html_renderer"
require "./introspection"
require "./query_policy"
require "./schema"
require "./type_schema"
require "./version"

module JSONAPI
  module Docs
    # Builds an OpenAPI 3.1 + HTML documentation specification from `JSONAPI::Resource`
    # types, `JSON::Serializable` request inputs, and `QueryPolicy` definitions.
    class Document
      HTTP_STATUS_DESCRIPTIONS = {
        200 => "OK",
        201 => "Created",
        202 => "Accepted",
        204 => "No Content",
        400 => "Bad Request — invalid query parameters or malformed JSON:API payload",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        406 => "Not Acceptable — Accept header rejects application/vnd.api+json",
        409 => "Conflict",
        410 => "Gone",
        412 => "Precondition Failed",
        415 => "Unsupported Media Type — Content-Type must be application/vnd.api+json",
        422 => "Unprocessable Entity — validation failed",
        429 => "Too Many Requests",
        500 => "Internal Server Error",
        501 => "Not Implemented",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        504 => "Gateway Timeout",
      }

      getter title : String
      getter version : String
      getter description : String?
      getter servers : Array(Server)
      getter tags : Array(Tag)
      getter contact : Contact?
      getter license : License?
      getter resources : Hash(String, ResourceSpec)
      getter operations : Array(OperationSpec)
      getter security_schemes : Hash(String, SecurityScheme)
      getter custom_schemas : Hash(String, Schema)
      getter input_schemas : Hash(String, Schema)
      property? include_base_schemas : Bool
      property? include_default_resource_envelopes : Bool
      property compliance : ComplianceInfo?

      def initialize(
        @title : String,
        @version : String = "1.0.0",
        @description : String? = nil,
        servers : Enumerable(String | Server) = [] of Server,
        @tags : Array(Tag) = [] of Tag,
        @contact : Contact? = nil,
        @license : License? = nil,
      )
        @servers = servers.map { |srv| srv.is_a?(Server) ? srv : Server.new(url: srv) }.to_a
        @resources = {} of String => ResourceSpec
        @operations = [] of OperationSpec
        @security_schemes = {} of String => SecurityScheme
        @custom_schemas = {} of String => Schema
        @input_schemas = {} of String => Schema
        @include_base_schemas = true
        @include_default_resource_envelopes = true
        @compliance = nil
      end

      def self.from_openapi_json(raw : String) : self
        OpenAPILoader.from_json(raw)
      end

      def self.from_openapi_file(path : String) : self
        OpenAPILoader.from_file(path)
      end

      def add_operation(op : OperationSpec) : OperationSpec
        @operations << op
        op
      end

      def add_resource(spec : ResourceSpec) : ResourceSpec
        @resources[spec.type_name] = spec
        spec
      end

      def server(url : String, description : String? = nil) : self
        @servers << Server.new(url: url, description: description)
        self
      end

      def tag(name : String, description : String? = nil) : self
        @tags << Tag.new(name: name, description: description)
        self
      end

      def security_scheme(name : String, scheme : SecurityScheme) : self
        @security_schemes[name] = scheme
        self
      end

      def schema(name : String, schema : Schema) : self
        @custom_schemas[name] = schema
        self
      end

      # Registers and customizes a `JSON::Serializable` input struct schema via DSL.
      def input(klass : T.class, & : InputSchemaBuilder ->) : Schema forall T
        schema = @input_schemas[T.name]? || TypeSchema.for_input(T)
        yield InputSchemaBuilder.new(schema)
        @input_schemas[T.name] = schema
        schema
      end

      # Registers a `JSON::Serializable` input struct schema without customization.
      def input(klass : T.class) : Schema forall T
        @input_schemas[T.name]? || (@input_schemas[T.name] = TypeSchema.for_input(T))
      end

      # Registers and introspects a `JSONAPI::Resource` class (with optional customization block).
      def resource(
        klass : T.class,
        type : String? = nil,
        schema_name : String? = nil,
        description : String? = nil,
        & : ResourceSpec ->
      ) : ResourceSpec forall T
        spec = register_resource(T, type: type, schema_name: schema_name, description: description)
        yield spec
        spec
      end

      # Registers and introspects a `JSONAPI::Resource` class without a customization block.
      def resource(
        klass : T.class,
        type : String? = nil,
        schema_name : String? = nil,
        description : String? = nil,
      ) : ResourceSpec forall T
        register_resource(T, type: type, schema_name: schema_name, description: description)
      end

      {% for http_method in %w[get post patch put delete] %}
        # Registers a `{{ http_method.upcase.id }}` operation in the OpenAPI document.
        def {{ http_method.id }}(
          path : String,
          summary : String? = nil,
          description : String? = nil,
          operation_id : String? = nil,
          tags : Enumerable(String) = [] of String,
          resource : R.class = Nil,
          collection : C.class = Nil,
          linkage : L.class = Nil,
          many : Bool = false,
          meta_only : Schema? = nil,
          response_meta = Nil,
          require_meta : Bool = false,
          request_attributes = Nil,
          require_attributes : Bool? = nil,
          request_resource : RR.class = Nil,
          request_type : String? = nil,
          request_relationships : (Hash(String, RelationshipSpec) | NamedTuple)? = nil,
          require_id : Bool? = nil,
          query : QueryPolicy? = nil,
          includes : Enumerable(String)? = nil,
          sorts : Enumerable(String)? = nil,
          filters : FilterInput? = nil,
          fields = nil,
          pagination : PaginationStyle = PaginationStyle::None,
          default_page_size : Int32? = nil,
          max_page_size : Int32? = nil,
          parameters : Enumerable(ParameterSpec) = [] of ParameterSpec,
          status : Int32? = nil,
          errors : Enumerable(Int32) = [] of Int32,
          response_headers = nil,
          headers_by_status = nil,
          security : Enumerable(String) = [] of String,
          deprecated : Bool = false,
        ) : OperationSpec forall R, C, L, RR
          effective_query = build_effective_query(
            query,
            includes,
            sorts,
            filters,
            fields,
            pagination,
            default_page_size,
            max_page_size,
          )
          all_params = combine_parameters(effective_query, parameters)
          request_body = build_request_body(
            {{ http_method }},
            request_attributes: request_attributes,
            require_attributes: require_attributes,
            request_resource: request_resource,
            request_type: request_type,
            request_relationships: request_relationships,
            linkage: linkage,
            many: many,
            require_id: require_id,
          )
          responses = build_responses(
            {{ http_method }},
            status: status,
            resource: resource,
            collection: collection,
            linkage: linkage,
            many: many,
            meta_only: meta_only,
            response_meta: resolve_meta_schema(response_meta),
            require_meta: require_meta,
            query: effective_query,
            errors: errors,
            response_headers: normalize_header_map(response_headers),
            headers_by_status: normalize_status_headers(headers_by_status),
          )

          op = OperationSpec.new(
            method: {{ http_method }},
            path: path,
            summary: summary,
            description: description,
            operation_id: operation_id,
            tags: tags.to_a,
            parameters: all_params,
            request_body: request_body,
            responses: responses,
            security: security.to_a,
            deprecated: deprecated,
          )
          @operations << op
          op
        end
      {% end %}

      # Serializes the full OpenAPI 3.1 specification as a JSON string.
      def to_openapi_json(pretty : Bool = false) : String
        raw = String.build do |io|
          JSON.build(io) { |json| write_openapi(json) }
        end
        pretty ? JSON.parse(raw).to_pretty_json : raw
      end

      # :ditto:
      def to_json(pretty : Bool = false) : String
        to_openapi_json(pretty: pretty)
      end

      # Writes the OpenAPI 3.1 JSON specification to `path`, creating parent directories.
      def write_openapi(path : String, pretty : Bool = true) : Nil
        ensure_parent_dir(path)
        File.write(path, to_openapi_json(pretty: pretty) + "\n")
      end

      # Renders the self-contained, zero-network HTML reference page for this document.
      def to_html(
        spec_url : String? = nil,
        csp_nonce : String? = nil,
        catalog : Array(CatalogEntry) = [] of CatalogEntry,
        footer_note : String? = nil,
      ) : String
        HTMLRenderer.new(
          self, spec_url: spec_url, csp_nonce: csp_nonce, catalog: catalog, footer_note: footer_note).render
      end

      # Writes the self-contained HTML documentation page to `path`, creating parent directories.
      def write_html(
        path : String,
        spec_url : String? = nil,
        csp_nonce : String? = nil,
        catalog : Array(CatalogEntry) = [] of CatalogEntry,
        footer_note : String? = nil,
      ) : Nil
        ensure_parent_dir(path)
        File.write(path, to_html(spec_url: spec_url, csp_nonce: csp_nonce, catalog: catalog, footer_note: footer_note))
      end

      # Exports both `openapi.json` and `index.html` into `dir`.
      def export(
        dir : String,
        openapi_filename : String = "openapi.json",
        html_filename : String = "index.html",
        pretty : Bool = true,
        catalog : Array(CatalogEntry) = [] of CatalogEntry,
        footer_note : String? = nil,
      ) : Nil
        FileUtils.mkdir_p(dir)
        write_openapi(File.join(dir, openapi_filename), pretty: pretty)
        write_html(File.join(dir, html_filename), spec_url: openapi_filename, catalog: catalog, footer_note: footer_note)
      end

      # Builds the full map of OpenAPI component schemas (JSON:API base + resources + custom).
      def component_schemas : Hash(String, Schema)
        schemas = @include_base_schemas ? build_base_schemas : {} of String => Schema
        if @include_default_resource_envelopes
          @resources.each_value do |spec|
            append_resource_schemas(schemas, spec)
          end
        end
        @custom_schemas.each do |name, custom_schema|
          schemas[name] = custom_schema
        end
        schemas
      end

      private def register_resource(
        klass : T.class,
        type : String?,
        schema_name : String?,
        description : String?,
      ) : ResourceSpec forall T
        extracted = Introspection.extract_resource(
          T,
          type: type,
          schema_name: schema_name,
          description: description,
        )
        if existing = @resources[extracted.type_name]?
          existing.description = description if description
          return existing
        end
        @resources[extracted.type_name] = extracted
        extracted
      end

      private def ensure_resource(klass : T.class) : ResourceSpec forall T
        type_name = Introspection.extract_type_name(T)
        @resources[type_name]? || register_resource(T, type: nil, schema_name: nil, description: nil)
      end

      private def build_effective_query(
        query : QueryPolicy?,
        includes : Enumerable(String)?,
        sorts : Enumerable(String)?,
        filters : FilterInput?,
        fields,
        pagination : PaginationStyle,
        default_page_size : Int32?,
        max_page_size : Int32?,
      ) : QueryPolicy?
        return query if query
        return unless inline_query?(includes, sorts, filters, fields, pagination, default_page_size, max_page_size)

        QueryPolicy.new(
          includes: includes || [] of String,
          sorts: sorts || [] of String,
          filters: filters || [] of FilterSpec,
          fields: fields ? QueryPolicy.normalize_fields(fields) : ({} of String => Array(String)),
          pagination: pagination,
          default_page_size: default_page_size,
          max_page_size: max_page_size,
        )
      end

      private def inline_query?(
        includes : Enumerable(String)?,
        sorts : Enumerable(String)?,
        filters : FilterInput?,
        fields,
        pagination : PaginationStyle,
        default_page_size : Int32?,
        max_page_size : Int32?,
      ) : Bool
        !(includes.nil? && sorts.nil? && filters.nil? && fields.nil? &&
          pagination == PaginationStyle::None && default_page_size.nil? && max_page_size.nil?)
      end

      private def combine_parameters(
        query : QueryPolicy?,
        explicit : Enumerable(ParameterSpec),
      ) : Array(ParameterSpec)
        combined = [] of ParameterSpec
        combined.concat(query.to_parameters) if query
        combined.concat(explicit)
        combined
      end

      private def resolve_request_attributes_schema(value : Nil) : Schema?
        nil
      end

      private def resolve_request_attributes_schema(value : Schema) : Schema?
        value
      end

      private def resolve_request_attributes_schema(value : A.class) : Schema? forall A
        {% if A == Nil %}
          nil
        {% else %}
          @input_schemas[A.name]? || TypeSchema.for_input(A)
        {% end %}
      end

      private def resolve_meta_schema(value : Nil) : Schema?
        nil
      end

      private def resolve_meta_schema(value : Schema) : Schema?
        value
      end

      private def resolve_meta_schema(value : M.class) : Schema? forall M
        {% if M == Nil %}
          nil
        {% else %}
          TypeSchema.for(M)
        {% end %}
      end

      private def normalize_header_map(raw : Nil) : Hash(String, HeaderSpec)
        {} of String => HeaderSpec
      end

      private def normalize_header_map(raw : Hash) : Hash(String, HeaderSpec)
        result = {} of String => HeaderSpec
        raw.each do |name, value|
          result[name.to_s] = value.is_a?(HeaderSpec) ? value : HeaderSpec.new(description: value.to_s)
        end
        result
      end

      private def normalize_status_headers(raw : Nil) : Hash(Int32, Hash(String, HeaderSpec))
        {} of Int32 => Hash(String, HeaderSpec)
      end

      private def normalize_status_headers(raw : Hash) : Hash(Int32, Hash(String, HeaderSpec))
        result = {} of Int32 => Hash(String, HeaderSpec)
        raw.each do |code, headers|
          result[code.to_i32] = normalize_header_map(headers)
        end
        result
      end

      private def build_request_body(
        method : String,
        request_attributes,
        require_attributes : Bool?,
        request_resource : RR.class,
        request_type : String?,
        request_relationships : (Hash(String, RelationshipSpec) | NamedTuple)?,
        linkage : L.class,
        many : Bool,
        require_id : Bool?,
      ) : RequestBodySpec? forall RR, L
        if (method == "post" || method == "patch" || method == "put" || method == "delete") && linkage != Nil
          target_spec = ensure_resource(linkage)
          return RequestBodySpec.new(
            schema: build_linkage_document_schema(target_spec, many: many),
            description: "JSON:API relationship linkage payload.",
          )
        end

        attrs_schema = resolve_request_attributes_schema(request_attributes)
        return if attrs_schema.nil? && request_resource == Nil && request_type.nil?

        resolved_type = resolve_request_type(request_resource, request_type)
        needs_id = require_id.nil? ? (method == "patch" || method == "put") : require_id
        data_schema = build_request_data_schema(
          resolved_type: resolved_type,
          require_id: needs_id,
          attrs_schema: attrs_schema,
          require_attributes: require_attributes,
          request_resource: request_resource,
          request_relationships: request_relationships,
        )

        envelope = Schema.object(
          properties: {"data" => data_schema},
          required: ["data"],
        )
        RequestBodySpec.new(schema: envelope)
      end

      private def resolve_request_type(
        request_resource : RR.class,
        request_type : String?,
      ) : String forall RR
        return request_type if request_type
        return ensure_resource(request_resource).type_name if request_resource != Nil
        raise ArgumentError.new("request_resource or request_type is required when request_attributes is given")
      end

      private def build_request_data_schema(
        resolved_type : String,
        require_id : Bool,
        attrs_schema : Schema?,
        require_attributes : Bool?,
        request_resource : RR.class,
        request_relationships : (Hash(String, RelationshipSpec) | NamedTuple)?,
      ) : Schema forall RR
        props = {"type" => Schema.const_string(resolved_type)}
        required = ["type"]

        if require_id
          props["id"] = Schema.string
          required << "id"
        end

        if attrs_schema
          props["attributes"] = attrs_schema
          attrs_required = require_attributes.nil? ? (attrs_schema.required.try(&.empty?) == false) : require_attributes
          required << "attributes" if attrs_required
        end

        rels_schema = build_request_relationships_schema(request_resource, request_relationships)
        props["relationships"] = rels_schema if rels_schema

        Schema.object(properties: props, required: required)
      end

      private def build_request_relationships_schema(
        request_resource : RR.class,
        explicit : (Hash(String, RelationshipSpec) | NamedTuple)?,
      ) : Schema? forall RR
        rel_props = {} of String => Schema

        if explicit
          case explicit
          when Hash(String, RelationshipSpec)
            explicit.each { |k, spec| rel_props[k] = relationship_linkage_schema(spec) }
          else
            explicit.each do |k, v|
              spec = v.is_a?(RelationshipSpec) ? v : build_named_rel_spec(k.to_s, v)
              rel_props[k.to_s] = relationship_linkage_schema(spec)
            end
          end
        elsif request_resource != Nil
          res_spec = ensure_resource(request_resource)
          res_spec.relationships.each do |k, spec|
            rel_props[k] = relationship_linkage_schema(spec)
          end
        end

        return if rel_props.empty?
        Schema.object(properties: rel_props)
      end

      private def build_named_rel_spec(key : String, target : T.class) : RelationshipSpec forall T
        target_type = ensure_resource(T).type_name
        RelationshipSpec.new(key: key, cardinality: :one, target_types: [target_type])
      end

      private def build_responses(
        method : String,
        status : Int32?,
        resource : R.class,
        collection : C.class,
        linkage : L.class,
        many : Bool,
        meta_only : Schema?,
        response_meta : Schema?,
        require_meta : Bool,
        query : QueryPolicy?,
        errors : Enumerable(Int32),
        response_headers : Hash(String, HeaderSpec),
        headers_by_status : Hash(Int32, Hash(String, HeaderSpec)),
      ) : Array(ResponseSpec) forall R, C, L
        responses = [] of ResponseSpec
        success_status = status || default_success_status(method, resource, collection, linkage, meta_only)
        success_schema = build_success_schema(
          resource,
          collection,
          linkage,
          many,
          meta_only,
          response_meta,
          require_meta,
          query,
        )
        success_headers = response_headers.dup
        if extra = headers_by_status[success_status]?
          success_headers.merge!(extra)
        end

        responses << ResponseSpec.new(
          status: success_status,
          description: HTTP_STATUS_DESCRIPTIONS[success_status]? || "Success",
          schema: success_status == 204 ? nil : success_schema,
          headers: success_headers,
        )

        errors.each do |code|
          next if code == success_status
          responses << ResponseSpec.new(
            status: code,
            description: HTTP_STATUS_DESCRIPTIONS[code]? || "Error response",
            schema: Schema.component_ref("ErrorDocument"),
            headers: headers_by_status[code]? || ({} of String => HeaderSpec),
          )
        end

        responses
      end

      private def default_success_status(
        method : String,
        resource : R.class,
        collection : C.class,
        linkage : L.class,
        meta_only : Schema?,
      ) : Int32 forall R, C, L
        return 201 if method == "post" && (resource != Nil || collection != Nil)
        if method == "delete" && resource == Nil && collection == Nil && linkage == Nil && meta_only.nil?
          return 204
        end
        200
      end

      private def build_success_schema(
        resource : R.class,
        collection : C.class,
        linkage : L.class,
        many : Bool,
        meta_only : Schema?,
        response_meta : Schema?,
        require_meta : Bool,
        query : QueryPolicy?,
      ) : Schema? forall R, C, L
        if collection != Nil
          spec = ensure_resource(collection)
          return build_collection_document_schema(spec, query, response_meta, require_meta)
        elsif resource != Nil
          spec = ensure_resource(resource)
          return build_single_document_schema(spec, query, response_meta, require_meta)
        elsif linkage != Nil
          spec = ensure_resource(linkage)
          return build_linkage_document_schema(spec, many: many, response_meta: response_meta, require_meta: require_meta)
        elsif meta_only
          return Schema.object(
            properties: {
              "jsonapi" => Schema.component_ref("JsonApiObject"),
              "meta"    => meta_only,
              "links"   => Schema.component_ref("Links"),
            },
            required: ["meta"],
          )
        end
        nil
      end

      private def build_single_document_schema(
        spec : ResourceSpec,
        query : QueryPolicy?,
        response_meta : Schema? = nil,
        require_meta : Bool = false,
      ) : Schema
        included = build_included_schema(spec, query)
        if included.nil? && response_meta.nil? && !require_meta
          return Schema.component_ref("#{spec.schema_prefix}Document")
        end

        props = {
          "jsonapi" => Schema.component_ref("JsonApiObject"),
          "data"    => Schema.component_ref("#{spec.schema_prefix}Resource").nullable,
        }
        props["included"] = included if included
        props["links"] = Schema.component_ref("Links")
        props["meta"] = response_meta || Schema.object(additional_properties: true)

        required = ["data"]
        required << "meta" if require_meta

        Schema.object(properties: props, required: required)
      end

      private def build_collection_document_schema(
        spec : ResourceSpec,
        query : QueryPolicy?,
        response_meta : Schema? = nil,
        require_meta : Bool = false,
      ) : Schema
        included = build_included_schema(spec, query)
        paginated = query.try(&.paginated?) || false
        if included.nil? && !paginated && response_meta.nil? && !require_meta
          return Schema.component_ref("#{spec.schema_prefix}CollectionDocument")
        end

        props = {
          "jsonapi" => Schema.component_ref("JsonApiObject"),
          "data"    => Schema.array(items: Schema.component_ref("#{spec.schema_prefix}Resource")),
        }
        props["included"] = included if included
        props["links"] = Schema.component_ref(paginated ? "PaginationLinks" : "Links")
        props["meta"] = response_meta || Schema.object(additional_properties: true)

        required = ["data"]
        required << "meta" if require_meta

        Schema.object(properties: props, required: required)
      end

      private def build_linkage_document_schema(
        spec : ResourceSpec,
        many : Bool,
        response_meta : Schema? = nil,
        require_meta : Bool = false,
      ) : Schema
        identifier = Schema.object(
          properties: {
            "type" => Schema.const_string(spec.type_name),
            "id"   => Schema.string,
          },
          required: ["type", "id"],
        )
        data_schema = many ? Schema.array(items: identifier) : identifier.nullable
        required = ["data"]
        required << "meta" if require_meta

        Schema.object(
          properties: {
            "jsonapi" => Schema.component_ref("JsonApiObject"),
            "data"    => data_schema,
            "links"   => Schema.component_ref("Links"),
            "meta"    => response_meta || Schema.object(additional_properties: true),
          },
          required: required,
        )
      end

      private def build_included_schema(root : ResourceSpec, query : QueryPolicy?) : Schema?
        return unless query
        return if query.includes.empty?

        target_types = resolve_include_target_types(root, query.includes)
        return if target_types.empty?

        item_refs = target_types.compact_map do |type_name|
          target_spec = @resources[type_name]?
          target_spec ? Schema.component_ref("#{target_spec.schema_prefix}Resource") : nil
        end
        return if item_refs.empty?

        item_schema = item_refs.size == 1 ? item_refs.first : Schema.one_of(item_refs)
        Schema.array(items: item_schema)
      end

      private def resolve_include_target_types(root : ResourceSpec, paths : Array(String)) : Array(String)
        collected = [] of String
        paths.each do |path|
          walk_include_path(root, path.split('.'), collected)
        end
        collected.uniq
      end

      private def walk_include_path(
        current : ResourceSpec,
        segments : Array(String),
        collected : Array(String),
      ) : Nil
        return if segments.empty?
        rel = current.relationships[segments.first]?
        return unless rel

        rest = segments[1..]
        rel.target_types.each do |target_type|
          collected << target_type
          if !rest.empty? && (next_spec = @resources[target_type]?)
            walk_include_path(next_spec, rest, collected)
          end
        end
      end

      private def write_openapi(json : JSON::Builder) : Nil
        json.object do
          json.field("openapi", OPENAPI_VERSION)
          write_info(json)
          write_servers(json)
          write_tags(json)
          write_paths(json)
          write_components(json)
        end
      end

      private def write_info(json : JSON::Builder) : Nil
        json.field("info") do
          json.object do
            json.field("title", @title)
            json.field("version", @version)
            json.field("description", @description) if @description
            if c = @contact
              json.field("contact") { c.to_json(json) }
            end
            if lic = @license
              json.field("license") { lic.to_json(json) }
            end
          end
        end
      end

      private def write_servers(json : JSON::Builder) : Nil
        return if @servers.empty?

        json.field("servers") do
          json.array { @servers.each(&.to_json(json)) }
        end
      end

      private def write_tags(json : JSON::Builder) : Nil
        return if @tags.empty?

        json.field("tags") do
          json.array { @tags.each(&.to_json(json)) }
        end
      end

      private def write_paths(json : JSON::Builder) : Nil
        grouped = {} of String => Array(OperationSpec)
        @operations.each do |op|
          (grouped[op.path] ||= [] of OperationSpec) << op
        end

        json.field("paths") do
          json.object do
            grouped.each do |path, ops|
              json.field(path) do
                json.object do
                  ops.each do |op|
                    json.field(op.method) { op.to_json(json) }
                  end
                end
              end
            end
          end
        end
      end

      private def write_components(json : JSON::Builder) : Nil
        schemas = component_schemas
        json.field("components") do
          json.object do
            json.field("schemas") do
              json.object do
                schemas.each do |name, schema|
                  json.field(name) { schema.to_json(json) }
                end
              end
            end
            unless @security_schemes.empty?
              json.field("securitySchemes") do
                json.object do
                  @security_schemes.each do |name, scheme|
                    json.field(name) { scheme.to_json(json) }
                  end
                end
              end
            end
          end
        end
      end

      private def build_base_schemas : Hash(String, Schema)
        schemas = {} of String => Schema
        schemas["JsonApiObject"] = Schema.object(
          properties: {
            "version" => Schema.string(example: JSON::Any.new("1.1")),
            "ext"     => Schema.array(items: Schema.string(format: "uri")),
            "profile" => Schema.array(items: Schema.string(format: "uri")),
            "meta"    => Schema.object(additional_properties: true),
          },
        )
        schemas["LinkObject"] = Schema.object(
          properties: {
            "href"        => Schema.string(format: "uri-reference"),
            "rel"         => Schema.string,
            "describedby" => Schema.component_ref("Link"),
            "title"       => Schema.string,
            "type"        => Schema.string,
            "hreflang"    => Schema.any_of([Schema.string, Schema.array(items: Schema.string)]),
            "meta"        => Schema.object(additional_properties: true),
          },
          required: ["href"],
        )
        schemas["Link"] = Schema.any_of([
          Schema.string(format: "uri-reference"),
          Schema.component_ref("LinkObject"),
          Schema.null,
        ])
        schemas["Links"] = Schema.object(additional_properties: Schema.component_ref("Link"))
        schemas["PaginationLinks"] = Schema.object(
          properties: {
            "self"  => Schema.component_ref("Link"),
            "first" => Schema.component_ref("Link"),
            "prev"  => Schema.component_ref("Link"),
            "next"  => Schema.component_ref("Link"),
            "last"  => Schema.component_ref("Link"),
          },
          additional_properties: Schema.component_ref("Link"),
        )
        schemas["ResourceIdentifier"] = Schema.object(
          properties: {
            "type" => Schema.string,
            "id"   => Schema.string,
            "lid"  => Schema.string,
            "meta" => Schema.object(additional_properties: true),
          },
          required: ["type"],
        )
        schemas["ErrorSource"] = Schema.object(
          properties: {
            "pointer"   => Schema.string,
            "parameter" => Schema.string,
            "header"    => Schema.string,
          },
        )
        schemas["ErrorObject"] = Schema.object(
          properties: {
            "id"     => Schema.string,
            "status" => Schema.string,
            "code"   => Schema.string,
            "title"  => Schema.string,
            "detail" => Schema.string,
            "source" => Schema.component_ref("ErrorSource"),
            "links"  => Schema.component_ref("Links"),
            "meta"   => Schema.object(additional_properties: true),
          },
        )
        schemas["ErrorDocument"] = Schema.object(
          properties: {
            "jsonapi" => Schema.component_ref("JsonApiObject"),
            "errors"  => Schema.array(items: Schema.component_ref("ErrorObject")),
            "links"   => Schema.component_ref("Links"),
            "meta"    => Schema.object(additional_properties: true),
          },
          required: ["errors"],
        )
        schemas
      end

      private def append_resource_schemas(schemas : Hash(String, Schema), spec : ResourceSpec) : Nil
        prefix = spec.schema_prefix
        resource_props = {
          "type" => Schema.const_string(spec.type_name),
          "id"   => Schema.string,
        }
        resource_props["lid"] = Schema.string if spec.supports_lid?

        unless spec.attributes.empty?
          attr_props = {} of String => Schema
          spec.attributes.each { |key, attr| attr_props[key] = attr.schema }
          schemas["#{prefix}Attributes"] = Schema.object(properties: attr_props)
          resource_props["attributes"] = Schema.component_ref("#{prefix}Attributes")
        end

        unless spec.relationships.empty?
          rel_props = {} of String => Schema
          spec.relationships.each { |key, rel| rel_props[key] = relationship_linkage_schema(rel) }
          schemas["#{prefix}Relationships"] = Schema.object(properties: rel_props)
          resource_props["relationships"] = Schema.component_ref("#{prefix}Relationships")
        end

        resource_props["links"] = Schema.component_ref("Links")
        resource_props["meta"] = Schema.object(additional_properties: true)

        schemas["#{prefix}Resource"] = Schema.object(
          properties: resource_props,
          required: ["type", "id"],
          description: spec.description,
        )
        schemas["#{prefix}Document"] = Schema.object(
          properties: {
            "jsonapi" => Schema.component_ref("JsonApiObject"),
            "data"    => Schema.component_ref("#{prefix}Resource").nullable,
            "links"   => Schema.component_ref("Links"),
            "meta"    => Schema.object(additional_properties: true),
          },
          required: ["data"],
        )
        schemas["#{prefix}CollectionDocument"] = Schema.object(
          properties: {
            "jsonapi" => Schema.component_ref("JsonApiObject"),
            "data"    => Schema.array(items: Schema.component_ref("#{prefix}Resource")),
            "links"   => Schema.component_ref("Links"),
            "meta"    => Schema.object(additional_properties: true),
          },
          required: ["data"],
        )
      end

      private def relationship_linkage_schema(rel : RelationshipSpec) : Schema
        identifier = build_identifier_schema(rel.target_types)
        data_schema = if rel.to_many?
                        Schema.array(items: identifier)
                      elsif rel.nullable?
                        identifier.nullable
                      else
                        identifier
                      end

        props = {"data" => data_schema}
        props["links"] = Schema.component_ref("Links") if rel.include_links?
        props["meta"] = Schema.object(additional_properties: true)
        Schema.object(properties: props, description: rel.description)
      end

      private def build_identifier_schema(target_types : Array(String)) : Schema
        return Schema.component_ref("ResourceIdentifier") if target_types.empty?

        variants = target_types.map do |target_type|
          Schema.object(
            properties: {
              "type" => Schema.const_string(target_type),
              "id"   => Schema.string,
            },
            required: ["type", "id"],
          )
        end
        variants.size == 1 ? variants.first : Schema.one_of(variants)
      end

      private def ensure_parent_dir(path : String) : Nil
        dir = File.dirname(path)
        FileUtils.mkdir_p(dir) unless dir == "." || dir.empty?
      end
    end
  end
end
