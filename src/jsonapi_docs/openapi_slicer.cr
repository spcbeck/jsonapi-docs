require "json"

module JSONAPI
  module Docs
    # Cuts a large OpenAPI 3.x / Swagger 2.0 specification down to the operations tagged with a
    # chosen set of tags, keeping only the reusable components those operations actually reference.
    #
    # Useful for splitting multi-megabyte vendor specs into several reasonably sized doc pages:
    #
    # ```
    # raw = File.read("stable.json")
    # sliced = JSONAPI::Docs::OpenAPISlicer.slice(raw, tags: ["Profiles", "Lists"], title_suffix: "Audience")
    # doc = JSONAPI::Docs::OpenAPILoader.from_json(sliced)
    # ```
    module OpenAPISlicer
      HTTP_METHODS      = %w[get put post delete options head patch trace]
      REF_PREFIX_OAS3   = "#/components/"
      REF_PREFIX_SWAG2  = "#/"
      SWAGGER2_SECTIONS = %w[definitions parameters responses]

      # Returns a new JSON spec containing only operations whose first tag is in *tags*.
      #
      # When *title_suffix* is given, it is appended to `info.title` as `"Title: suffix"`.
      def self.slice(raw : String, tags : Enumerable(String), title_suffix : String? = nil) : String
        slice(JSON.parse(raw), tags, title_suffix).to_json
      end

      # :ditto:
      def self.slice(root : JSON::Any, tags : Enumerable(String), title_suffix : String? = nil) : JSON::Any
        wanted = tags.to_set
        src = root.as_h
        result = src.dup

        kept_paths = slice_paths(src["paths"]?, wanted)
        result["paths"] = JSON::Any.new(kept_paths)
        result["tags"] = filter_tag_list(src["tags"]?, wanted) if src.has_key?("tags")
        result["info"] = retitle(src["info"]?, title_suffix) if title_suffix && src.has_key?("info")

        refs = collect_refs(JSON::Any.new(kept_paths), src)
        if comps = src["components"]?.try(&.as_h?)
          result["components"] = JSON::Any.new(
            prune_section_map(comps, refs, REF_PREFIX_OAS3, keep_all: %w[securitySchemes])
          )
        end
        SWAGGER2_SECTIONS.each do |section|
          if map = src[section]?.try(&.as_h?)
            result[section] = JSON::Any.new(prune_map(map, refs, "#{REF_PREFIX_SWAG2}#{section}/"))
          end
        end
        JSON::Any.new(result)
      end

      private def self.slice_paths(node : JSON::Any?, wanted : Set(String)) : Hash(String, JSON::Any)
        kept = {} of String => JSON::Any
        node.try(&.as_h?).try &.each do |path, item|
          item_h = item.as_h? || next
          ops = item_h.select do |key, op|
            HTTP_METHODS.includes?(key) && (first_tag = op["tags"]?.try(&.as_a?).try(&.first?).try(&.as_s?)) &&
              wanted.includes?(first_tag)
          end
          next if ops.empty?
          item_h.each { |key, val| ops[key] = val unless HTTP_METHODS.includes?(key) }
          kept[path] = JSON::Any.new(ops)
        end
        kept
      end

      private def self.filter_tag_list(node : JSON::Any?, wanted : Set(String)) : JSON::Any
        list = node.try(&.as_a?) || [] of JSON::Any
        JSON::Any.new(list.select { |tag| (name = tag["name"]?.try(&.as_s?)) && wanted.includes?(name) })
      end

      private def self.retitle(info : JSON::Any?, suffix : String) : JSON::Any
        h = info.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
        base = h["title"]?.try(&.as_s?) || "API"
        h["title"] = JSON::Any.new("#{base}: #{suffix}")
        JSON::Any.new(h)
      end

      # Walks *start* and every component it references (transitively), returning all `$ref` strings seen.
      private def self.collect_refs(start : JSON::Any, root : Hash(String, JSON::Any)) : Set(String)
        seen = Set(String).new
        queue = [start]
        while node = queue.pop?
          each_ref(node) do |ref|
            next unless seen.add?(ref)
            if target = resolve_local(ref, root)
              queue << target
            end
          end
        end
        seen
      end

      private def self.each_ref(node : JSON::Any, &block : String ->) : Nil
        case raw = node.raw
        when Hash
          raw.each do |key, val|
            if key == "$ref" && (ref = val.as_s?)
              block.call(ref)
            else
              each_ref(val, &block)
            end
          end
        when Array
          raw.each { |val| each_ref(val, &block) }
        end
      end

      private def self.resolve_local(ref : String, root : Hash(String, JSON::Any)) : JSON::Any?
        return unless ref.starts_with?("#/")
        parts = ref[2..].split('/').map(&.gsub("~1", "/").gsub("~0", "~"))
        current = JSON::Any.new(root)
        parts.each do |part|
          current = current.as_h?.try(&.[part]?) || return
        end
        current
      end

      private def self.prune_section_map(
        comps : Hash(String, JSON::Any),
        refs : Set(String),
        prefix : String,
        keep_all : Array(String),
      ) : Hash(String, JSON::Any)
        result = {} of String => JSON::Any
        comps.each do |section, map|
          if keep_all.includes?(section) || map.as_h?.nil?
            result[section] = map
          else
            result[section] = JSON::Any.new(prune_map(map.as_h, refs, "#{prefix}#{section}/"))
          end
        end
        result
      end

      private def self.prune_map(map : Hash(String, JSON::Any), refs : Set(String), prefix : String) : Hash(String, JSON::Any)
        map.select { |name, _| refs.includes?("#{prefix}#{name}") }
      end
    end
  end
end
