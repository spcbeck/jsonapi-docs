require "http/client"
require "json"
require "jsonapi"
require "uri"
require "./document"
require "./endpoint"
require "./introspection"
require "./query_policy"
require "./schema"

module JSONAPI
  module Docs
    # Describes an endpoint to sample when inferring documentation from a live JSON:API server.
    record SampleEndpoint,
      path : String,
      summary : String? = nil,
      tag : String? = nil,
      query : String? = nil,
      detail_path : String? = nil,
      description : String? = nil

    # Infers OpenAPI 3.1 + `ResourceSpec` documentation by sampling JSON:API responses
    # from live servers or recorded JSON:API payloads.
    module Sampler
      ISO_DATE_TIME_PATTERN = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/
      UUID_PATTERN          = /\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/
      URI_PATTERN           = /\Ahttps?:\/\/\S+\z/
      EMAIL_PATTERN         = /[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/
      PHONE_PATTERN         = /\+?\(?\d{3}\)?[\s.\-]\d{3}[\s.\-]\d{4}/
      REDACTED              = "[redacted]"

      # Attribute keys (normalized to lowercase alphanumerics) whose sampled values are always redacted.
      PERSONAL_KEYS = Set{
        "streetaddress", "postalcode", "zipcode", "zip", "ipaddress", "ssn", "dob",
        "nickname", "bio", "biography", "signature", "middlename",
      }
      # Substrings of normalized attribute keys whose sampled values are always redacted.
      PERSONAL_KEY_FRAGMENTS = %w[
        email phone telephone mobile fax firstname lastname fullname givenname familyname
        displayname username avatar birth street addressline
      ]
      # Substrings of resource type names treated as describing people; all their string samples are redacted.
      PERSONAL_TYPE_FRAGMENTS = %w[
        person people user member contributor author staff comment employee customer
      ]

      # Fetches each configured endpoint over HTTP and builds a `Document` from the sampled payloads.
      def self.sample_url(
        title : String,
        base_url : String,
        endpoints : Array(SampleEndpoint),
        version : String = "1.0",
        description : String? = nil,
        timeout : Time::Span = 10.seconds,
        accept : String = "#{JSONAPI::MEDIA_TYPE}, application/json",
        extra_headers : HTTP::Headers? = nil,
        redact_personal_data : Bool = true,
      ) : Document
        normalized_base = base_url.rstrip('/')
        observed_ct : String? = nil
        samples = endpoints.map do |endpoint|
          target_url = build_sample_url(normalized_base, endpoint)
          ct, body = fetch_json(target_url, timeout, accept, extra_headers)
          observed_ct ||= ct
          {endpoint, body}
        end
        doc = from_responses(
          title, normalized_base, samples,
          version: version, description: description, redact_personal_data: redact_personal_data,
        )
        queries = endpoints.compact_map(&.query)
        doc.compliance = ComplianceAuditor.audit(
          content_type: observed_ct,
          raw_bodies: samples.map(&.[1]),
          queries: queries,
          rejected_jsonapi_accept: !accept.includes?(JSONAPI::MEDIA_TYPE),
        )
        doc
      end

      # Builds a `Document` from pre-fetched `{SampleEndpoint, raw_json}` pairs (offline-testable).
      #
      # When *redact_personal_data* is true (the default), sampled example values that look like
      # personal data (emails, phone numbers, names, addresses, and any string on person-like
      # resource types such as `users` or `comments`) are replaced with `"[redacted]"`.
      def self.from_responses(
        title : String,
        base_url : String,
        samples : Array({SampleEndpoint, String}),
        version : String = "1.0",
        description : String? = nil,
        redact_personal_data : Bool = true,
      ) : Document
        doc = Document.new(
          title: title,
          version: version,
          description: description,
          servers: [base_url.rstrip('/')],
        )

        resources = {} of String => ResourceSpec
        parsed_samples = samples.map { |endpoint, raw| {endpoint, JSON.parse(raw)} }

        parsed_samples.each do |_, payload|
          collect_resources_from_payload(payload, resources, redact_personal_data)
        end
        resources.each_value { |spec| doc.add_resource(spec) }

        parsed_samples.each do |endpoint, payload|
          register_sampled_operations(doc, endpoint, payload, resources)
        end

        doc
      end

      private def self.build_sample_url(base_url : String, endpoint : SampleEndpoint) : String
        path = endpoint.path.starts_with?('/') ? endpoint.path : "/#{endpoint.path}"
        if q = endpoint.query
          q.empty? ? "#{base_url}#{path}" : "#{base_url}#{path}?#{q}"
        else
          "#{base_url}#{path}"
        end
      end

      private def self.fetch_json(
        url : String,
        timeout : Time::Span,
        accept : String = "#{JSONAPI::MEDIA_TYPE}, application/json",
        extra_headers : HTTP::Headers? = nil,
        redirects_left : Int32 = 3,
      ) : {String?, String}
        uri = URI.parse(url)
        client = HTTP::Client.new(uri)
        client.connect_timeout = timeout
        client.read_timeout = timeout
        headers = HTTP::Headers{
          "Accept"     => accept,
          "User-Agent" => "jsonapi-docs/#{VERSION}",
        }
        extra_headers.try(&.each { |key, values| headers[key] = values.first })
        response = client.get(uri.request_target, headers: headers)
        client.close

        if (300..399).includes?(response.status_code) && redirects_left > 0
          if location = response.headers["Location"]?
            next_uri = uri.resolve(location)
            return fetch_json(next_uri.to_s, timeout, accept, extra_headers, redirects_left - 1)
          end
        end

        unless response.success?
          raise "Failed to sample #{url}: HTTP #{response.status_code}"
        end
        {response.headers["Content-Type"]?, response.body}
      end

      private def self.collect_resources_from_payload(
        payload : JSON::Any,
        resources : Hash(String, ResourceSpec),
        redact : Bool,
      ) : Nil
        if data = payload["data"]?
          if arr = data.as_a?
            arr.each { |item| observe_resource(item, resources, redact) }
          elsif data.as_h?
            observe_resource(data, resources, redact)
          end
        end
        if included = payload["included"]?.try(&.as_a?)
          included.each { |item| observe_resource(item, resources, redact) }
        end
      end

      private def self.observe_resource(
        node : JSON::Any,
        resources : Hash(String, ResourceSpec),
        redact : Bool,
      ) : Nil
        type_name = node["type"]?.try(&.as_s?)
        return unless type_name

        spec = resources[type_name]? || ResourceSpec.new(
          type_name: type_name,
          schema_prefix: to_pascal_case(type_name),
          supports_lid: !node["lid"]?.nil?,
        )
        spec.supports_lid = true unless node["lid"]?.nil?

        if attrs = node["attributes"]?.try(&.as_h?)
          privacy = redact ? (personal_type?(type_name) ? Privacy::PersonType : Privacy::Keys) : Privacy::Off
          attrs.each { |key, val| merge_attribute(spec, key, val, privacy) }
        end
        if rels = node["relationships"]?.try(&.as_h?)
          rels.each { |key, val| merge_relationship(spec, key, val) }
        end

        resources[type_name] = spec
      end

      private def self.merge_attribute(spec : ResourceSpec, key : String, val : JSON::Any, privacy : Privacy) : Nil
        inferred = infer_schema(val, privacy)
        ex = scalar_example(val, key, privacy)

        if existing = spec.attributes[key]?
          merged_schema = merge_schemas(existing.schema, inferred)
          chosen_ex = existing.example || ex
          merged_schema.example = chosen_ex if chosen_ex && merged_schema.example.nil?
          spec.attributes[key] = AttributeSpec.new(
            key: key,
            schema: merged_schema,
            description: existing.description,
            example: chosen_ex,
            deprecated: existing.deprecated?,
          )
        else
          inferred.example = ex if ex
          spec.attributes[key] = AttributeSpec.new(key: key, schema: inferred, example: ex)
        end
      end

      private def self.merge_relationship(spec : ResourceSpec, key : String, node : JSON::Any) : Nil
        has_links = !node["links"]?.nil?
        data = node["data"]?
        cardinality, nullable, targets = inspect_sampled_rel_data(data)

        if existing = spec.relationships[key]?
          merged_targets = (existing.target_types + targets).uniq
          merged_cardinality = (existing.to_many? || cardinality == :many) ? :many : :one
          spec.relationships[key] = RelationshipSpec.new(
            key: key,
            cardinality: merged_cardinality,
            target_types: merged_targets,
            nullable: existing.nullable? || nullable,
            description: existing.description,
            include_links: existing.include_links? || has_links,
          )
        else
          spec.relationships[key] = RelationshipSpec.new(
            key: key,
            cardinality: cardinality,
            target_types: targets,
            nullable: nullable,
            include_links: has_links,
          )
        end
      end

      private def self.inspect_sampled_rel_data(data : JSON::Any?) : {Symbol, Bool, Array(String)}
        return {:one, false, [] of String} unless data
        return {:one, true, [] of String} if data.raw.nil?

        if arr = data.as_a?
          targets = arr.compact_map { |item| item["type"]?.try(&.as_s?) }.uniq!
          return {:many, false, targets}
        end

        if target = data["type"]?.try(&.as_s?)
          return {:one, false, [target]}
        end
        {:one, false, [] of String}
      end

      private def self.register_sampled_operations(
        doc : Document,
        endpoint : SampleEndpoint,
        payload : JSON::Any,
        resources : Hash(String, ResourceSpec),
      ) : Nil
        data = payload["data"]?
        primary_type = extract_primary_type(data)
        spec = primary_type ? resources[primary_type]? : nil
        return unless spec

        is_collection = !data.try(&.as_a?).nil?
        includes = collect_included_relationship_names(spec, payload)
        pagination = is_collection ? infer_pagination_style(payload) : PaginationStyle::None
        policy = build_sampled_policy(spec, includes, pagination)
        tags = [endpoint.tag || spec.schema_prefix]

        if is_collection
          register_collection_and_detail(doc, endpoint, spec, policy, includes, tags)
        else
          doc.add_operation(build_sampled_op(
            path: normalize_path(endpoint.path),
            summary: endpoint.summary || "Fetch #{spec.type_name}",
            description: endpoint.description,
            tags: tags,
            params: policy.to_parameters,
            response_schema: build_single_schema(spec, includes, resources),
          ))
        end
      end

      private def self.register_collection_and_detail(
        doc : Document,
        endpoint : SampleEndpoint,
        spec : ResourceSpec,
        policy : QueryPolicy,
        includes : Array(String),
        tags : Array(String),
      ) : Nil
        base_path = normalize_path(endpoint.path)
        doc.add_operation(build_sampled_op(
          path: base_path,
          summary: endpoint.summary || "List #{spec.type_name}",
          description: endpoint.description,
          tags: tags,
          params: policy.to_parameters,
          response_schema: build_collection_schema(spec, includes, policy.paginated?, doc.resources),
        ))

        detail = endpoint.detail_path || "#{base_path}/{id}"
        doc.add_operation(build_sampled_op(
          path: detail,
          summary: "Get #{spec.type_name.rstrip('s')}",
          description: nil,
          tags: tags,
          params: includes.empty? ? [] of ParameterSpec : [include_param(includes)],
          response_schema: build_single_schema(spec, includes, doc.resources),
          errors: [404],
        ))
      end

      private def self.build_sampled_op(
        path : String,
        summary : String,
        description : String?,
        tags : Array(String),
        params : Array(ParameterSpec),
        response_schema : Schema,
        errors : Array(Int32) = [400],
      ) : OperationSpec
        responses = [ResponseSpec.new(status: 200, description: "OK", schema: response_schema)]
        errors.each do |code|
          responses << ResponseSpec.new(
            status: code,
            description: Document::HTTP_STATUS_DESCRIPTIONS[code]? || "Error",
            schema: Schema.component_ref("ErrorDocument"),
          )
        end

        OperationSpec.new(
          method: "get",
          path: path,
          summary: summary,
          description: description,
          tags: tags,
          parameters: params,
          responses: responses,
        )
      end

      private def self.build_sampled_policy(
        spec : ResourceSpec,
        includes : Array(String),
        pagination : PaginationStyle,
      ) : QueryPolicy
        sample_fields = spec.attributes.keys.first(5)
        fields = sample_fields.empty? ? {} of String => Array(String) : {spec.type_name => sample_fields}
        QueryPolicy.new(includes: includes, fields: fields, pagination: pagination)
      end

      private def self.include_param(includes : Array(String)) : ParameterSpec
        ParameterSpec.new(
          name: "include",
          location: "query",
          description: "Comma-separated relationship paths (#{includes.join(", ")}).",
          schema: Schema.string(example: JSON::Any.new(includes.first)),
        )
      end

      private def self.build_single_schema(
        spec : ResourceSpec,
        includes : Array(String),
        resources : Hash(String, ResourceSpec),
      ) : Schema
        props = {
          "jsonapi" => Schema.component_ref("JsonApiObject"),
          "data"    => Schema.component_ref("#{spec.schema_prefix}Resource").nullable,
          "links"   => Schema.component_ref("Links"),
        }
        if inc = build_sampled_included_schema(spec, includes, resources)
          props["included"] = inc
        end
        Schema.object(properties: props, required: ["data"])
      end

      private def self.build_collection_schema(
        spec : ResourceSpec,
        includes : Array(String),
        paginated : Bool,
        resources : Hash(String, ResourceSpec),
      ) : Schema
        props = {
          "jsonapi" => Schema.component_ref("JsonApiObject"),
          "data"    => Schema.array(items: Schema.component_ref("#{spec.schema_prefix}Resource")),
          "links"   => Schema.component_ref(paginated ? "PaginationLinks" : "Links"),
          "meta"    => Schema.object(additional_properties: true),
        }
        if inc = build_sampled_included_schema(spec, includes, resources)
          props["included"] = inc
        end
        Schema.object(properties: props, required: ["data"])
      end

      private def self.build_sampled_included_schema(
        spec : ResourceSpec,
        includes : Array(String),
        resources : Hash(String, ResourceSpec),
      ) : Schema?
        return if includes.empty?

        target_types = includes.flat_map do |rel_name|
          spec.relationships[rel_name]?.try(&.target_types) || [] of String
        end.uniq!
        refs = target_types.compact_map do |target_type|
          target_spec = resources[target_type]?
          target_spec ? Schema.component_ref("#{target_spec.schema_prefix}Resource") : nil
        end
        return if refs.empty?

        item = refs.size == 1 ? refs.first : Schema.one_of(refs)
        Schema.array(items: item)
      end

      private def self.collect_included_relationship_names(
        spec : ResourceSpec,
        payload : JSON::Any,
      ) : Array(String)
        included_types = Set(String).new
        if included = payload["included"]?.try(&.as_a?)
          included.each do |item|
            item["type"]?.try(&.as_s?.try { |type_name| included_types << type_name })
          end
        end
        return [] of String if included_types.empty?

        spec.relationships.compact_map do |rel_name, rel_spec|
          rel_name if rel_spec.target_types.any? { |target_type| included_types.includes?(target_type) }
        end
      end

      private def self.infer_pagination_style(payload : JSON::Any) : PaginationStyle
        links = payload["links"]?.try(&.as_h?)
        return PaginationStyle::None unless links

        combined = links.values.compact_map(&.as_s?).join(' ')
        return PaginationStyle::PageNumber if any_token?(combined, %w[page[number] page%5Bnumber%5D page= page_size=])
        return PaginationStyle::Cursor if any_token?(combined, %w[page[cursor] page%5Bcursor%5D])
        return PaginationStyle::Offset if any_token?(combined, %w[page[offset] page[limit] page%5Boffset%5D page%5Blimit%5D])

        links.has_key?("next") ? PaginationStyle::PageNumber : PaginationStyle::None
      end

      private def self.any_token?(text : String, tokens : Array(String)) : Bool
        tokens.any? { |token| text.includes?(token) }
      end

      private def self.extract_primary_type(data : JSON::Any?) : String?
        return unless data
        if arr = data.as_a?
          return arr.first?.try(&.["type"]?.try(&.as_s?))
        end
        data["type"]?.try(&.as_s?)
      end

      private def self.infer_schema(val : JSON::Any, privacy : Privacy = Privacy::Off) : Schema
        case raw = val.raw
        when Nil     then Schema.null
        when Bool    then Schema.boolean
        when Int64   then Schema.integer(format: "int64")
        when Float64 then Schema.number(format: "double")
        when String  then infer_string_schema(raw)
        when Array
          item_schema = raw.empty? ? Schema.any : infer_array_item_schema(raw, privacy)
          Schema.array(items: item_schema)
        when Hash
          infer_object_schema(raw, privacy)
        else
          Schema.any
        end
      end

      private def self.infer_string_schema(text : String) : Schema
        return Schema.string(format: "date-time") if text.matches?(ISO_DATE_TIME_PATTERN)
        return Schema.string(format: "uuid") if text.matches?(UUID_PATTERN)
        return Schema.string(format: "uri") if text.matches?(URI_PATTERN)
        Schema.string
      end

      private def self.infer_array_item_schema(items : Array(JSON::Any), privacy : Privacy) : Schema
        items.first(5).reduce(infer_schema(items.first, privacy)) do |acc, item|
          merge_schemas(acc, infer_schema(item, privacy))
        end
      end

      private def self.infer_object_schema(hash : Hash(String, JSON::Any), privacy : Privacy) : Schema
        return Schema.object(additional_properties: true) if hash.empty?

        props = {} of String => Schema
        hash.each do |key, val|
          prop = infer_schema(val, privacy)
          if ex = scalar_example(val, key, privacy)
            prop.example = ex
          end
          props[key] = prop
        end
        Schema.object(properties: props)
      end

      private def self.merge_schemas(existing : Schema, incoming : Schema) : Schema
        return existing if incoming.type == existing.type && incoming.format == existing.format
        return incoming.nullable if existing.type == "null"
        return existing.nullable if incoming.type == "null"

        merge_type_variants(existing, incoming.type)
      end

      private def self.merge_type_variants(existing : Schema, incoming_type : (String | Array(String))?) : Schema
        return existing unless incoming_type.is_a?(String)

        existing_type = existing.type
        case existing_type
        when String
          existing_type == incoming_type ? existing : Schema.new(type: [existing_type, incoming_type])
        when Array(String)
          existing_type.includes?(incoming_type) ? existing : Schema.new(type: existing_type + [incoming_type])
        else
          existing
        end
      end

      private def self.scalar_example(val : JSON::Any, key : String = "", privacy : Privacy = Privacy::Off) : JSON::Any?
        case raw = val.raw
        when Bool, Int64, Float64
          val
        when String
          return if raw.empty?
          text = privacy.off? ? raw : redact_string(raw, key, privacy)
          truncated = text.size > 80 ? "#{text[0, 77]}..." : text
          JSON::Any.new(truncated)
        end
      end

      # How aggressively sampled string values are scrubbed for personal data.
      private enum Privacy
        Off
        Keys
        PersonType
      end

      private def self.redact_string(text : String, key : String, privacy : Privacy) : String
        return REDACTED if personal_key?(key)
        return REDACTED if privacy.person_type? && !text.matches?(ISO_DATE_TIME_PATTERN)

        text.gsub(EMAIL_PATTERN, "user@example.com").gsub(PHONE_PATTERN, "555-555-0100")
      end

      private def self.personal_key?(key : String) : Bool
        normalized = key.downcase.gsub(/[^a-z0-9]/, "")
        return false if normalized.empty?
        PERSONAL_KEYS.includes?(normalized) || PERSONAL_KEY_FRAGMENTS.any? { |frag| normalized.includes?(frag) }
      end

      private def self.personal_type?(type_name : String) : Bool
        normalized = type_name.downcase
        PERSONAL_TYPE_FRAGMENTS.any? { |frag| normalized.includes?(frag) }
      end

      private def self.normalize_path(path : String) : String
        path.starts_with?('/') ? path : "/#{path}"
      end

      private def self.to_pascal_case(type_name : String) : String
        parts = type_name.split(/[-_]+/).reject(&.empty?)
        joined = parts.map(&.capitalize).join
        joined.empty? ? "Resource" : joined
      end
    end
  end
end
