require "digest/sha256"
require "http"
require "./document"

module JSONAPI
  module Docs
    # Serves the OpenAPI 3.1 JSON specification and self-contained HTML documentation
    # directly from an `HTTP::Server` middleware pipeline.
    #
    # Mount this handler *before* `JSONAPI::MediaTypeHandler` when serving under the
    # same path prefix so browser `Accept: text/html` requests to the docs endpoint are
    # handled before JSON:API `406 Not Acceptable` negotiation runs.
    class Handler
      include HTTP::Handler

      getter spec_path : String
      getter docs_path : String?

      @spec_bytes : Bytes
      @spec_etag : String
      @cached_html_bytes : Bytes?
      @cached_html_etag : String?
      @document : Document
      @cache_control : String
      @csp_nonce : (String | Proc(HTTP::Server::Context, String?))?

      def initialize(
        @document : Document,
        @spec_path : String = "/openapi.json",
        @docs_path : String? = "/docs",
        pretty : Bool = false,
        @cache_control : String = "public, max-age=300",
        @csp_nonce : (String | Proc(HTTP::Server::Context, String?))? = nil,
      )
        spec_json = @document.to_openapi_json(pretty: pretty)
        @spec_bytes = spec_json.to_slice
        @spec_etag = %("#{Digest::SHA256.hexdigest(@spec_bytes)[0, 16]}")

        if !@docs_path.nil? && !@csp_nonce.is_a?(Proc)
          static_nonce = @csp_nonce.as?(String)
          html_bytes = @document.to_html(spec_url: @spec_path, csp_nonce: static_nonce).to_slice
          @cached_html_bytes = html_bytes
          @cached_html_etag = %("#{Digest::SHA256.hexdigest(html_bytes)[0, 16]}")
        end
      end

      def call(context : HTTP::Server::Context) : Nil
        method = context.request.method
        path = context.request.path

        if method == "GET" || method == "HEAD"
          if path == @spec_path
            serve_spec(context, head_only: method == "HEAD")
            return
          elsif (docs = @docs_path) && path == docs
            serve_html(context, head_only: method == "HEAD")
            return
          end
        end

        call_next(context)
      end

      private def serve_spec(context : HTTP::Server::Context, head_only : Bool) : Nil
        headers = context.response.headers
        headers["ETag"] = @spec_etag
        headers["Cache-Control"] = @cache_control

        if etag_matches?(context.request.headers["If-None-Match"]?, @spec_etag)
          context.response.status = HTTP::Status::NOT_MODIFIED
          return
        end

        write_payload(context, "application/openapi+json; charset=utf-8", @spec_bytes, head_only)
      end

      private def serve_html(context : HTTP::Server::Context, head_only : Bool) : Nil
        headers = context.response.headers
        headers["Cache-Control"] = @cache_control

        if (bytes = @cached_html_bytes) && (etag = @cached_html_etag)
          headers["ETag"] = etag
          if etag_matches?(context.request.headers["If-None-Match"]?, etag)
            context.response.status = HTTP::Status::NOT_MODIFIED
            return
          end
          write_payload(context, "text/html; charset=utf-8", bytes, head_only)
          return
        end

        bytes = render_dynamic_html(context)
        write_payload(context, "text/html; charset=utf-8", bytes, head_only)
      end

      private def render_dynamic_html(context : HTTP::Server::Context) : Bytes
        nonce = case provider = @csp_nonce
                when Proc(HTTP::Server::Context, String?)
                  provider.call(context)
                when String
                  provider
                end
        @document.to_html(spec_url: @spec_path, csp_nonce: nonce).to_slice
      end

      private def write_payload(
        context : HTTP::Server::Context,
        content_type : String,
        bytes : Bytes,
        head_only : Bool,
      ) : Nil
        response = context.response
        response.status = HTTP::Status::OK
        response.content_type = content_type
        response.content_length = bytes.size
        response.write(bytes) unless head_only
      end

      private def etag_matches?(if_none_match : String?, expected_etag : String) : Bool
        return false unless if_none_match
        return true if if_none_match.strip == "*"

        if_none_match.split(',').any? do |candidate|
          trimmed = candidate.strip
          trimmed == expected_etag || trimmed == "W/#{expected_etag}"
        end
      end
    end
  end
end
