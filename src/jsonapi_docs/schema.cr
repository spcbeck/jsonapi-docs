require "json"

module JSONAPI
  module Docs
    # JSON Schema 2020-12 / OpenAPI 3.1 schema representation.
    class Schema
      property type : (String | Array(String))?
      property format : String?
      property description : String?
      property ref : String?
      property const : JSON::Any?
      property enum_values : Array(JSON::Any)?
      property default_value : JSON::Any?
      property example : JSON::Any?
      property properties : Hash(String, Schema)?
      property required : Array(String)?
      property items : Schema?
      property additional_properties : (Bool | Schema)?
      property any_of : Array(Schema)?
      property one_of : Array(Schema)?
      property minimum : (Int64 | Float64)?
      property maximum : (Int64 | Float64)?
      property min_length : Int32?
      property max_length : Int32?
      property pattern : String?
      property read_only : Bool?
      property write_only : Bool?
      property deprecated : Bool?

      def initialize(
        @type : (String | Array(String))? = nil,
        @format : String? = nil,
        @description : String? = nil,
        @ref : String? = nil,
        @const : JSON::Any? = nil,
        @enum_values : Array(JSON::Any)? = nil,
        @default_value : JSON::Any? = nil,
        @example : JSON::Any? = nil,
        @properties : Hash(String, Schema)? = nil,
        @required : Array(String)? = nil,
        @items : Schema? = nil,
        @additional_properties : (Bool | Schema)? = nil,
        @any_of : Array(Schema)? = nil,
        @one_of : Array(Schema)? = nil,
        @minimum : (Int64 | Float64)? = nil,
        @maximum : (Int64 | Float64)? = nil,
        @min_length : Int32? = nil,
        @max_length : Int32? = nil,
        @pattern : String? = nil,
        @read_only : Bool? = nil,
        @write_only : Bool? = nil,
        @deprecated : Bool? = nil,
      )
      end

      def self.string(
        format : String? = nil,
        description : String? = nil,
        enum_values : Array(JSON::Any)? = nil,
        min_length : Int32? = nil,
        max_length : Int32? = nil,
        pattern : String? = nil,
        example : JSON::Any? = nil,
      ) : self
        new(
          type: "string",
          format: format,
          description: description,
          enum_values: enum_values,
          min_length: min_length,
          max_length: max_length,
          pattern: pattern,
          example: example,
        )
      end

      def self.integer(
        format : String? = nil,
        description : String? = nil,
        minimum : (Int64 | Float64)? = nil,
        maximum : (Int64 | Float64)? = nil,
      ) : self
        new(type: "integer", format: format, description: description, minimum: minimum, maximum: maximum)
      end

      def self.number(
        format : String? = nil,
        description : String? = nil,
        minimum : (Int64 | Float64)? = nil,
        maximum : (Int64 | Float64)? = nil,
      ) : self
        new(type: "number", format: format, description: description, minimum: minimum, maximum: maximum)
      end

      def self.boolean(description : String? = nil) : self
        new(type: "boolean", description: description)
      end

      def self.null(description : String? = nil) : self
        new(type: "null", description: description)
      end

      def self.array(items : Schema? = nil, description : String? = nil) : self
        new(type: "array", items: items, description: description)
      end

      def self.object(
        properties : Hash(String, Schema)? = nil,
        required : Array(String)? = nil,
        additional_properties : (Bool | Schema)? = nil,
        description : String? = nil,
      ) : self
        new(
          type: "object",
          properties: properties,
          required: required,
          additional_properties: additional_properties,
          description: description,
        )
      end

      def self.ref(uri : String, description : String? = nil) : self
        new(ref: uri, description: description)
      end

      def self.component_ref(name : String, description : String? = nil) : self
        ref("#/components/schemas/#{name}", description: description)
      end

      def self.const_string(value : String, description : String? = nil) : self
        new(type: "string", const: JSON::Any.new(value), description: description)
      end

      def self.any(description : String? = nil) : self
        new(description: description)
      end

      def self.any_of(schemas : Array(Schema), description : String? = nil) : self
        new(any_of: schemas, description: description)
      end

      def self.one_of(schemas : Array(Schema), description : String? = nil) : self
        new(one_of: schemas, description: description)
      end

      # Returns an OpenAPI 3.1 / JSON Schema 2020-12 nullable representation of this schema.
      def nullable : self
        current_type = @type
        if @ref || @any_of || @one_of || current_type.nil?
          return Schema.any_of([self, Schema.null])
        end

        clone_with_type(nullable_type(current_type))
      end

      def clone_with(
        description : String? = @description,
        example : JSON::Any? = @example,
        deprecated : Bool? = @deprecated,
        enum_values : Array(JSON::Any)? = @enum_values,
        read_only : Bool? = @read_only,
        write_only : Bool? = @write_only,
        default_value : JSON::Any? = @default_value,
        format : String? = @format,
        minimum : (Int64 | Float64)? = @minimum,
        maximum : (Int64 | Float64)? = @maximum,
        min_length : Int32? = @min_length,
        max_length : Int32? = @max_length,
        pattern : String? = @pattern,
      ) : self
        Schema.new(
          type: @type,
          format: format,
          description: description,
          ref: @ref,
          const: @const,
          enum_values: enum_values,
          default_value: default_value,
          example: example,
          properties: @properties,
          required: @required,
          items: @items,
          additional_properties: @additional_properties,
          any_of: @any_of,
          one_of: @one_of,
          minimum: minimum,
          maximum: maximum,
          min_length: min_length,
          max_length: max_length,
          pattern: pattern,
          read_only: read_only,
          write_only: write_only,
          deprecated: deprecated,
        )
      end

      def type_label : String
        if ref_uri = @ref
          return ref_uri.split('/').last
        end
        if t = @type
          t.is_a?(Array) ? t.join(" | ") : t
        elsif @any_of
          "anyOf"
        elsif @one_of
          "oneOf"
        else
          "any"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          write_identity_fields(json)
          write_value_constraints(json)
          write_object_and_array_fields(json)
          write_composition_fields(json)
          write_annotation_fields(json)
        end
      end

      private def nullable_type(current : String | Array(String)) : String | Array(String)
        case current
        when String
          current == "null" ? current : [current, "null"]
        when Array(String)
          current.includes?("null") ? current : current + ["null"]
        else
          current
        end
      end

      private def clone_with_type(new_type : String | Array(String)) : self
        Schema.new(
          type: new_type,
          format: @format,
          description: @description,
          ref: @ref,
          const: @const,
          enum_values: @enum_values,
          default_value: @default_value,
          example: @example,
          properties: @properties,
          required: @required,
          items: @items,
          additional_properties: @additional_properties,
          any_of: @any_of,
          one_of: @one_of,
          minimum: @minimum,
          maximum: @maximum,
          min_length: @min_length,
          max_length: @max_length,
          pattern: @pattern,
          read_only: @read_only,
          write_only: @write_only,
          deprecated: @deprecated,
        )
      end

      private def write_identity_fields(json : JSON::Builder) : Nil
        if r = @ref
          json.field("$ref", r)
        end
        write_type_field(json)
        if fmt = @format
          json.field("format", fmt)
        end
        if c = @const
          json.field("const") { c.to_json(json) }
        end
        if vals = @enum_values
          json.field("enum") { vals.to_json(json) }
        end
      end

      private def write_type_field(json : JSON::Builder) : Nil
        case t = @type
        when String
          json.field("type", t)
        when Array(String)
          json.field("type") { t.to_json(json) }
        end
      end

      private def write_value_constraints(json : JSON::Builder) : Nil
        write_number_field(json, "minimum", @minimum)
        write_number_field(json, "maximum", @maximum)
        write_int_field(json, "minLength", @min_length)
        write_int_field(json, "maxLength", @max_length)
        if pat = @pattern
          json.field("pattern", pat)
        end
      end

      private def write_object_and_array_fields(json : JSON::Builder) : Nil
        if props = @properties
          json.field("properties") do
            json.object do
              props.each do |name, schema|
                json.field(name) { schema.to_json(json) }
              end
            end
          end
        end
        if req = @required
          json.field("required") { req.to_json(json) } unless req.empty?
        end
        if it = @items
          json.field("items") { it.to_json(json) }
        end
        write_additional_properties(json)
      end

      private def write_additional_properties(json : JSON::Builder) : Nil
        case ap = @additional_properties
        when Bool
          json.field("additionalProperties", ap)
        when Schema
          json.field("additionalProperties") { ap.to_json(json) }
        end
      end

      private def write_composition_fields(json : JSON::Builder) : Nil
        if any_list = @any_of
          json.field("anyOf") do
            json.array { any_list.each(&.to_json(json)) }
          end
        end
        if one_list = @one_of
          json.field("oneOf") do
            json.array { one_list.each(&.to_json(json)) }
          end
        end
      end

      private def write_annotation_fields(json : JSON::Builder) : Nil
        if desc = @description
          json.field("description", desc)
        end
        if d = @default_value
          json.field("default") { d.to_json(json) }
        end
        if ex = @example
          json.field("example") { ex.to_json(json) }
        end
        write_bool_field(json, "readOnly", @read_only)
        write_bool_field(json, "writeOnly", @write_only)
        write_bool_field(json, "deprecated", @deprecated)
      end

      private def write_number_field(json : JSON::Builder, key : String, val : (Int64 | Float64)?) : Nil
        return unless val
        json.field(key, val)
      end

      private def write_int_field(json : JSON::Builder, key : String, val : Int32?) : Nil
        return unless val
        json.field(key, val)
      end

      private def write_bool_field(json : JSON::Builder, key : String, val : Bool?) : Nil
        return if val.nil?
        json.field(key, val)
      end
    end
  end
end
