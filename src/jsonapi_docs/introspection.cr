require "jsonapi"
require "./schema"
require "./type_schema"

module JSONAPI
  module Docs
    # Metadata for a single JSON:API attribute extracted from a `JSONAPI::Resource`.
    struct AttributeSpec
      property key : String
      property schema : Schema
      property description : String?
      property example : JSON::Any?
      property? deprecated : Bool

      def initialize(
        @key : String,
        @schema : Schema,
        @description : String? = nil,
        @example : JSON::Any? = nil,
        @deprecated : Bool = false,
      )
      end
    end

    # Metadata for a single JSON:API relationship extracted from a `JSONAPI::Resource`.
    struct RelationshipSpec
      property key : String
      property cardinality : Symbol
      property target_types : Array(String)
      property? nullable : Bool
      property description : String?
      property? include_links : Bool

      def initialize(
        @key : String,
        @cardinality : Symbol,
        @target_types : Array(String) = [] of String,
        @nullable : Bool = false,
        @description : String? = nil,
        @include_links : Bool = false,
      )
      end

      def to_one? : Bool
        @cardinality == :one
      end

      def to_many? : Bool
        @cardinality == :many
      end
    end

    # Extracted specification of a `JSONAPI::Resource`, customizable via DSL.
    class ResourceSpec
      getter type_name : String
      getter schema_prefix : String
      property description : String?
      getter attributes : Hash(String, AttributeSpec)
      getter relationships : Hash(String, RelationshipSpec)
      property? supports_lid : Bool
      property source_schema_name : String?

      def initialize(
        @type_name : String,
        @schema_prefix : String,
        @description : String? = nil,
        @attributes : Hash(String, AttributeSpec) = {} of String => AttributeSpec,
        @relationships : Hash(String, RelationshipSpec) = {} of String => RelationshipSpec,
        @supports_lid : Bool = false,
        @source_schema_name : String? = nil,
      )
      end

      # Customizes or defines an attribute on this resource spec.
      def attribute(
        name : String | Symbol,
        schema : Schema? = nil,
        description : String? = nil,
        enum enum_values : Array(String)? = nil,
        example : (String | Int32 | Int64 | Float64 | Bool | JSON::Any)? = nil,
        deprecated : Bool? = nil,
        format : String? = nil,
      ) : self
        key = name.to_s
        existing = @attributes[key]?
        resolved_schema = build_attr_schema(
          schema || existing.try(&.schema) || Schema.any,
          description: description,
          enum_values: enum_values,
          example: example,
          deprecated: deprecated,
          format: format,
        )
        @attributes[key] = AttributeSpec.new(
          key: key,
          schema: resolved_schema,
          description: description || existing.try(&.description),
          example: to_json_any(example) || existing.try(&.example),
          deprecated: deprecated.nil? ? (existing.try(&.deprecated?) || false) : deprecated,
        )
        self
      end

      # Customizes or overrides a relationship on this resource spec.
      def relationship(
        name : String | Symbol,
        target : T.class,
        cardinality : Symbol? = nil,
        nullable : Bool? = nil,
        description : String? = nil,
        include_links : Bool? = nil,
      ) : self forall T
        target_type = Introspection.extract_type_name(T)
        relationship(
          name,
          targets: [target_type],
          cardinality: cardinality,
          nullable: nullable,
          description: description,
          include_links: include_links,
        )
      end

      # Customizes a relationship using explicit JSON:API `type` strings.
      def relationship(
        name : String | Symbol,
        targets : Array(String)? = nil,
        cardinality : Symbol? = nil,
        nullable : Bool? = nil,
        description : String? = nil,
        include_links : Bool? = nil,
      ) : self
        key = name.to_s
        existing = @relationships[key]?
        resolved_cardinality = cardinality || existing.try(&.cardinality) || :one
        resolved_targets = targets || existing.try(&.target_types) || [] of String
        resolved_nullable = nullable.nil? ? (existing.try(&.nullable?) || false) : nullable
        resolved_links = include_links.nil? ? (existing.try(&.include_links?) || false) : include_links

        @relationships[key] = RelationshipSpec.new(
          key: key,
          cardinality: resolved_cardinality,
          target_types: resolved_targets,
          nullable: resolved_nullable,
          description: description || existing.try(&.description),
          include_links: resolved_links,
        )
        self
      end

      private def build_attr_schema(
        base : Schema,
        description : String?,
        enum_values : Array(String)?,
        example : (String | Int32 | Int64 | Float64 | Bool | JSON::Any)?,
        deprecated : Bool?,
        format : String?,
      ) : Schema
        enum_json = enum_values.try(&.map { |v| JSON::Any.new(v) })
        updated = base.clone_with(
          description: description || base.description,
          example: to_json_any(example) || base.example,
          deprecated: deprecated.nil? ? base.deprecated : deprecated,
          enum_values: enum_json || base.enum_values,
        )
        updated.format = format if format
        updated
      end

      private def to_json_any(value : (String | Int32 | Int64 | Float64 | Bool | JSON::Any)?) : JSON::Any?
        case value
        when Nil       then nil
        when JSON::Any then value
        when Int32     then JSON::Any.new(value.to_i64)
        else                JSON::Any.new(value)
        end
      end
    end

    # Compile-time introspection helpers for `JSONAPI::Resource` classes and structs.
    module Introspection
      # Extracts the JSON:API `type` string for a resource class at compile time.
      def self.extract_type_name(klass : T.class) : String forall T
        {% begin %}
          {% if T.has_constant?("JSONAPI_TYPE") %}
            {{ T.constant("JSONAPI_TYPE") }}.to_s
          {% else %}
            {% type_method = T.methods.find { |method| method.name == "jsonapi_type" } %}
            {% unless type_method %}
              {% for anc in T.ancestors %}
                {% unless type_method %}
                  {% type_method = anc.methods.find { |method| method.name == "jsonapi_type" } %}
                {% end %}
              {% end %}
            {% end %}
            {% if type_method && type_method.body.is_a?(StringLiteral) %}
              {{ type_method.body }}
            {% else %}
              {{ T.name.stringify.split("::").last.underscore }}
            {% end %}
          {% end %}
        {% end %}
      end

      # Derives a clean PascalCase schema name prefix from a resource class name.
      def self.default_schema_prefix(klass : T.class) : String forall T
        {% begin %}
          {% raw = T.name.stringify.split("::").last %}
          {% if raw.ends_with?("Resource") && raw.size > 8 %}
            {{ raw[0...-8] }}
          {% else %}
            {{ raw }}
          {% end %}
        {% end %}
      end

      # Extracts all JSON:API field names (attributes and optionally relationships)
      # declared on a `JSONAPI::Resource` class at compile time.
      def self.extract_field_names(
        klass : T.class,
        include_relationships : Bool = true,
      ) : Array(String) forall T
        names = [] of String
        {% begin %}
          {% if T.has_constant?("JSONAPI_ATTRS") %}
            {% for pair in T.constant("JSONAPI_ATTRS") %}
              names << {{ pair[0] }}
            {% end %}
          {% end %}
          if include_relationships
            {% if T.has_constant?("JSONAPI_RELS") %}
              {% for rel in T.constant("JSONAPI_RELS") %}
                names << {{ rel[0] }}
              {% end %}
            {% end %}
          end
        {% end %}
        names
      end

      # Extracts a full `ResourceSpec` from a `JSONAPI::Resource` implementation.
      def self.extract_resource(
        klass : T.class,
        type : String? = nil,
        schema_name : String? = nil,
        description : String? = nil,
      ) : ResourceSpec forall T
        type_name = type || extract_type_name(T)
        prefix = schema_name || default_schema_prefix(T)
        attributes = extract_attributes(T)
        relationships = extract_relationships(T)
        supports_lid = detect_lid_support(T)

        ResourceSpec.new(
          type_name: type_name,
          schema_prefix: prefix,
          description: description,
          attributes: attributes,
          relationships: relationships,
          supports_lid: supports_lid,
        )
      end

      # :nodoc:
      def self.detect_lid_support(klass : T.class) : Bool forall T
        {% begin %}
          {% lid_method = T.methods.find { |method| method.name == "jsonapi_lid" } %}
          {{ !lid_method.nil? }}
        {% end %}
      end

      # :nodoc:
      def self.extract_attributes(klass : T.class) : Hash(String, AttributeSpec) forall T
        result = {} of String => AttributeSpec
        {% begin %}
          {% if T.has_constant?("JSONAPI_ATTRS") %}
            {% for pair in T.constant("JSONAPI_ATTRS") %}
              {% key = pair[0] %}
              {% getter_name = pair[1] %}
              {% ivar = T.instance_vars.find { |var| var.name.stringify == getter_name } %}
              {% if ivar %}
                attr_schema = TypeSchema.for({{ ivar.type }})
              {% else %}
                {% method = T.methods.find { |meth| meth.name == getter_name } %}
                {% if method && method.return_type %}
                  attr_schema = TypeSchema.for({{ method.return_type.resolve }})
                {% else %}
                  attr_schema = Schema.any
                {% end %}
              {% end %}
              result[{{ key }}] = AttributeSpec.new(key: {{ key }}, schema: attr_schema)
            {% end %}
          {% end %}
        {% end %}
        result
      end

      # :nodoc:
      def self.extract_relationships(klass : T.class) : Hash(String, RelationshipSpec) forall T
        result = {} of String => RelationshipSpec
        {% begin %}
          {% if T.has_constant?("JSONAPI_RELS") %}
            {% for rel in T.constant("JSONAPI_RELS") %}
              {% key = rel[0] %}
              {% getter_name = rel[1] %}
              {% kind = rel[2] %}
              {% ivar = T.instance_vars.find { |var| var.name.stringify == getter_name } %}
              {% if ivar %}
                spec = build_relationship_spec({{ key }}, {{ kind }}, {{ ivar.type }})
              {% else %}
                {% method = T.methods.find { |meth| meth.name == getter_name } %}
                {% if method && method.return_type %}
                  spec = build_relationship_spec({{ key }}, {{ kind }}, {{ method.return_type.resolve }})
                {% else %}
                  spec = RelationshipSpec.new(key: {{ key }}, cardinality: {{ kind }})
                {% end %}
              {% end %}
              result[{{ key }}] = spec
            {% end %}
          {% end %}
        {% end %}
        result
      end

      # :nodoc:
      def self.build_relationship_spec(
        key : String,
        cardinality : Symbol,
        target_type : U.class,
      ) : RelationshipSpec forall U
        targets = [] of String
        is_nullable = false
        {% begin %}
          {% if U.nilable? %}
            is_nullable = true
          {% end %}
          collect_target_types(U, targets)
        {% end %}
        RelationshipSpec.new(
          key: key,
          cardinality: cardinality,
          target_types: targets.uniq,
          nullable: is_nullable,
        )
      end

      # :nodoc:
      def self.collect_target_types(target_type : U.class, targets : Array(String)) : Nil forall U
        {% begin %}
          {% if U == Nil || U == JSONAPI::ResourceRef || U == JSONAPI::Relationship %}
            # Linkage/wrapper types do not identify a concrete target resource type.
          {% elsif U.union? %}
            {% for branch in U.union_types %}
              collect_target_types({{ branch }}, targets)
            {% end %}
          {% elsif U < Enumerable %}
            {% if U.type_vars.size > 0 %}
              collect_target_types({{ U.type_vars.first }}, targets)
            {% end %}
          {% elsif U < JSONAPI::Resource %}
            targets << extract_type_name(U)
          {% end %}
        {% end %}
      end
    end
  end
end
