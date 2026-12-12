require "json"
require "./schema"

module JSONAPI
  module Docs
    # Compile-time mapper from Crystal types to JSON Schema 2020-12 / OpenAPI 3.1 `Schema`.
    module TypeSchema
      # Maps a Crystal type `T` to its OpenAPI 3.1 schema (reading `JSON::Field` metadata for structs/classes).
      def self.for(type : T.class) : Schema forall T
        map_type(T, input_mode: false)
      end

      # Maps a Crystal `JSON::Serializable` input type `T` to an OpenAPI 3.1 schema,
      # honoring `ignore_deserialize` and treating fields with defaults as optional.
      def self.for_input(type : T.class) : Schema forall T
        map_type(T, input_mode: true)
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
