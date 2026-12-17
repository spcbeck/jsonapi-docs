require "json"
require "./schema"

module JSONAPI
  module Docs
    # Annotation for documenting fields on `JSON::Serializable` input/meta structs.
    annotation Field; end

    # DSL builder for customizing properties and required fields on a `Schema` derived
    # from a `JSON::Serializable` struct.
    class InputSchemaBuilder
      getter schema : Schema

      def initialize(@schema : Schema)
      end

      # Customizes or defines a field on the wrapped object schema.
      def field(
        name : String | Symbol,
        schema : Schema? = nil,
        description : String? = nil,
        enum enum_values : (Array(String) | Array(JSON::Any))? = nil,
        example : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)? = nil,
        default : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)? = nil,
        deprecated : Bool? = nil,
        format : String? = nil,
        minimum : (Int32 | Int64 | Float32 | Float64)? = nil,
        maximum : (Int32 | Int64 | Float32 | Float64)? = nil,
        min_length : Int32? = nil,
        max_length : Int32? = nil,
        pattern : String? = nil,
        read_only : Bool? = nil,
        write_only : Bool? = nil,
        required : Bool? = nil,
      ) : self
        key = name.to_s
        props = @schema.properties ||= {} of String => Schema
        base = schema || props[key]? || Schema.any
        props[key] = apply_field_overrides(
          base,
          description: description,
          enum_values: enum_values,
          example: example,
          default: default,
          deprecated: deprecated,
          format: format,
          minimum: minimum,
          maximum: maximum,
          min_length: min_length,
          max_length: max_length,
          pattern: pattern,
          read_only: read_only,
          write_only: write_only,
        )
        update_required(key, required)
        self
      end

      # Alias for `field` matching `ResourceSpec#attribute`.
      def attribute(
        name : String | Symbol,
        schema : Schema? = nil,
        description : String? = nil,
        enum enum_values : (Array(String) | Array(JSON::Any))? = nil,
        example : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)? = nil,
        default : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)? = nil,
        deprecated : Bool? = nil,
        format : String? = nil,
        minimum : (Int32 | Int64 | Float32 | Float64)? = nil,
        maximum : (Int32 | Int64 | Float32 | Float64)? = nil,
        min_length : Int32? = nil,
        max_length : Int32? = nil,
        pattern : String? = nil,
        read_only : Bool? = nil,
        write_only : Bool? = nil,
        required : Bool? = nil,
      ) : self
        field(
          name,
          schema: schema,
          description: description,
          enum: enum_values,
          example: example,
          default: default,
          deprecated: deprecated,
          format: format,
          minimum: minimum,
          maximum: maximum,
          min_length: min_length,
          max_length: max_length,
          pattern: pattern,
          read_only: read_only,
          write_only: write_only,
          required: required,
        )
      end

      private def apply_field_overrides(
        base : Schema,
        description : String?,
        enum_values : (Array(String) | Array(JSON::Any))?,
        example : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)?,
        default : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)?,
        deprecated : Bool?,
        format : String?,
        minimum : (Int32 | Int64 | Float32 | Float64)?,
        maximum : (Int32 | Int64 | Float32 | Float64)?,
        min_length : Int32?,
        max_length : Int32?,
        pattern : String?,
        read_only : Bool?,
        write_only : Bool?,
      ) : Schema
        enum_json = case enum_values
                    when Array(String)    then enum_values.map { |v| JSON::Any.new(v) }
                    when Array(JSON::Any) then enum_values
                    else                       base.enum_values
                    end

        updated = base.clone_with(
          description: pick_value(description, base.description),
          example: TypeSchema.to_json_any(example) || base.example,
          default_value: TypeSchema.to_json_any(default) || base.default_value,
          deprecated: pick_value(deprecated, base.deprecated),
          enum_values: enum_json,
          read_only: pick_value(read_only, base.read_only),
          write_only: pick_value(write_only, base.write_only),
        )
        updated.clone_with(
          format: pick_value(format, base.format),
          minimum: TypeSchema.to_schema_number(minimum) || base.minimum,
          maximum: TypeSchema.to_schema_number(maximum) || base.maximum,
          min_length: pick_value(min_length, base.min_length),
          max_length: pick_value(max_length, base.max_length),
          pattern: pick_value(pattern, base.pattern),
        )
      end

      private def pick_value(override, fallback)
        override.nil? ? fallback : override
      end

      private def update_required(key : String, required : Bool?) : Nil
        return if required.nil?

        if required
          req = @schema.required ||= [] of String
          req << key unless req.includes?(key)
        elsif req = @schema.required
          req.delete(key)
        end
      end
    end

    # Compile-time mapper from Crystal types to JSON Schema 2020-12 / OpenAPI 3.1 `Schema`.
    module TypeSchema
      # Maps a Crystal type `T` to its OpenAPI 3.1 schema (reading `JSON::Field` and
      # `JSONAPI::Docs::Field` metadata for structs/classes).
      def self.for(type : T.class) : Schema forall T
        map_type(T, input_mode: false)
      end

      # Maps and customizes a Crystal type `T` via an `InputSchemaBuilder` block.
      def self.for(type : T.class, & : InputSchemaBuilder ->) : Schema forall T
        schema = self.for(T)
        yield InputSchemaBuilder.new(schema)
        schema
      end

      # Maps a Crystal `JSON::Serializable` input type `T` to an OpenAPI 3.1 schema,
      # honoring `ignore_deserialize` and treating fields with defaults as optional.
      def self.for_input(type : T.class) : Schema forall T
        map_type(T, input_mode: true)
      end

      # Maps and customizes a Crystal `JSON::Serializable` input type `T` via an
      # `InputSchemaBuilder` block.
      def self.for_input(type : T.class, & : InputSchemaBuilder ->) : Schema forall T
        schema = for_input(T)
        yield InputSchemaBuilder.new(schema)
        schema
      end

      # :nodoc:
      def self.to_json_any(
        value : (String | Int32 | Int64 | Float32 | Float64 | Bool | JSON::Any)?,
      ) : JSON::Any?
        case value
        when Nil       then nil
        when JSON::Any then value
        when Int32     then JSON::Any.new(value.to_i64)
        when Float32   then JSON::Any.new(value.to_f64)
        else                JSON::Any.new(value)
        end
      end

      # :nodoc:
      def self.to_schema_number(value : (Int32 | Int64 | Float32 | Float64)?) : (Int64 | Float64)?
        case value
        when Nil     then nil
        when Int32   then value.to_i64
        when Float32 then value.to_f64
        else              value
        end
      end

      # :nodoc:
      def self.map_type(type : T.class, input_mode : Bool) : Schema forall T
        {% begin %}
          {% if T == Nil %}
            Schema.null
          {% elsif T.union? %}
            {% non_nil = T.union_types.reject { |member| member == Nil } %}
            {% if non_nil.size == 1 %}
              map_type({{ non_nil.first }}, input_mode).nullable
            {% else %}
              schemas = [] of Schema
              {% for u in non_nil %}
                schemas << map_type({{ u }}, input_mode)
              {% end %}
              {% if T.nilable? %}
                schemas << Schema.null
              {% end %}
              Schema.any_of(schemas)
            {% end %}
          {% elsif T == Bool %}
            Schema.boolean
          {% elsif T == String %}
            Schema.string
          {% elsif T == Char %}
            Schema.string(min_length: 1, max_length: 1)
          {% elsif T == Int8 || T == Int16 || T == Int32 %}
            Schema.integer(format: "int32")
          {% elsif T == Int64 || T == Int128 %}
            Schema.integer(format: "int64")
          {% elsif T == UInt8 || T == UInt16 || T == UInt32 %}
            Schema.integer(format: "int32", minimum: 0_i64)
          {% elsif T == UInt64 || T == UInt128 %}
            Schema.integer(format: "int64", minimum: 0_i64)
          {% elsif T == Float32 %}
            Schema.number(format: "float")
          {% elsif T == Float64 %}
            Schema.number(format: "double")
          {% elsif T == Time %}
            Schema.string(format: "date-time")
          {% elsif T == JSON::Any %}
            Schema.any
          {% elsif T.stringify == "UUID" %}
            Schema.string(format: "uuid")
          {% elsif T.stringify == "URI" %}
            Schema.string(format: "uri")
          {% elsif T < Enum %}
            {% if T.annotation(Flags) %}
              Schema.integer
            {% else %}
              enum_vals = [] of JSON::Any
              {% for member in T.constants %}
                enum_vals << JSON::Any.new({{ member.stringify.underscore }})
              {% end %}
              Schema.string(enum_values: enum_vals)
            {% end %}
          {% elsif T < Array || T < Set || T < Deque %}
            {% elem = T.type_vars.first %}
            Schema.array(items: map_type({{ elem }}, input_mode))
          {% elsif T < Hash %}
            {% val_type = T.type_vars[1] %}
            Schema.object(additional_properties: map_type({{ val_type }}, input_mode))
          {% elsif T < JSON::Serializable %}
            map_serializable(T, input_mode)
          {% else %}
            Schema.any
          {% end %}
        {% end %}
      end

      # :nodoc:
      def self.map_serializable(type : T.class, input_mode : Bool) : Schema forall T
        {% begin %}
          properties = {} of String => Schema
          required = [] of String
          {% for ivar in T.instance_vars %}
            {% ann = ivar.annotation(JSON::Field) %}
            {% ignore = ann && ann[:ignore] %}
            {% ignore_ser = ann && ann[:ignore_serialize] %}
            {% ignore_deser = ann && ann[:ignore_deserialize] %}
            {% unless ignore %}
              skip = input_mode ? {{ !!ignore_deser }} : {{ !!ignore_ser }}
              unless skip
                {% json_key = (ann && ann[:key]) ? ann[:key].id.stringify : ivar.name.stringify %}
                {% ivar_type = ivar.type %}
                {% if ivar_type == T %}
                  prop_schema = Schema.object
                {% else %}
                  prop_schema = map_type({{ ivar_type }}, input_mode)
                {% end %}
                {% doc_ann = ivar.annotation(JSONAPI::Docs::Field) %}
                {% if doc_ann %}
                  prop_schema = prop_schema.clone_with(
                    {% if doc_ann[:description] != nil %}description: {{ doc_ann[:description] }},{% end %}
                    {% if doc_ann[:format] != nil %}format: {{ doc_ann[:format] }},{% end %}
                    {% if doc_ann[:example] != nil %}example: JSONAPI::Docs::TypeSchema.to_json_any({{ doc_ann[:example] }}),{% end %}
                    {% if doc_ann[:default] != nil %}default_value: JSONAPI::Docs::TypeSchema.to_json_any({{ doc_ann[:default] }}),{% end %}
                    {% if doc_ann[:minimum] != nil %}minimum: JSONAPI::Docs::TypeSchema.to_schema_number({{ doc_ann[:minimum] }}),{% end %}
                    {% if doc_ann[:maximum] != nil %}maximum: JSONAPI::Docs::TypeSchema.to_schema_number({{ doc_ann[:maximum] }}),{% end %}
                    {% if doc_ann[:min_length] != nil %}min_length: {{ doc_ann[:min_length] }}.to_i32,{% end %}
                    {% if doc_ann[:max_length] != nil %}max_length: {{ doc_ann[:max_length] }}.to_i32,{% end %}
                    {% if doc_ann[:pattern] != nil %}pattern: {{ doc_ann[:pattern] }},{% end %}
                    {% if doc_ann[:deprecated] != nil %}deprecated: {{ doc_ann[:deprecated] }},{% end %}
                    {% if doc_ann[:read_only] != nil %}read_only: {{ doc_ann[:read_only] }},{% end %}
                    {% if doc_ann[:write_only] != nil %}write_only: {{ doc_ann[:write_only] }},{% end %}
                    {% if doc_ann[:enum] != nil %}
                      enum_values: begin
                        vals = [] of JSON::Any
                        {% for item in doc_ann[:enum] %}
                          if json_val = JSONAPI::Docs::TypeSchema.to_json_any({{ item }})
                            vals << json_val
                          end
                        {% end %}
                        vals
                      end,
                    {% end %}
                  )
                {% end %}
                properties[{{ json_key }}] = prop_schema
                {% if !ivar_type.nilable? && !ivar.has_default_value? %}
                  required << {{ json_key }}
                {% end %}
              end
            {% end %}
          {% end %}
          Schema.object(properties: properties, required: required.empty? ? nil : required)
        {% end %}
      end
    end
  end
end
