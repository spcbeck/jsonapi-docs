require "jsonapi"
require "./endpoint"
require "./introspection"
require "./schema"

module JSONAPI
  module Docs
    # Pagination parameter convention used by an endpoint.
    enum PaginationStyle
      None
      PageNumber
      Cursor
      Offset
    end

    # Documentation metadata for a single `filter[...]` query parameter.
    record FilterSpec,
      name : String = "",
      description : String? = nil,
      schema : Schema = Schema.string,
      example : String? = nil,
      required : Bool = false

    alias FilterInput = Enumerable(String) |
                        Hash(String, String) |
                        Hash(String, FilterSpec) |
                        Hash(String, String | FilterSpec) |
                        Enumerable(FilterSpec)

    # Shared query parameter specification for both OpenAPI 3.1 generation and
    # runtime `JSONAPI::QueryParams#validate!` enforcement.
    class QueryPolicy
      getter includes : Array(String)
      getter sorts : Array(String)
      getter filters : Array(FilterSpec)
      getter fields : Hash(String, Array(String))
      getter pagination : PaginationStyle
      getter? strict_params : Bool
      getter allowed_params : Array(String)?
      getter default_page_size : Int32?
      getter max_page_size : Int32?

      # Builds a sparse-fieldset allowlist map from one or more `JSONAPI::Resource` classes.
      def self.fields_for(*resources : *T, include_relationships : Bool = true) : Hash(String, Array(String)) forall T
        fields_for_tuple(resources, include_relationships: include_relationships)
      end

      # :ditto:
      def self.fields_for(resources : Enumerable, include_relationships : Bool = true) : Hash(String, Array(String))
        result = {} of String => Array(String)
        resources.each do |klass|
          append_resource_fields(result, klass, include_relationships)
        end
        result
      end

      # :nodoc:
      def self.normalize_fields(
        fields : U,
        include_relationships : Bool = true,
      ) : Hash(String, Array(String)) forall U
        {% if U.union? %}
          {% for branch in U.union_types %}
            if fields.is_a?({{ branch }})
              return normalize_fields(fields, include_relationships)
            end
          {% end %}
          {} of String => Array(String)
        {% elsif U == Hash(String, Array(String)) %}
          fields
        {% elsif U < Tuple %}
          fields_for_tuple(fields, include_relationships: include_relationships)
        {% elsif U < Enumerable %}
          fields_for(fields, include_relationships: include_relationships)
        {% else %}
          result = {} of String => Array(String)
          append_resource_fields(result, fields, include_relationships)
          result
        {% end %}
      end

      # :nodoc:
      def self.fields_for_tuple(resources : Tuple(*T), include_relationships : Bool = true) : Hash(String, Array(String)) forall T
        result = {} of String => Array(String)
        {% for i in 0...T.size %}
          append_resource_fields(result, resources[{{ i }}], include_relationships)
        {% end %}
        result
      end

      private def self.append_resource_fields(
        result : Hash(String, Array(String)),
        klass : U,
        include_relationships : Bool,
      ) : Nil forall U
        {% if U.union? %}
          {% for branch in U.union_types %}
            if klass.is_a?({{ branch }})
              append_resource_fields(result, klass, include_relationships)
              return
            end
          {% end %}
        {% else %}
          type_name = Introspection.extract_type_name(klass)
          result[type_name] = Introspection.extract_field_names(klass, include_relationships: include_relationships)
        {% end %}
      end

      def initialize(
        includes : Enumerable(String) = [] of String,
        sorts : Enumerable(String) = [] of String,
        filters : FilterInput = [] of FilterSpec,
        fields = {} of String => Array(String),
        @pagination : PaginationStyle = PaginationStyle::None,
        @strict_params : Bool = false,
        allowed_params : Enumerable(String)? = nil,
        @default_page_size : Int32? = nil,
        @max_page_size : Int32? = nil,
        include_relationship_fields : Bool = true,
      )
        validate_page_size_bounds!
        @includes = includes.to_a
        @sorts = sorts.to_a
        @filters = normalize_filters(filters)
        @fields = self.class.normalize_fields(fields, include_relationship_fields)
        @allowed_params = allowed_params.try(&.to_a)
      end

      def paginated? : Bool
        @pagination != PaginationStyle::None
      end

      def filter_names : Array(String)
        @filters.map(&.name)
      end

      # Validates parsed request query parameters against this policy's allowlists
      # and pagination rules.
      def validate!(query : JSONAPI::QueryParams) : JSONAPI::QueryParams
        errors = [] of JSONAPI::ErrorObject
        begin
          query.validate!(
            allowed_includes: @includes,
            allowed_sorts: @sorts,
            allowed_filters: filter_names,
            allowed_fields: @fields,
            strict_params: @strict_params,
            allowed_params: @allowed_params,
          )
        rescue ex : JSONAPI::QueryParamError
          errors.concat(ex.errors)
        end

        validate_pagination(query, errors)
        raise JSONAPI::QueryParamError.new(errors) unless errors.empty?
        query
      end

      # Converts this policy into OpenAPI 3.1 query `ParameterSpec` entries.
      def to_parameters : Array(ParameterSpec)
        params = [] of ParameterSpec
        append_include_param(params)
        append_sort_param(params)
        append_field_params(params)
        append_filter_params(params)
        append_pagination_params(params)
        params
      end

      private def validate_page_size_bounds! : Nil
        if (default_size = @default_page_size) && default_size <= 0
          raise ArgumentError.new("default_page_size must be positive")
        end
        if (max_size = @max_page_size) && max_size <= 0
          raise ArgumentError.new("max_page_size must be positive")
        end
        if (default_size = @default_page_size) && (max_size = @max_page_size) && default_size > max_size
          raise ArgumentError.new("default_page_size (#{default_size}) cannot exceed max_page_size (#{max_size})")
        end
      end

      private def normalize_filters(raw : FilterInput) : Array(FilterSpec)
        case raw
        when Hash(String, String)
          raw.map { |name, desc| FilterSpec.new(name: name, description: desc) }
        when Hash(String, FilterSpec)
          raw.map { |name, spec| normalize_hash_filter(name, spec) }
        when Hash(String, String | FilterSpec)
          raw.map do |name, entry|
            entry.is_a?(String) ? FilterSpec.new(name: name, description: entry) : normalize_hash_filter(name, entry)
          end
        else
          raw.map do |item|
            item.is_a?(FilterSpec) ? item : FilterSpec.new(name: item)
          end
        end
      end

      private def normalize_hash_filter(key : String, spec : FilterSpec) : FilterSpec
        return spec unless spec.name.empty?

        FilterSpec.new(
          name: key,
          description: spec.description,
          schema: spec.schema,
          example: spec.example,
          required: spec.required,
        )
      end

      private def validate_pagination(query : JSONAPI::QueryParams, errors : Array(JSONAPI::ErrorObject)) : Nil
        return if query.page.empty?

        case @pagination
        when PaginationStyle::None
          query.page.each_key do |key|
            append_page_error(
              errors,
              key,
              "Unsupported Pagination Parameter",
              "Pagination is not supported on this endpoint",
            )
          end
        when PaginationStyle::PageNumber
          validate_page_keys(query.page, {"number", "size"}, errors)
          validate_page_int(query.page, "number", min: 1_i64, max: nil, errors: errors)
          validate_page_int(query.page, "size", min: 1_i64, max: @max_page_size.try(&.to_i64), errors: errors)
        when PaginationStyle::Cursor
          validate_page_keys(query.page, {"cursor", "size"}, errors)
          validate_page_int(query.page, "size", min: 1_i64, max: @max_page_size.try(&.to_i64), errors: errors)
        when PaginationStyle::Offset
          validate_page_keys(query.page, {"offset", "limit"}, errors)
          validate_page_int(query.page, "offset", min: 0_i64, max: nil, errors: errors)
          validate_page_int(query.page, "limit", min: 1_i64, max: @max_page_size.try(&.to_i64), errors: errors)
        end
      end

      private def validate_page_keys(
        page : Hash(String, String),
        allowed : Tuple(String, String),
        errors : Array(JSONAPI::ErrorObject),
      ) : Nil
        page.each_key do |key|
          next if key == allowed[0] || key == allowed[1]
          append_page_error(
            errors,
            key,
            "Unsupported Pagination Parameter",
            "Pagination parameter 'page[#{key}]' is not supported for this endpoint",
          )
        end
      end

      private def validate_page_int(
        page : Hash(String, String),
        key : String,
        min : Int64,
        max : Int64?,
        errors : Array(JSONAPI::ErrorObject),
      ) : Nil
        raw = page[key]?
        return unless raw

        value = raw.to_i64?(whitespace: false)
        if value.nil?
          append_page_error(
            errors,
            key,
            "Invalid Pagination Parameter",
            "Parameter 'page[#{key}]' must be a base-10 integer",
          )
          return
        end

        if value < min
          append_page_error(
            errors,
            key,
            "Invalid Pagination Parameter",
            "Parameter 'page[#{key}]' must be at least #{min}",
          )
        elsif max && value > max
          append_page_error(
            errors,
            key,
            "Invalid Pagination Parameter",
            "Parameter 'page[#{key}]' must be at most #{max}",
          )
        end
      end

      private def append_page_error(
        errors : Array(JSONAPI::ErrorObject),
        key : String,
        title : String,
        detail : String,
      ) : Nil
        errors << JSONAPI::ErrorObject.new(
          status: HTTP::Status::BAD_REQUEST,
          code: "invalid_page",
          title: title,
          detail: detail,
          source: JSONAPI::ErrorSource.new(parameter: "page[#{key}]"),
        )
      end

      private def append_include_param(params : Array(ParameterSpec)) : Nil
        return if @includes.empty?

        params << ParameterSpec.new(
          name: "include",
          location: "query",
          description: "Comma-separated relationship paths to include (#{@includes.join(", ")}).",
          schema: Schema.string(example: JSON::Any.new(@includes.first)),
        )
      end

      private def append_sort_param(params : Array(ParameterSpec)) : Nil
        return if @sorts.empty?

        sort_options = @sorts.flat_map { |field| [field, "-#{field}"] }
        params << ParameterSpec.new(
          name: "sort",
          location: "query",
          description: "Comma-separated sort fields; prefix with `-` for descending " \
                       "(#{sort_options.join(", ")}).",
          schema: Schema.string(example: JSON::Any.new("-#{@sorts.first}")),
        )
      end

      private def append_field_params(params : Array(ParameterSpec)) : Nil
        @fields.each do |type_name, allowed_fields|
          params << ParameterSpec.new(
            name: "fields[#{type_name}]",
            location: "query",
            description: "Comma-separated sparse fieldset for `#{type_name}` " \
                         "(#{allowed_fields.join(", ")}).",
            schema: Schema.string(example: JSON::Any.new(allowed_fields.join(","))),
          )
        end
      end

      private def append_filter_params(params : Array(ParameterSpec)) : Nil
        @filters.each do |filter|
          ex = filter.example.try { |v| JSON::Any.new(v) }
          schema = ex ? filter.schema.clone_with(example: ex) : filter.schema
          params << ParameterSpec.new(
            name: "filter[#{filter.name}]",
            location: "query",
            required: filter.required,
            description: filter.description || "Filter by `#{filter.name}`.",
            schema: schema,
          )
        end
      end

      private def append_pagination_params(params : Array(ParameterSpec)) : Nil
        size_default = @default_page_size.try(&.to_i64)
        size_max = @max_page_size.try(&.to_i64)
        size_example = size_default || (size_max ? Math.min(20_i64, size_max) : 20_i64)

        case @pagination
        when PaginationStyle::PageNumber
          params << page_int_param("page[number]", "1-based page number.", 1_i64, min: 1_i64)
          params << page_int_param(
            "page[size]",
            "Number of items per page.",
            size_example,
            min: 1_i64,
            max: size_max,
            default_value: size_default,
          )
        when PaginationStyle::Cursor
          params << ParameterSpec.new(
            name: "page[cursor]",
            location: "query",
            description: "Opaque pagination cursor.",
            schema: Schema.string,
          )
          params << page_int_param(
            "page[size]",
            "Number of items per page.",
            size_example,
            min: 1_i64,
            max: size_max,
            default_value: size_default,
          )
        when PaginationStyle::Offset
          params << ParameterSpec.new(
            name: "page[offset]",
            location: "query",
            description: "0-based item offset.",
            schema: Schema.integer(format: "int32", minimum: 0_i64),
          )
          params << page_int_param(
            "page[limit]",
            "Maximum number of items to return.",
            size_example,
            min: 1_i64,
            max: size_max,
            default_value: size_default,
          )
        when PaginationStyle::None
          # No pagination query parameters.
        end
      end

      private def page_int_param(
        name : String,
        description : String,
        example : Int64,
        min : Int64 = 1_i64,
        max : Int64? = nil,
        default_value : Int64? = nil,
      ) : ParameterSpec
        schema = Schema.integer(format: "int32", minimum: min, maximum: max)
        schema.default_value = JSON::Any.new(default_value) if default_value
        schema.example = JSON::Any.new(example)
        ParameterSpec.new(
          name: name,
          location: "query",
          description: description,
          schema: schema,
        )
      end
    end
  end
end
