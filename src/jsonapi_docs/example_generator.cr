require "json"
require "./schema"

module JSONAPI
  module Docs
    # Synthesizes cycle-safe example JSON payloads from OpenAPI 3.1 / JSON Schema 2020-12
    # schemas and component definitions.
    module ExampleGenerator
      MAX_DEPTH = 10

      def self.generate(
        schema : Schema,
        components : Hash(String, Schema),
        status : Int32? = nil,
      ) : JSON::Any
        synthesize(schema, components, Set(String).new, 0, status, key_hint: nil)
      end

      def self.to_pretty_json(
        schema : Schema,
        components : Hash(String, Schema),
        status : Int32? = nil,
      ) : String
        generate(schema, components, status: status).to_pretty_json
      end

      private def self.synthesize(
        schema : Schema,
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
        key_hint : String?,
      ) : JSON::Any
        if explicit = explicit_value(schema)
          return explicit
        end
        if ref_uri = schema.ref
          return resolve_ref(ref_uri, components, seen_refs, depth, status, key_hint)
        end
        return JSON::Any.new({} of String => JSON::Any) if depth >= MAX_DEPTH

        synthesize_structured(schema, components, seen_refs, depth, status, key_hint)
      end

      private def self.explicit_value(schema : Schema) : JSON::Any?
        schema.const || schema.example || schema.default_value || schema.enum_values.try(&.first?)
      end

      private def self.synthesize_structured(
        schema : Schema,
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
        key_hint : String?,
      ) : JSON::Any
        if branches = schema.one_of || schema.any_of
          return synthesize_union(branches, components, seen_refs, depth, status, key_hint)
        end

        case primary_type(schema.type)
        when "array"
          synthesize_array(schema, components, seen_refs, depth, status)
        when "object"
          synthesize_object(schema, components, seen_refs, depth, status)
        else
          synthesize_primitive(schema, key_hint)
        end
      end

      private def self.resolve_ref(
        ref_uri : String,
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
        key_hint : String?,
      ) : JSON::Any
        name = ref_uri.split('/').last
        if canonical = canonical_component_example(name, status)
          return canonical
        end
        return JSON::Any.new({} of String => JSON::Any) if seen_refs.includes?(name) || depth >= MAX_DEPTH

        target = components[name]?
        return JSON::Any.new({} of String => JSON::Any) unless target

        next_seen = seen_refs.dup
        next_seen << name
        synthesize(target, components, next_seen, depth + 1, status, key_hint)
      end

      private def self.canonical_component_example(name : String, status : Int32?) : JSON::Any?
        case name
        when "JsonApiObject"
          JSON::Any.new({"version" => JSON::Any.new("1.1")})
        when "Link"
          JSON::Any.new("https://example.com/api/resource")
        when "LinkObject"
          JSON::Any.new({"href" => JSON::Any.new("https://example.com/api/resource")})
        when "Links"
          JSON::Any.new({"self" => JSON::Any.new("https://example.com/api/resource")})
        when "PaginationLinks"
          canonical_pagination_links
        when "ErrorDocument"
          canonical_error_document(status)
        when "ResourceIdentifier"
          JSON::Any.new({"type" => JSON::Any.new("resources"), "id" => JSON::Any.new("1")})
        end
      end

      private def self.canonical_pagination_links : JSON::Any
        JSON::Any.new({
          "self"  => JSON::Any.new("https://example.com/api/items?page[number]=1&page[size]=20"),
          "first" => JSON::Any.new("https://example.com/api/items?page[number]=1&page[size]=20"),
          "next"  => JSON::Any.new("https://example.com/api/items?page[number]=2&page[size]=20"),
          "last"  => JSON::Any.new("https://example.com/api/items?page[number]=5&page[size]=20"),
        })
      end

      private def self.canonical_error_document(status : Int32?) : JSON::Any
        code_int = status || 400
        err_obj = {
          "status" => JSON::Any.new(code_int.to_s),
          "code"   => JSON::Any.new(error_code_for_status(code_int)),
          "title"  => JSON::Any.new(error_title_for_status(code_int)),
          "detail" => JSON::Any.new(error_detail_for_status(code_int)),
        }
        if code_int == 422
          err_obj["source"] = JSON::Any.new({"pointer" => JSON::Any.new("/data/attributes/name")})
        end

        JSON::Any.new({
          "jsonapi" => JSON::Any.new({"version" => JSON::Any.new("1.1")}),
          "errors"  => JSON::Any.new([JSON::Any.new(err_obj)]),
        })
      end

      private def self.error_code_for_status(status : Int32) : String
        case status
        when 404 then "not_found"
        when 406 then "not_acceptable"
        when 409 then "conflict"
        when 415 then "unsupported_media_type"
        when 422 then "validation_failed"
        else          "invalid_request"
        end
      end

      private def self.error_title_for_status(status : Int32) : String
        case status
        when 404 then "Resource Not Found"
        when 406 then "Not Acceptable"
        when 409 then "Conflict"
        when 415 then "Unsupported Media Type"
        when 422 then "Validation Failed"
        else          "Bad Request"
        end
      end

      private def self.error_detail_for_status(status : Int32) : String
        case status
        when 404 then "Requested resource could not be found."
        when 406 then "Accept header rejects application/vnd.api+json."
        when 415 then "Content-Type must be application/vnd.api+json."
        when 422 then "Attribute failed validation."
        else          "The request parameters or payload are invalid."
        end
      end

      private def self.synthesize_union(
        branches : Array(Schema),
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
        key_hint : String?,
      ) : JSON::Any
        preferred = branches.find { |branch| branch.type != "null" } || branches.first?
        return JSON::Any.new(nil) unless preferred

        synthesize(preferred, components, seen_refs, depth + 1, status, key_hint)
      end

      private def self.synthesize_array(
        schema : Schema,
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
      ) : JSON::Any
        item_schema = schema.items
        return JSON::Any.new([] of JSON::Any) unless item_schema

        if variants = item_schema.one_of
          items = variants.first(4).map do |variant|
            synthesize(variant, components, seen_refs, depth + 1, status, key_hint: nil)
          end
          return JSON::Any.new(items)
        end

        JSON::Any.new([synthesize(item_schema, components, seen_refs, depth + 1, status, key_hint: nil)])
      end

      private def self.synthesize_object(
        schema : Schema,
        components : Hash(String, Schema),
        seen_refs : Set(String),
        depth : Int32,
        status : Int32?,
      ) : JSON::Any
        if props = schema.properties
          obj = {} of String => JSON::Any
          props.each do |key, prop_schema|
            next if key == "meta" && prop_schema.properties.nil?
            obj[key] = synthesize(prop_schema, components, seen_refs, depth + 1, status, key_hint: key)
          end
          return JSON::Any.new(obj)
        end

        if (ap = schema.additional_properties).is_a?(Schema)
          return JSON::Any.new({"key" => synthesize(ap, components, seen_refs, depth + 1, status, key_hint: nil)})
        end

        JSON::Any.new({} of String => JSON::Any)
      end

      private def self.synthesize_primitive(schema : Schema, key_hint : String?) : JSON::Any
        case primary_type(schema.type)
        when "string"  then synthesize_string(schema.format, key_hint)
        when "integer" then JSON::Any.new(schema.minimum.try(&.to_i64) || 1_i64)
        when "number"  then JSON::Any.new(schema.minimum.try(&.to_f64) || 1.0)
        when "boolean" then JSON::Any.new(true)
        when "null"    then JSON::Any.new(nil)
        else                JSON::Any.new("value")
        end
      end

      private def self.synthesize_string(format : String?, key_hint : String?) : JSON::Any
        return JSON::Any.new("1") if key_hint == "id"
        return JSON::Any.new("tmp-1") if key_hint == "lid"

        value = case format
                when "date"          then "2026-01-15"
                when "date-time"     then "2026-01-15T12:00:00Z"
                when "uuid"          then "550e8400-e29b-41d4-a716-446655440000"
                when "uri"           then "https://example.com/resource"
                when "uri-reference" then "/api/resource"
                else                      "string"
                end
        JSON::Any.new(value)
      end

      private def self.primary_type(type_spec : (String | Array(String))?) : String?
        case type_spec
        when String
          type_spec
        when Array(String)
          type_spec.find { |item| item != "null" } || type_spec.first?
        end
      end
    end
  end
end
