require "json"
require "jsonapi"

module JSONAPI
  module Docs
    # Overall JSON:API specification compliance level observed on a service.
    enum ComplianceLevel
      Strict
      MinorQuirk
      Partial

      def label : String
        case self
        when Strict     then "Strict"
        when MinorQuirk then "Minor Quirk"
        else                 "Partial"
        end
      end

      def css_class : String
        case self
        when Strict     then "c-strict"
        when MinorQuirk then "c-quirk"
        else                 "c-partial"
        end
      end
    end

    # Audited JSON:API spec-compliance summary for a documented service.
    record ComplianceInfo,
      level : ComplianceLevel,
      spec_version : String? = nil,
      content_type : String? = nil,
      notes : Array(String) = [] of String

    # Audits HTTP `Content-Type`, sampled JSON:API payloads, and query parameters
    # against core JSON:API v1.0 / v1.1 rules (§6.2, §7.2, §9.5).
    module ComplianceAuditor
      BARE_RESERVED_PARAM = /\A[a-z_]+\z/

      def self.audit(
        content_type : String?,
        raw_bodies : Array(String),
        queries : Array(String) = [] of String,
        rejected_jsonapi_accept : Bool = false,
      ) : ComplianceInfo
        notes = [] of String
        has_partial = false
        has_quirk = false

        ct_partial, ct_quirk = check_content_type(content_type, rejected_jsonapi_accept, notes)
        has_partial ||= ct_partial
        has_quirk ||= ct_quirk

        spec_version, body_partial = check_payloads(raw_bodies, notes)
        has_partial ||= body_partial

        query_partial = check_queries(queries, notes)
        has_partial ||= query_partial

        level = if has_partial
                  ComplianceLevel::Partial
                elsif has_quirk
                  ComplianceLevel::MinorQuirk
                else
                  ComplianceLevel::Strict
                end

        if notes.empty?
          notes << "Passes checked JSON:API media type, resource, and query parameter rules."
        end

        ComplianceInfo.new(
          level: level,
          spec_version: spec_version,
          content_type: content_type,
          notes: notes,
        )
      end

      # Audits an OpenAPI-loaded `Document` statically based on declared media types and resource schemas.
      def self.audit_document(doc : Document) : ComplianceInfo
        notes = [] of String
        media_types = doc.operations.flat_map(&.responses.select(&.schema).map(&.media_type)).uniq!

        if !media_types.empty? && !media_types.includes?(JSONAPI::MEDIA_TYPE)
          notes << "OpenAPI spec declares `#{media_types.join("`, `")}` instead of `#{JSONAPI::MEDIA_TYPE}` (§6.2)."
        end

        reserved_attr = doc.resources.each_value.any? do |res|
          res.attributes.has_key?("id") || res.attributes.has_key?("type")
        end
        if reserved_attr
          notes << "Uses reserved attribute name (`id` or `type`) inside `attributes` (§7.2.2.1)."
        end

        overlap = doc.resources.each_value.any? do |res|
          !(res.attributes.keys & res.relationships.keys).empty?
        end
        if overlap
          notes << "Shares field names across both `attributes` and `relationships` (§7.2.2.2)."
        end

        if notes.empty?
          ComplianceInfo.new(
            level: ComplianceLevel::Strict,
            notes: ["OpenAPI spec declares `#{JSONAPI::MEDIA_TYPE}` and passes checked JSON:API schema rules."],
          )
        else
          ComplianceInfo.new(level: ComplianceLevel::Partial, notes: notes)
        end
      end

      private def self.check_content_type(
        content_type : String?,
        rejected_accept : Bool,
        notes : Array(String),
      ) : {Bool, Bool}
        partial = false
        quirk = false

        if rejected_accept
          notes << "Rejects `Accept: application/vnd.api+json` with `406 Not Acceptable` (§6.2)."
          partial = true
        end

        if content_type.nil? || content_type.empty?
          notes << "Response omits `Content-Type` header (§6.2)."
          return {true, quirk}
        end

        parts = content_type.split(';').map(&.strip)
        media = parts.first.downcase
        if media != JSONAPI::MEDIA_TYPE
          notes << "Responds with `Content-Type: #{content_type}` instead of `#{JSONAPI::MEDIA_TYPE}` (§6.2)."
          return {true, quirk}
        end

        disallowed = parts[1..].compact_map do |param|
          key = param.split('=', 2).first.strip.downcase
          next if key.empty? || key == "ext" || key == "profile"
          param
        end
        unless disallowed.empty?
          notes << "Includes disallowed parameter(s) `#{disallowed.join("; ")}` on `#{JSONAPI::MEDIA_TYPE}` (§6.2)."
          quirk = true
        end

        {partial, quirk}
      end

      private def self.check_payloads(
        raw_bodies : Array(String),
        notes : Array(String),
      ) : {String?, Bool}
        spec_version : String? = nil
        flags = {non_string_id: false, reserved_attr: false, overlap: false}

        raw_bodies.each do |raw|
          doc = JSON.parse(raw)
          spec_version ||= doc["jsonapi"]?.try(&.["version"]?.try(&.as_s?))
          flags = inspect_doc_resources(doc, flags)
        end

        partial = false
        if flags[:non_string_id]
          notes << "Uses non-string resource `id` values (§7.2)."
          partial = true
        end
        if flags[:reserved_attr]
          notes << "Uses reserved attribute name (`id` or `type`) inside `attributes` (§7.2.2.1)."
          partial = true
        end
        if flags[:overlap]
          notes << "Shares field names across both `attributes` and `relationships` (§7.2.2.2)."
          partial = true
        end

        {spec_version, partial}
      end

      private def self.inspect_doc_resources(
        doc : JSON::Any,
        flags : NamedTuple(non_string_id: Bool, reserved_attr: Bool, overlap: Bool),
      ) : NamedTuple(non_string_id: Bool, reserved_attr: Bool, overlap: Bool)
        items = collect_resource_nodes(doc)
        items.each do |item|
          if id_val = item["id"]?
            flags = flags.merge(non_string_id: true) unless id_val.as_s?
          end
          attrs = item["attributes"]?.try(&.as_h?) || {} of String => JSON::Any
          rels = item["relationships"]?.try(&.as_h?) || {} of String => JSON::Any
          if attrs.has_key?("id") || attrs.has_key?("type")
            flags = flags.merge(reserved_attr: true)
          end
          if !(attrs.keys & rels.keys).empty?
            flags = flags.merge(overlap: true)
          end
        end
        flags
      end

      private def self.collect_resource_nodes(doc : JSON::Any) : Array(JSON::Any)
        nodes = [] of JSON::Any
        if data = doc["data"]?
          if arr = data.as_a?
            nodes.concat(arr)
          elsif data.as_h?
            nodes << data
          end
        end
        if inc = doc["included"]?.try(&.as_a?)
          nodes.concat(inc)
        end
        nodes
      end

      private def self.check_queries(queries : Array(String), notes : Array(String)) : Bool
        bad_params = [] of String
        queries.each do |query|
          next if query.empty?
          query.split('&').each do |pair|
            key = URI.decode_www_form(pair.split('=', 2).first)
            next if key == "include" || key == "sort"
            if key.matches?(BARE_RESERVED_PARAM)
              bad_params << key unless bad_params.includes?(key)
            end
          end
        end
        return false if bad_params.empty?

        notes << "Uses bare lowercase query parameter(s) (`#{bad_params.join("`, `")}`) " \
                 "reserved by §9.5 instead of `page[...]`."
        true
      end
    end
  end
end
