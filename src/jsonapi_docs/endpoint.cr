require "json"
require "./schema"

module JSONAPI
  module Docs
    # OpenAPI `Server` entry.
    record Server, url : String, description : String? = nil do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("url", @url)
          if desc = @description
            json.field("description", desc)
          end
        end
      end
    end

    # OpenAPI `Tag` metadata entry.
    record Tag, name : String, description : String? = nil do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("name", @name)
          if desc = @description
            json.field("description", desc)
          end
        end
      end
    end

    # OpenAPI `Contact` metadata.
    record Contact, name : String? = nil, url : String? = nil, email : String? = nil do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("name", @name) if @name
          json.field("url", @url) if @url
          json.field("email", @email) if @email
        end
      end
    end

    # OpenAPI `License` metadata.
    record License, name : String, url : String? = nil do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("name", @name)
          json.field("url", @url) if @url
        end
      end
    end

    # OpenAPI `SecurityScheme` component entry.
    record SecurityScheme,
      type : String,
      scheme : String? = nil,
      bearer_format : String? = nil,
      name : String? = nil,
      location : String? = nil,
      description : String? = nil do
      def self.bearer(bearer_format : String? = "JWT", description : String? = nil) : self
        new(type: "http", scheme: "bearer", bearer_format: bearer_format, description: description)
      end

      def self.api_key(name : String, location : String = "header", description : String? = nil) : self
        new(type: "apiKey", name: name, location: location, description: description)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("type", @type)
          json.field("scheme", @scheme) if @scheme
          json.field("bearerFormat", @bearer_format) if @bearer_format
          json.field("name", @name) if @name
          json.field("in", @location) if @location
          json.field("description", @description) if @description
        end
      end
    end

    # OpenAPI `Parameter` object (`path`, `query`, or `header`).
    record ParameterSpec,
      name : String,
      location : String = "query",
      required : Bool = false,
      description : String? = nil,
      schema : Schema = Schema.string do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("name", @name)
          json.field("in", @location)
          json.field("required", true) if @required || @location == "path"
          if desc = @description
            json.field("description", desc)
          end
          json.field("schema") { @schema.to_json(json) }
        end
      end
    end

    # OpenAPI `RequestBody` object.
    record RequestBodySpec,
      schema : Schema,
      description : String? = nil,
      required : Bool = true,
      media_type : String = JSONAPI::MEDIA_TYPE do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          if desc = @description
            json.field("description", desc)
          end
          json.field("required", @required)
          json.field("content") do
            json.object do
              json.field(@media_type) do
                json.object do
                  json.field("schema") { @schema.to_json(json) }
                end
              end
            end
          end
        end
      end
    end

    # OpenAPI `Header` object (used on `ResponseSpec#headers`).
    record HeaderSpec,
      description : String? = nil,
      schema : Schema = Schema.string,
      required : Bool = false,
      deprecated : Bool = false do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          if desc = @description
            json.field("description", desc)
          end
          json.field("required", true) if @required
          json.field("deprecated", true) if @deprecated
          json.field("schema") { @schema.to_json(json) }
        end
      end
    end

    # OpenAPI `Response` object.
    record ResponseSpec,
      status : Int32,
      description : String,
      schema : Schema? = nil,
      media_type : String = JSONAPI::MEDIA_TYPE,
      headers : Hash(String, HeaderSpec) = {} of String => HeaderSpec do
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field("description", @description)
          unless @headers.empty?
            json.field("headers") do
              json.object do
                @headers.each do |name, header|
                  json.field(name) { header.to_json(json) }
                end
              end
            end
          end
          if s = @schema
            json.field("content") do
              json.object do
                json.field(@media_type) do
                  json.object do
                    json.field("schema") { s.to_json(json) }
                  end
                end
              end
            end
          end
        end
      end
    end

    # Single HTTP method operation at a normalized OpenAPI path.
    class OperationSpec
      PATH_PARAM_PATTERN = /\{([^{}]+)\}/

      getter method : String
      getter path : String
      getter summary : String?
      getter description : String?
      getter operation_id : String?
      getter tags : Array(String)
      getter parameters : Array(ParameterSpec)
      getter request_body : RequestBodySpec?
      getter responses : Array(ResponseSpec)
      getter security : Array(String)
      getter? deprecated : Bool

      def initialize(
        method : String,
        @path : String,
        @summary : String? = nil,
        @description : String? = nil,
        @operation_id : String? = nil,
        @tags : Array(String) = [] of String,
        parameters : Array(ParameterSpec) = [] of ParameterSpec,
        @request_body : RequestBodySpec? = nil,
        @responses : Array(ResponseSpec) = [] of ResponseSpec,
        @security : Array(String) = [] of String,
        @deprecated : Bool = false,
      )
        @method = method.downcase
        @parameters = merge_path_parameters(@path, parameters)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          write_scalar_fields(json)
          write_parameter_fields(json)
          write_payload_fields(json)
        end
      end

      private def merge_path_parameters(
        path : String,
        explicit : Array(ParameterSpec),
      ) : Array(ParameterSpec)
        merged = [] of ParameterSpec
        seen_path = Set(String).new

        explicit.each do |param|
          seen_path << param.name if param.location == "path"
          merged << param
        end

        auto_params = [] of ParameterSpec
        path.scan(PATH_PARAM_PATTERN) do |match|
          param_name = match[1]
          next if seen_path.includes?(param_name)
          seen_path << param_name
          auto_params << ParameterSpec.new(
            name: param_name,
            location: "path",
            required: true,
            description: "Resource identifier `#{param_name}`.",
            schema: Schema.string,
          )
        end

        auto_params + merged
      end

      private def write_scalar_fields(json : JSON::Builder) : Nil
        json.field("tags") { @tags.to_json(json) } unless @tags.empty?
        json.field("summary", @summary) if @summary
        json.field("description", @description) if @description
        json.field("operationId", @operation_id) if @operation_id
        json.field("deprecated", true) if @deprecated
      end

      private def write_parameter_fields(json : JSON::Builder) : Nil
        return if @parameters.empty?

        json.field("parameters") do
          json.array { @parameters.each(&.to_json(json)) }
        end
      end

      private def write_payload_fields(json : JSON::Builder) : Nil
        if body = @request_body
          json.field("requestBody") { body.to_json(json) }
        end
        json.field("responses") do
          json.object do
            @responses.each do |resp|
              json.field(resp.status.to_s) { resp.to_json(json) }
            end
          end
        end
        write_security_field(json)
      end

      private def write_security_field(json : JSON::Builder) : Nil
        return if @security.empty?

        json.field("security") do
          json.array do
            @security.each do |scheme_name|
              json.object do
                json.field(scheme_name) { json.array { } }
              end
            end
          end
        end
      end
    end
  end
end
