require "json"
require "./document"
require "./endpoint"
require "./introspection"
require "./schema"

module JSONAPI
  module Docs
    # Parses an existing OpenAPI 3.1, OpenAPI 3.0, or Swagger 2.0 JSON specification
    # into a `JSONAPI::Docs::Document`, extracting JSON:API resource definitions when present.
    module OpenAPILoader
      HTTP_METHODS = %w[get post patch put delete]

      def self.from_file(path : String) : Document
        from_json(File.read(path))
      end

      def self.from_json(raw : String) : Document
        root = JSON.parse(raw)
        info = root["info"]? || JSON::Any.new({} of String => JSON::Any)
        doc = Document.new(
          title: info["title"]?.try(&.as_s?) || "API Reference",
          version: info["version"]?.try(&.as_s?) || "1.0.0",
          description: info["description"]?.try(&.as_s?),
          servers: parse_servers(root),
          tags: parse_tags(root["tags"]?),
          contact: parse_contact(info["contact"]?),
          license: parse_license(info["license"]?),
        )
        doc.include_base_schemas = false
        doc.include_default_resource_envelopes = false

        load_schemas(root, doc)
        extract_jsonapi_resources(doc)
        reusable_params = collect_reusable_map(root, "parameters")
        reusable_responses = collect_reusable_map(root, "responses")
        load_paths(root["paths"]?, doc, reusable_params, reusable_responses)
        doc
      end

      private def self.parse_servers(root : JSON::Any) : Array(Server)
        if servers_node = root["servers"]?.try(&.as_a?)
          return servers_node.compact_map do |entry|
            url = entry["url"]?.try(&.as_s?)
            next unless url
            Server.new(url: url, description: entry["description"]?.try(&.as_s?))
          end
        end

        host = root["host"]?.try(&.as_s?)
        return [] of Server unless host

        scheme = root["schemes"]?.try(&.as_a?.try(&.first?.try(&.as_s?))) || "https"
        base_path = root["basePath"]?.try(&.as_s?) || ""
        base_path = "" if base_path == "/"
        [Server.new(url: "#{scheme}://#{host}#{base_path}")]
      end

      private def self.parse_tags(node : JSON::Any?) : Array(Tag)
        list = node.try(&.as_a?)
        return [] of Tag unless list

        list.compact_map do |item|
          name = item["name"]?.try(&.as_s?)
          next unless name
          Tag.new(name: name, description: item["description"]?.try(&.as_s?))
        end
      end

      private def self.parse_contact(node : JSON::Any?) : Contact?
        return unless node
        Contact.new(
          name: node["name"]?.try(&.as_s?),
          url: node["url"]?.try(&.as_s?),
          email: node["email"]?.try(&.as_s?),
        )
      end

      private def self.parse_license(node : JSON::Any?) : License?
        return unless node
        name = node["name"]?.try(&.as_s?)
        return unless name
        License.new(name: name, url: node["url"]?.try(&.as_s?))
      end

      private def self.load_schemas(root : JSON::Any, doc : Document) : Nil
        schemas_node = root["components"]?.try(&.["schemas"]?) || root["definitions"]?
        hash = schemas_node.try(&.as_h?)
        return unless hash

        hash.each do |name, schema_node|
          doc.schema(name, parse_schema(schema_node))
        end
      end

      private def self.collect_reusable_map(root : JSON::Any, section : String) : Hash(String, JSON::Any)
        node = root["components"]?.try(&.[section]?) || root[section]?
        node.try(&.as_h?) || {} of String => JSON::Any
      end

      private def self.load_paths(
        paths_node : JSON::Any?,
        doc : Document,
        reusable_params : Hash(String, JSON::Any),
        reusable_responses : Hash(String, JSON::Any),
      ) : Nil
        paths = paths_node.try(&.as_h?)
        return unless paths

        paths.each do |path, path_item|
          next unless path_item.as_h?
          shared_params = parse_parameters(path_item["parameters"]?, reusable_params)

          HTTP_METHODS.each do |method|
            op_node = path_item[method]?
            next unless op_node && op_node.as_h?
            doc.add_operation(build_operation(method, path, op_node, shared_params, reusable_params, reusable_responses))
          end
        end
      end

      private def self.build_operation(
        method : String,
        path : String,
        node : JSON::Any,
        shared_params : Array(ParameterSpec),
        reusable_params : Hash(String, JSON::Any),
        reusable_responses : Hash(String, JSON::Any),
      ) : OperationSpec
        op_params = parse_parameters(node["parameters"]?, reusable_params)
        merged_params = merge_params(shared_params, op_params)
        request_body = parse_request_body(node) || parse_swagger_body_param(node["parameters"]?, reusable_params)

        OperationSpec.new(
          method: method,
          path: path,
          summary: presence(node["summary"]?.try(&.as_s?)),
          description: presence(node["description"]?.try(&.as_s?)),
          operation_id: presence(node["operationId"]?.try(&.as_s?)),
          tags: parse_string_array(node["tags"]?),
          parameters: merged_params,
          request_body: request_body,
          responses: parse_responses(node["responses"]?, reusable_responses),
          deprecated: node["deprecated"]?.try(&.as_bool?) == true,
        )
      end

      private def self.parse_parameters(
        node : JSON::Any?,
        reusable_params : Hash(String, JSON::Any),
      ) : Array(ParameterSpec)
        list = node.try(&.as_a?)
        return [] of ParameterSpec unless list

        list.compact_map do |raw_param|
          param = resolve_reusable(raw_param, reusable_params)
          location = param["in"]?.try(&.as_s?) || "query"
          next if location == "body"
          name = param["name"]?.try(&.as_s?)
          next unless name

          schema_node = param["schema"]? || param
          ParameterSpec.new(
            name: name,
            location: location,
            required: param["required"]?.try(&.as_bool?) == true,
            description: presence(param["description"]?.try(&.as_s?)),
            schema: parse_schema(schema_node),
          )
        end
      end

      private def self.merge_params(
        shared : Array(ParameterSpec),
        specific : Array(ParameterSpec),
      ) : Array(ParameterSpec)
        return specific if shared.empty?
        seen = specific.map { |param| {param.name, param.location} }.to_set
        combined = shared.reject { |param| seen.includes?({param.name, param.location}) }
        combined.concat(specific)
        combined
      end

      private def self.parse_request_body(node : JSON::Any) : RequestBodySpec?
        rb = node["requestBody"]?
        return unless rb
        content = rb["content"]?.try(&.as_h?)
        return unless content

        media_type, media_obj = pick_media_entry(content)
        return unless media_type && media_obj
        schema_node = media_obj["schema"]?
        return unless schema_node

        RequestBodySpec.new(
          schema: parse_schema(schema_node),
          description: presence(rb["description"]?.try(&.as_s?)),
          required: rb["required"]?.try(&.as_bool?) != false,
          media_type: media_type,
        )
      end

      private def self.parse_swagger_body_param(
        params_node : JSON::Any?,
        reusable_params : Hash(String, JSON::Any),
      ) : RequestBodySpec?
        list = params_node.try(&.as_a?)
        return unless list

        resolved = list.map { |param| resolve_reusable(param, reusable_params) }
        body_param = resolved.find { |param| param["in"]?.try(&.as_s?) == "body" }
        return unless body_param
        schema_node = body_param["schema"]?
        return unless schema_node

        RequestBodySpec.new(
          schema: parse_schema(schema_node),
          description: presence(body_param["description"]?.try(&.as_s?)),
          required: body_param["required"]?.try(&.as_bool?) == true,
          media_type: JSONAPI::MEDIA_TYPE,
        )
      end

      private def self.parse_responses(
        node : JSON::Any?,
        reusable_responses : Hash(String, JSON::Any),
      ) : Array(ResponseSpec)
        hash = node.try(&.as_h?)
        return [] of ResponseSpec unless hash

        hash.compact_map do |status_str, raw_resp|
          status = status_str.to_i?
          next unless status

          resp = resolve_reusable(raw_resp, reusable_responses)
          description = presence(resp["description"]?.try(&.as_s?)) || "Response"
          media_type, schema = extract_response_schema(resp)
          headers = parse_response_headers(resp["headers"]?)
          ResponseSpec.new(
            status: status,
            description: description,
            schema: schema,
            media_type: media_type,
            headers: headers,
          )
        end
      end

      private def self.parse_response_headers(node : JSON::Any?) : Hash(String, HeaderSpec)
        headers = {} of String => HeaderSpec
        hash = node.try(&.as_h?)
        return headers unless hash

        hash.each do |name, raw_hdr|
          hdr_schema = if schema_node = raw_hdr["schema"]?
                         parse_schema(schema_node)
                       elsif raw_hdr["type"]?
                         parse_schema(raw_hdr)
                       else
                         Schema.string
                       end
          headers[name] = HeaderSpec.new(
            description: presence(raw_hdr["description"]?.try(&.as_s?)),
            schema: hdr_schema,
            required: raw_hdr["required"]?.try(&.as_bool?) == true,
            deprecated: raw_hdr["deprecated"]?.try(&.as_bool?) == true,
          )
        end
        headers
      end

      private def self.resolve_reusable(node : JSON::Any, map : Hash(String, JSON::Any)) : JSON::Any
        ref_uri = node["$ref"]?.try(&.as_s?)
        return node unless ref_uri

        key = ref_uri.split('/').last
        map[key]? || node
      end

      private def self.extract_response_schema(resp : JSON::Any) : {String, Schema?}
        if content = resp["content"]?.try(&.as_h?)
          media_type, media_obj = pick_media_entry(content)
          if media_type && media_obj && (schema_node = media_obj["schema"]?)
            return {media_type, parse_schema(schema_node)}
          end
        end

        if swagger_schema = resp["schema"]?
          return {JSONAPI::MEDIA_TYPE, parse_schema(swagger_schema)}
        end

        {JSONAPI::MEDIA_TYPE, nil}
      end

      private def self.pick_media_entry(content : Hash(String, JSON::Any)) : {String?, JSON::Any?}
        if jsonapi = content[JSONAPI::MEDIA_TYPE]?
          return {JSONAPI::MEDIA_TYPE, jsonapi}
        end
        if json = content["application/json"]?
          return {"application/json", json}
        end
        first = content.first?
        first ? {first[0], first[1]} : {nil, nil}
      end

      def self.parse_schema(node : JSON::Any) : Schema
        schema = Schema.new
        apply_schema_identity(schema, node)
        apply_schema_constraints(schema, node)
        apply_schema_structure(schema, node)
        apply_schema_annotations(schema, node)

        is_nullable = node["nullable"]?.try(&.as_bool?) == true ||
                      node["x-nullable"]?.try(&.as_bool?) == true
        is_nullable ? schema.nullable : schema
      end

      private def self.apply_schema_identity(schema : Schema, node : JSON::Any) : Nil
        if ref_raw = node["$ref"]?.try(&.as_s?)
          schema.ref = normalize_ref(ref_raw)
        end
        schema.type = parse_type_field(node["type"]?)
        schema.format = node["format"]?.try(&.as_s?)
        schema.const = node["const"]?
        schema.enum_values = node["enum"]?.try(&.as_a?)
      end

      private def self.apply_schema_constraints(schema : Schema, node : JSON::Any) : Nil
        schema.minimum = parse_num(node["minimum"]?)
        schema.maximum = parse_num(node["maximum"]?)
        schema.min_length = node["minLength"]?.try(&.as_i?)
        schema.max_length = node["maxLength"]?.try(&.as_i?)
        schema.pattern = node["pattern"]?.try(&.as_s?)
      end

      private def self.apply_schema_structure(schema : Schema, node : JSON::Any) : Nil
        if props = node["properties"]?.try(&.as_h?)
          parsed = {} of String => Schema
          props.each { |key, val| parsed[key] = parse_schema(val) }
          schema.properties = parsed
        end
        req = parse_string_array(node["required"]?)
        schema.required = req unless req.empty?
        if items = node["items"]?
          schema.items = parse_schema(items) if items.as_h?
        end
        schema.additional_properties = parse_additional_props(node["additionalProperties"]?)
        schema.any_of = node["anyOf"]?.try(&.as_a?.try(&.map { |item| parse_schema(item) }))
        schema.one_of = node["oneOf"]?.try(&.as_a?.try(&.map { |item| parse_schema(item) }))
      end

      private def self.apply_schema_annotations(schema : Schema, node : JSON::Any) : Nil
        schema.description = presence(node["description"]?.try(&.as_s?))
        schema.default_value = node["default"]?
        schema.example = node["example"]?
        schema.read_only = node["readOnly"]?.try(&.as_bool?)
        schema.write_only = node["writeOnly"]?.try(&.as_bool?)
        schema.deprecated = node["deprecated"]?.try(&.as_bool?)
      end

      private def self.parse_type_field(node : JSON::Any?) : (String | Array(String))?
        return unless node
        if str = node.as_s?
          return str
        end
        if arr = node.as_a?
          return arr.compact_map(&.as_s?)
        end
        nil
      end

      private def self.parse_additional_props(node : JSON::Any?) : (Bool | Schema)?
        return unless node
        return node.as_bool unless node.as_bool?.nil?
        parse_schema(node) if node.as_h?
      end

      private def self.parse_num(node : JSON::Any?) : (Int64 | Float64)?
        return unless node
        node.as_i64? || node.as_f?
      end

      private def self.parse_string_array(node : JSON::Any?) : Array(String)
        node.try(&.as_a?.try(&.compact_map(&.as_s?))) || [] of String
      end

      private def self.normalize_ref(raw : String) : String
        return "#/components/schemas/#{raw[14..]}" if raw.starts_with?("#/definitions/")
        raw
      end

      private def self.extract_jsonapi_resources(doc : Document) : Nil
        schemas = doc.custom_schemas
        schemas.each do |name, schema|
          props = resolve_object_schema(schema, schemas).properties
          next unless props
          next unless props.has_key?("type") && props.has_key?("id")
          next unless props.has_key?("attributes") || props.has_key?("relationships")

          type_name = infer_resource_type(name, props["type"])
          next if doc.resources.has_key?(type_name)

          prefix = infer_schema_prefix(name)
          attrs = extract_resource_attributes(props["attributes"]?, schemas)
          rels = extract_resource_relationships(props["relationships"]?, schemas)
          doc.add_resource(ResourceSpec.new(
            type_name: type_name,
            schema_prefix: prefix,
            description: schema.description,
            attributes: attrs,
            relationships: rels,
            supports_lid: props.has_key?("lid"),
            source_schema_name: name,
          ))
        end
      end

      private def self.infer_resource_type(schema_name : String, type_prop : Schema) : String
        if c = type_prop.const.try(&.as_s?)
          return c
        end
        if first_enum = type_prop.enum_values.try(&.first?.try(&.as_s?))
          return first_enum
        end
        base = schema_name.ends_with?("Resource") && schema_name.size > 8 ? schema_name[0...-8] : schema_name
        base.underscore
      end

      private def self.infer_schema_prefix(schema_name : String) : String
        schema_name.ends_with?("Resource") && schema_name.size > 8 ? schema_name[0...-8] : schema_name
      end

      private def self.extract_resource_attributes(
        attr_node : Schema?,
        schemas : Hash(String, Schema),
      ) : Hash(String, AttributeSpec)
        result = {} of String => AttributeSpec
        return result unless attr_node

        resolved = resolve_object_schema(attr_node, schemas)
        props = resolved.properties
        return result unless props

        props.each do |key, prop|
          result[key] = AttributeSpec.new(
            key: key,
            schema: prop,
            description: prop.description,
            example: prop.example,
            deprecated: prop.deprecated == true,
          )
        end
        result
      end

      private def self.extract_resource_relationships(
        rel_node : Schema?,
        schemas : Hash(String, Schema),
      ) : Hash(String, RelationshipSpec)
        result = {} of String => RelationshipSpec
        return result unless rel_node

        resolved = resolve_object_schema(rel_node, schemas)
        props = resolved.properties
        return result unless props

        props.each do |key, prop|
          result[key] = parse_relationship_prop(key, resolve_object_schema(prop, schemas), schemas)
        end
        result
      end

      private def self.parse_relationship_prop(
        key : String,
        rel_schema : Schema,
        schemas : Hash(String, Schema),
      ) : RelationshipSpec
        props = rel_schema.properties || {} of String => Schema
        include_links = props.has_key?("links")
        data_schema = props["data"]?
        cardinality, nullable, targets = inspect_rel_data(data_schema, schemas)

        RelationshipSpec.new(
          key: key,
          cardinality: cardinality,
          target_types: targets,
          nullable: nullable,
          description: rel_schema.description,
          include_links: include_links,
        )
      end

      private def self.inspect_rel_data(
        data_schema : Schema?,
        schemas : Hash(String, Schema),
      ) : {Symbol, Bool, Array(String)}
        return {:one, false, [] of String} unless data_schema

        nullable = schema_nullable?(data_schema)
        effective = unwrap_nullable_schema(data_schema, schemas)
        cardinality = effective.type == "array" ? :many : :one
        targets = collect_identifier_targets(effective, schemas)
        {cardinality, nullable, targets}
      end

      private def self.schema_nullable?(schema : Schema) : Bool
        if (t = schema.type).is_a?(Array) && t.includes?("null")
          return true
        end
        if branches = schema.any_of || schema.one_of
          return branches.any? { |branch| branch.type == "null" }
        end
        false
      end

      private def self.unwrap_nullable_schema(schema : Schema, schemas : Hash(String, Schema)) : Schema
        resolved = resolve_object_schema(schema, schemas)
        if branches = resolved.any_of || resolved.one_of
          non_null = branches.find { |branch| branch.type != "null" }
          return resolve_object_schema(non_null, schemas) if non_null
        end
        resolved
      end

      private def self.collect_identifier_targets(schema : Schema, schemas : Hash(String, Schema)) : Array(String)
        targets = [] of String
        if items = schema.items
          return collect_identifier_targets(resolve_object_schema(items, schemas), schemas)
        end
        if branches = schema.one_of || schema.any_of
          branches.each { |branch| targets.concat(collect_identifier_targets(resolve_object_schema(branch, schemas), schemas)) }
          return targets.uniq
        end
        if type_prop = schema.properties.try(&.["type"]?)
          if c = type_prop.const.try(&.as_s?)
            targets << c
          elsif vals = type_prop.enum_values
            vals.each { |val| val.as_s?.try { |str| targets << str } }
          end
        end
        targets.uniq
      end

      private def self.resolve_object_schema(schema : Schema, schemas : Hash(String, Schema)) : Schema
        if ref_uri = schema.ref
          name = ref_uri.split('/').last
          return schemas[name]? || schema
        end
        schema
      end

      private def self.presence(text : String?) : String?
        return unless text
        trimmed = text.strip
        trimmed.empty? ? nil : trimmed
      end
    end
  end
end
