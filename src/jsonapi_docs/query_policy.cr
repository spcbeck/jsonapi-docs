require "jsonapi"
require "./endpoint"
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
      name : String,
      description : String? = nil,
      schema : Schema = Schema.string,
      example : String? = nil,
      required : Bool = false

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

      def initialize(
        includes : Enumerable(String) = [] of String,
        sorts : Enumerable(String) = [] of String,
        filters : Enumerable(String) | Hash(String, String) | Enumerable(FilterSpec) = [] of FilterSpec,
        fields : Hash(String, Array(String)) = {} of String => Array(String),
        @pagination : PaginationStyle = PaginationStyle::None,
        @strict_params : Bool = false,
        allowed_params : Enumerable(String)? = nil,
      )
        @includes = includes.to_a
        @sorts = sorts.to_a
        @filters = normalize_filters(filters)
        @fields = fields
        @allowed_params = allowed_params.try(&.to_a)
      end

      def paginated? : Bool
        @pagination != PaginationStyle::None
      end

      def filter_names : Array(String)
        @filters.map(&.name)
      end

      # Validates parsed request query parameters against this policy's allowlists.
      def validate!(query : JSONAPI::QueryParams) : JSONAPI::QueryParams
        query.validate!(
          allowed_includes: @includes.empty? ? nil : @includes,
          allowed_sorts: @sorts.empty? ? nil : @sorts,
          allowed_filters: @filters.empty? ? nil : filter_names,
          allowed_fields: @fields.empty? ? nil : @fields,
          strict_params: @strict_params,
          allowed_params: @allowed_params,
        )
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

      private def normalize_filters(
        raw : Enumerable(String) | Hash(String, String) | Enumerable(FilterSpec),
      ) : Array(FilterSpec)
        case raw
        when Hash(String, String)
          raw.map { |name, desc| FilterSpec.new(name: name, description: desc) }
        else
          raw.map do |item|
            item.is_a?(FilterSpec) ? item : FilterSpec.new(name: item)
          end
        end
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
        case @pagination
        when PaginationStyle::PageNumber
          params << page_int_param("page[number]", "1-based page number.", 1_i64)
          params << page_int_param("page[size]", "Number of items per page.", 20_i64)
        when PaginationStyle::Cursor
          params << ParameterSpec.new(
            name: "page[cursor]",
            location: "query",
            description: "Opaque pagination cursor.",
            schema: Schema.string,
          )
          params << page_int_param("page[size]", "Number of items per page.", 20_i64)
        when PaginationStyle::Offset
          params << ParameterSpec.new(
            name: "page[offset]",
            location: "query",
            description: "0-based item offset.",
            schema: Schema.integer(format: "int32", minimum: 0_i64),
          )
          params << page_int_param("page[limit]", "Maximum number of items to return.", 20_i64)
        when PaginationStyle::None
          # No pagination query parameters.
        end
      end

      private def page_int_param(name : String, description : String, example : Int64) : ParameterSpec
        schema = Schema.integer(format: "int32", minimum: 1_i64)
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
