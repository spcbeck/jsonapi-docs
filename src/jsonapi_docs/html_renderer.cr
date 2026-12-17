require "html"
require "./example_generator"

module JSONAPI
  module Docs
    # Sidebar navigation entry when switching across multiple API documentation pages.
    record CatalogEntry,
      title : String,
      href : String,
      subtitle : String? = nil,
      active : Bool = false,
      category : String? = nil,
      compliance : ComplianceLevel? = nil,
      subtitle_tooltip : String? = nil

    # Renders a self-contained, zero-CDN, zero-JavaScript HTML API reference
    # following Bauhaus structural principles and strict CSP compatibility.
    class HTMLRenderer
      CSS = <<-CSS
        :root {
          --bg: #ffffff;
          --surface: #f4f3ee;
          --ink: #000000;
          --muted: #525252;
          --border: #000000;
          --grid: #d4d4d4;
          --blue: #0047ab;
          --red: #d62828;
          --yellow: #eab308;
        }
        * { box-sizing: border-box; }
        html { scroll-behavior: smooth; }
        body {
          margin: 0;
          background: var(--bg);
          color: var(--ink);
          font-family: -apple-system, BlinkMacSystemFont, "Inter", "Helvetica Neue", Arial, sans-serif;
          font-size: 15px;
          line-height: 1.5;
        }
        code, pre {
          font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
          font-size: 13px;
        }
        a { color: var(--ink); text-decoration: none; }
        a:hover { text-decoration: underline; }
        .ref-link {
          color: var(--blue);
          font-weight: 700;
          text-decoration: underline;
        }
        .layout {
          display: grid;
          grid-template-columns: 280px minmax(0, 1fr);
          min-height: 100vh;
        }
        .sidebar {
          border-right: 2px solid var(--border);
          background: var(--surface);
          padding: 24px 20px;
          position: sticky;
          top: 0;
          height: 100vh;
          overflow-y: auto;
        }
        .brand-mark {
          display: flex;
          gap: 4px;
          margin-bottom: 12px;
        }
        .brand-mark span {
          display: inline-block;
          width: 14px;
          height: 14px;
          border: 1px solid var(--border);
        }
        .mark-red { background: var(--red); }
        .mark-yellow { background: var(--yellow); }
        .mark-blue { background: var(--blue); }
        .sidebar h1 {
          margin: 0 0 4px;
          font-size: 20px;
          font-weight: 800;
          letter-spacing: -0.02em;
        }
        .meta-line {
          font-size: 12px;
          color: var(--muted);
          text-transform: uppercase;
          letter-spacing: 0.06em;
          margin-bottom: 16px;
        }
        .spec-link {
          display: inline-block;
          border: 2px solid var(--border);
          background: var(--bg);
          padding: 6px 10px;
          font-size: 12px;
          font-weight: 700;
          text-transform: uppercase;
          letter-spacing: 0.04em;
          margin-bottom: 20px;
        }
        .spec-link:hover {
          background: var(--ink);
          color: var(--bg);
          text-decoration: none;
        }
        .nav-group { margin-bottom: 18px; }
        .nav-title {
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.08em;
          border-bottom: 1px solid var(--border);
          padding-bottom: 4px;
          margin-bottom: 8px;
        }
        .nav-list { list-style: none; padding: 0; margin: 0; }
        .nav-list li { margin-bottom: 6px; }
        .nav-item {
          display: flex;
          align-items: center;
          gap: 8px;
          font-size: 13px;
          padding: 2px 0;
        }
        .nav-path {
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        .api-switcher {
          display: flex;
          flex-direction: column;
          gap: 6px;
          margin-bottom: 10px;
        }
        .catalog-details {
          border: 0;
          margin: 0 0 18px;
          background: transparent;
        }
        .catalog-details > summary {
          padding: 0 0 4px;
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.08em;
          border-bottom: 1px solid var(--border);
          margin-bottom: 8px;
          background: transparent;
        }
        .catalog-details[open] > summary { border-bottom: 1px solid var(--border); }
        .api-category-label {
          font-size: 10px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.06em;
          color: var(--muted);
          margin: 10px 0 4px;
        }
        .api-link {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          border: 1px solid var(--border);
          background: var(--bg);
          padding: 6px 9px;
          font-size: 12px;
          font-weight: 700;
        }
        .api-link:hover {
          background: var(--ink);
          color: var(--bg);
          text-decoration: none;
        }
        .api-link.is-active {
          background: var(--ink);
          color: var(--bg);
        }
        .api-badge {
          font-size: 10px;
          font-weight: 700;
          text-transform: uppercase;
          letter-spacing: 0.04em;
          opacity: 0.75;
        }
        .api-badge[title] {
          text-decoration: underline dotted;
          text-underline-offset: 2px;
          cursor: help;
        }
        .api-title-wrap {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          min-width: 0;
        }
        .compliance-dot {
          display: inline-block;
          width: 8px;
          height: 8px;
          flex-shrink: 0;
          border: 1px solid var(--border);
        }
        .c-strict { background: var(--blue); color: #ffffff; }
        .c-quirk { background: var(--yellow); color: var(--ink); }
        .c-partial { background: var(--red); color: #ffffff; }
        .compliance-box {
          margin-top: 16px;
          padding: 12px 14px;
          border: 1px solid var(--border);
          background: var(--surface);
        }
        .compliance-head {
          display: flex;
          align-items: center;
          flex-wrap: wrap;
          gap: 10px;
          margin-bottom: 8px;
          font-size: 12px;
        }
        .compliance-badge {
          display: inline-block;
          padding: 2px 7px;
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          border: 1px solid var(--border);
        }
        .compliance-notes {
          margin: 0;
          padding-left: 18px;
          font-size: 13px;
        }
        .compliance-notes li { margin-bottom: 3px; }
        .main {
          padding: 36px 44px 64px;
          max-width: 1060px;
        }
        .page-footer {
          border-top: 2px solid var(--border);
          margin-top: 40px;
          padding-top: 14px;
          color: var(--muted);
          font-size: 0.8rem;
        }
        .page-footer p { margin: 0; }
        .hero {
          border: 2px solid var(--border);
          padding: 24px 28px;
          margin-bottom: 32px;
          background: var(--bg);
        }
        .hero-header {
          display: flex;
          justify-content: space-between;
          align-items: baseline;
          gap: 16px;
          flex-wrap: wrap;
        }
        .hero h2 {
          margin: 0;
          font-size: 28px;
          font-weight: 800;
          letter-spacing: -0.02em;
        }
        .version-pill {
          border: 1px solid var(--border);
          padding: 2px 8px;
          font-size: 12px;
          font-weight: 700;
          background: var(--surface);
        }
        .section-heading {
          font-size: 14px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.08em;
          border-bottom: 2px solid var(--border);
          padding-bottom: 6px;
          margin: 36px 0 18px;
        }
        .tag-heading {
          margin: 26px 0 10px;
          font-size: 13px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.06em;
          border-left: 4px solid var(--blue);
          padding-left: 10px;
        }
        .tag-desc {
          margin: -4px 0 14px;
          color: var(--muted);
          font-size: 13px;
        }
        .servers {
          display: flex;
          flex-wrap: wrap;
          gap: 8px;
          margin-top: 14px;
        }
        .server-chip {
          border: 1px solid var(--border);
          background: var(--surface);
          padding: 4px 10px;
          font-size: 12px;
        }
        .badge {
          display: inline-block;
          min-width: 58px;
          text-align: center;
          padding: 2px 7px;
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          border: 1px solid var(--border);
          color: #ffffff;
        }
        .badge-sm { min-width: 46px; font-size: 10px; padding: 1px 5px; }
        .m-get { background: var(--blue); }
        .m-post { background: var(--red); }
        .m-patch, .m-put { background: var(--yellow); color: var(--ink); }
        .m-delete { background: var(--ink); color: #ffffff; }
        .card, .schema-card {
          border: 2px solid var(--border);
          margin-bottom: 20px;
          background: var(--bg);
        }
        .card:target, .schema-card:target {
          border-color: var(--blue);
          box-shadow: 4px 4px 0 var(--blue);
        }
        .card-head {
          display: flex;
          align-items: center;
          gap: 12px;
          padding: 12px 16px;
          background: var(--surface);
          border-bottom: 1px solid var(--border);
          flex-wrap: wrap;
        }
        .op-path { font-weight: 700; font-size: 14px; }
        .op-summary { color: var(--muted); font-size: 14px; margin-left: auto; }
        .card-body { padding: 16px; }
        .card-desc { margin: 0 0 14px; color: var(--ink); }
        .sublabel {
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.07em;
          margin: 14px 0 6px;
        }
        .payload-split { padding: 12px; background: #fafafa; }
        .payload-label {
          font-size: 10px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.06em;
          color: var(--muted);
          margin-bottom: 6px;
        }
        table {
          width: 100%;
          border-collapse: collapse;
          margin-bottom: 10px;
          font-size: 13px;
        }
        th, td {
          text-align: left;
          padding: 7px 10px;
          border: 1px solid var(--grid);
          vertical-align: top;
        }
        th {
          background: var(--surface);
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          border-color: var(--border);
        }
        details {
          border: 1px solid var(--border);
          margin-top: 8px;
          background: var(--bg);
        }
        summary {
          padding: 8px 12px;
          cursor: pointer;
          font-size: 13px;
          font-weight: 700;
          background: var(--surface);
          list-style: none;
        }
        summary::-webkit-details-marker { display: none; }
        details[open] > summary { border-bottom: 1px solid var(--border); }
        pre {
          margin: 0;
          padding: 12px;
          overflow-x: auto;
          background: #fafafa;
          line-height: 1.45;
          border: 1px solid var(--grid);
        }
        .status-tag {
          display: inline-block;
          border: 1px solid var(--border);
          padding: 1px 6px;
          margin-right: 8px;
          font-size: 12px;
          font-weight: 800;
          background: var(--bg);
        }
        .req-flag { color: var(--red); font-weight: 800; font-size: 11px; }
        .meta-note { color: var(--muted); font-size: 12px; }
        .deprecated-tag {
          border: 1px solid var(--red);
          color: var(--red);
          padding: 1px 6px;
          font-size: 11px;
          font-weight: 800;
          text-transform: uppercase;
        }
        @media (max-width: 860px) {
          .layout { grid-template-columns: 1fr; }
          .sidebar { position: static; height: auto; border-right: 0; border-bottom: 2px solid var(--border); }
          .main { padding: 24px 18px 48px; }
          .op-summary { margin-left: 0; }
        }
        CSS

      REF_PATTERN = /&quot;\$ref&quot;:\s*&quot;#\/components\/schemas\/([A-Za-z0-9_.-]+)&quot;/

      @components : Hash(String, Schema)
      @ref_targets : Hash(String, String)
      @component_schema_names : Array(String)

      def initialize(
        @document : Document,
        @spec_url : String? = nil,
        @csp_nonce : String? = nil,
        @catalog : Array(CatalogEntry) = [] of CatalogEntry,
        @footer_note : String? = nil,
      )
        @components = @document.component_schemas
        @ref_targets = {} of String => String
        @component_schema_names = [] of String
        build_ref_targets
      end

      def render : String
        String.build(16_384) do |io|
          io << "<!doctype html>\n<html lang=\"en\">\n<head>\n"
          io << "<meta charset=\"utf-8\">\n"
          io << "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
          io << "<title>" << esc(@document.title) << " — API Reference</title>\n"
          render_style_tag(io)
          io << "</head>\n<body>\n<div class=\"layout\">\n"
          render_sidebar(io)
          render_main(io)
          io << "</div>\n</body>\n</html>\n"
        end
      end

      private def build_ref_targets : Nil
        @document.resources.each_value do |spec|
          anchor = "res-#{spec.type_name}"
          prefix = spec.schema_prefix
          candidates = ["#{prefix}Resource", "#{prefix}Attributes", "#{prefix}Relationships"]
          if src = spec.source_schema_name
            candidates << src
          end
          candidates.each do |schema_name|
            @ref_targets[schema_name] = anchor if @components.has_key?(schema_name)
          end
        end

        @components.each_key do |name|
          next if @ref_targets.has_key?(name)
          @ref_targets[name] = "schema-#{name}"
          @component_schema_names << name
        end
      end

      private def grouped_operations : Array({String, String?, Array({OperationSpec, Int32})})
        return [] of {String, String?, Array({OperationSpec, Int32})} if @document.operations.empty?

        tag_descriptions = {} of String => String?
        @document.tags.each { |tag| tag_descriptions[tag.name] = tag.description }

        buckets = {} of String => Array({OperationSpec, Int32})
        has_any_tag = @document.operations.any? { |op| !op.tags.empty? }
        fallback_name = has_any_tag ? "General" : "Endpoints"

        @document.operations.each_with_index do |op, idx|
          tag_name = op.tags.first? || fallback_name
          (buckets[tag_name] ||= [] of {OperationSpec, Int32}) << {op, idx}
        end

        ordered = [] of {String, String?, Array({OperationSpec, Int32})}
        @document.tags.each do |tag|
          if items = buckets.delete(tag.name)
            ordered << {tag.name, tag.description, items}
          end
        end
        buckets.each do |name, items|
          ordered << {name, tag_descriptions[name]?, items}
        end
        ordered
      end

      private def render_style_tag(io : String::Builder) : Nil
        io << "<style"
        if nonce = @csp_nonce
          io << " nonce=\"" << esc(nonce) << '"'
        end
        io << ">\n" << CSS << "\n</style>\n"
      end

      private def render_sidebar(io : String::Builder) : Nil
        io << "<aside class=\"sidebar\">\n"
        io << "<div class=\"brand-mark\">" \
              "<span class=\"mark-red\"></span>" \
              "<span class=\"mark-yellow\"></span>" \
              "<span class=\"mark-blue\"></span>" \
              "</div>\n"
        io << "<h1>" << esc(@document.title) << "</h1>\n"
        spec_ver = @document.compliance.try(&.spec_version) || "1.1"
        io << "<div class=\"meta-line\">v" << esc(@document.version)
        io << " &middot; JSON:API v" << esc(spec_ver) << "</div>\n"

        if spec = @spec_url
          io << "<a class=\"spec-link\" href=\"" << esc(spec) << "\">OpenAPI 3.1 JSON</a>\n"
        end

        render_nav_catalog(io)
        render_nav_endpoints(io)
        render_nav_resources(io)
        render_nav_schemas(io)
        io << "</aside>\n"
      end

      private def render_nav_catalog(io : String::Builder) : Nil
        return if @catalog.empty?

        io << "<details class=\"catalog-details\" open>\n"
        io << "<summary>Public JSON:API Catalog</summary>\n"
        grouped_catalog.each do |category_name, entries|
          if cat = category_name
            io << "<div class=\"api-category-label\">" << esc(cat) << "</div>\n"
          end
          render_catalog_entries(io, entries)
        end
        io << "</details>\n"
      end

      private def render_catalog_entries(io : String::Builder, entries : Array(CatalogEntry)) : Nil
        io << "<div class=\"api-switcher\">\n"
        entries.each do |entry|
          cls = entry.active ? "api-link is-active" : "api-link"
          io << "<a class=\"" << cls << "\" href=\"" << esc(entry.href) << "\">"
          io << "<span class=\"api-title-wrap\">"
          if comp = entry.compliance
            io << "<span class=\"compliance-dot " << comp.css_class << "\" title=\"JSON:API Compliance: "
            io << esc(comp.label) << "\"></span>"
          end
          io << "<span>" << esc(entry.title) << "</span></span>"
          if sub = entry.subtitle
            io << "<span class=\"api-badge\""
            if tip = entry.subtitle_tooltip
              io << " title=\"" << esc(tip) << "\""
            end
            io << ">" << esc(sub) << "</span>"
          end
          io << "</a>\n"
        end
        io << "</div>\n"
      end

      private def grouped_catalog : Array({String?, Array(CatalogEntry)})
        has_categories = @catalog.any? { |entry| !entry.category.nil? }
        return [{nil.as(String?), @catalog}] unless has_categories

        groups = {} of String => Array(CatalogEntry)
        order = [] of String
        @catalog.each do |entry|
          cat = entry.category || "Other"
          unless groups.has_key?(cat)
            groups[cat] = [] of CatalogEntry
            order << cat
          end
          groups[cat] << entry
        end
        order.map { |cat| {cat.as(String?), groups[cat]} }
      end

      private def render_nav_endpoints(io : String::Builder) : Nil
        grouped_operations.each do |tag_name, _, ops|
          io << "<div class=\"nav-group\">\n<div class=\"nav-title\">"
          io << "<a href=\"#tag-" << esc(slugify(tag_name)) << "\">" << esc(tag_name) << "</a>"
          io << "</div>\n<ul class=\"nav-list\">\n"
          ops.each do |op, idx|
            io << "<li><a class=\"nav-item\" href=\"#op-" << idx << "\">"
            io << "<span class=\"badge badge-sm m-" << esc(op.method) << "\">" << esc(op.method.upcase) << "</span>"
            io << "<span class=\"nav-path\">" << esc(op.path) << "</span></a></li>\n"
          end
          io << "</ul>\n</div>\n"
        end
      end

      private def render_nav_resources(io : String::Builder) : Nil
        return if @document.resources.empty?

        io << "<div class=\"nav-group\">\n<div class=\"nav-title\">" \
              "<a href=\"#resources\">Resources</a></div>\n<ul class=\"nav-list\">\n"
        @document.resources.each_value do |res|
          io << "<li><a class=\"nav-item\" href=\"#res-" << esc(res.type_name) << "\">"
          io << "<code>" << esc(res.type_name) << "</code></a></li>\n"
        end
        io << "</ul>\n</div>\n"
      end

      private def render_nav_schemas(io : String::Builder) : Nil
        return if @component_schema_names.empty?

        io << "<div class=\"nav-group\">\n<div class=\"nav-title\">" \
              "<a href=\"#schemas\">Component Schemas</a></div>\n<ul class=\"nav-list\">\n"
        @component_schema_names.each do |name|
          io << "<li><a class=\"nav-item\" href=\"#schema-" << esc(name) << "\">"
          io << "<code>" << esc(name) << "</code></a></li>\n"
        end
        io << "</ul>\n</div>\n"
      end

      private def render_main(io : String::Builder) : Nil
        io << "<main class=\"main\">\n"
        render_hero(io)
        render_endpoints_section(io)
        render_resources_section(io)
        render_schemas_section(io)
        if note = @footer_note
          io << "<footer class=\"page-footer\"><p>" << render_inline_code(note) << "</p></footer>\n"
        end
        io << "</main>\n"
      end

      private def render_hero(io : String::Builder) : Nil
        io << "<section class=\"hero\">\n<div class=\"hero-header\">\n"
        io << "<h2>" << esc(@document.title) << "</h2>\n"
        io << "<span class=\"version-pill\">OpenAPI " << OPENAPI_VERSION << " &middot; v"
        io << esc(@document.version) << "</span>\n</div>\n"

        if desc = @document.description
          io << "<p>" << render_inline_code(desc) << "</p>\n"
        end

        unless @document.servers.empty?
          io << "<div class=\"servers\">\n"
          @document.servers.each do |srv|
            io << "<div class=\"server-chip\"><code>" << esc(srv.url) << "</code>"
            if sdesc = srv.description
              io << " &mdash; " << esc(sdesc)
            end
            io << "</div>\n"
          end
          io << "</div>\n"
        end
        render_compliance_box(io)
        io << "</section>\n"
      end

      private def render_compliance_box(io : String::Builder) : Nil
        comp = @document.compliance
        return unless comp

        io << "<div class=\"compliance-box\">\n<div class=\"compliance-head\">"
        io << "<span class=\"compliance-badge " << comp.level.css_class << "\">"
        io << "Spec Compliance: " << esc(comp.level.label) << "</span>"
        if ver = comp.spec_version
          io << "<span class=\"meta-note\">jsonapi v" << esc(ver) << "</span>"
        end
        if ct = comp.content_type
          io << "<span class=\"meta-note\">Content-Type: <code>" << esc(ct) << "</code></span>"
        end
        io << "</div>\n"
        unless comp.notes.empty?
          io << "<ul class=\"compliance-notes\">\n"
          comp.notes.each do |note|
            io << "<li>" << render_inline_code(note) << "</li>\n"
          end
          io << "</ul>\n"
        end
        io << "</div>\n"
      end

      private def render_endpoints_section(io : String::Builder) : Nil
        groups = grouped_operations
        return if groups.empty?

        io << "<h3 class=\"section-heading\" id=\"endpoints\">Endpoints</h3>\n"
        groups.each do |tag_name, tag_desc, ops|
          io << "<h4 class=\"tag-heading\" id=\"tag-" << esc(slugify(tag_name)) << "\">"
          io << esc(tag_name) << "</h4>\n"
          if desc = tag_desc
            io << "<p class=\"tag-desc\">" << render_inline_code(desc) << "</p>\n"
          end
          ops.each do |op, idx|
            render_operation(io, op, idx)
          end
        end
      end

      private def render_operation(io : String::Builder, op : OperationSpec, idx : Int32) : Nil
        io << "<article class=\"card\" id=\"op-" << idx << "\">\n"
        io << "<div class=\"card-head\">\n"
        io << "<span class=\"badge m-" << esc(op.method) << "\">" << esc(op.method.upcase) << "</span>\n"
        io << "<code class=\"op-path\">" << esc(op.path) << "</code>\n"
        if op.deprecated?
          io << "<span class=\"deprecated-tag\">Deprecated</span>\n"
        end
        if summary = op.summary
          io << "<span class=\"op-summary\">" << esc(summary) << "</span>\n"
        end
        io << "</div>\n<div class=\"card-body\">\n"

        if desc = op.description
          io << "<p class=\"card-desc\">" << render_inline_code(desc) << "</p>\n"
        end

        render_parameters_table(io, op.parameters)
        render_request_body(io, op.request_body)
        render_responses(io, op.responses)
        io << "</div>\n</article>\n"
      end

      private def render_parameters_table(io : String::Builder, params : Array(ParameterSpec)) : Nil
        return if params.empty?

        descriptions = params.map { |param| param.description.try { |desc| render_inline_code(desc) } || "" }
        show_desc = descriptions.any? { |text| !text.empty? }

        io << "<div class=\"sublabel\">Parameters</div>\n"
        io << "<table>\n<thead><tr><th>Name</th><th>In</th><th>Type</th>"
        io << "<th>Description</th>" if show_desc
        io << "</tr></thead>\n<tbody>\n"

        params.each_with_index do |param, idx|
          io << "<tr><td><code>" << esc(param.name) << "</code>"
          if param.required || param.location == "path"
            io << " <span class=\"req-flag\">*</span>"
          end
          io << "</td><td>" << esc(param.location) << "</td>"
          io << "<td><code>" << esc(param.schema.type_label) << "</code></td>"
          if show_desc
            cell = descriptions[idx]
            io << "<td>" << (cell.empty? ? "<span class=\"meta-note\">&mdash;</span>" : cell) << "</td>"
          end
          io << "</tr>\n"
        end
        io << "</tbody>\n</table>\n"
      end

      private def render_request_body(io : String::Builder, body : RequestBodySpec?) : Nil
        return unless body

        io << "<div class=\"sublabel\">Request Body (<code>" << esc(body.media_type) << "</code>)</div>\n"
        io << "<details><summary>Payload Example &amp; Schema</summary>"
        render_payload_details(io, body.schema, status: nil)
        io << "</details>\n"
      end

      private def render_responses(io : String::Builder, responses : Array(ResponseSpec)) : Nil
        return if responses.empty?

        io << "<div class=\"sublabel\">Responses</div>\n"
        responses.each do |resp|
          if resp.schema || !resp.headers.empty?
            io << "<details><summary><span class=\"status-tag\">" << resp.status << "</span>"
            io << esc(resp.description) << "</summary>"
            render_response_headers(io, resp.headers) unless resp.headers.empty?
            if schema = resp.schema
              render_payload_details(io, schema, status: resp.status)
            end
            io << "</details>\n"
          else
            io << "<div style=\"padding:6px 0\"><span class=\"status-tag\">" << resp.status << "</span>"
            io << esc(resp.description) << "</div>\n"
          end
        end
      end

      private def render_response_headers(io : String::Builder, headers : Hash(String, HeaderSpec)) : Nil
        return if headers.empty?

        descriptions = headers.values.map { |hdr| hdr.description.try { |desc| render_inline_code(desc) } || "" }
        show_desc = descriptions.any? { |text| !text.empty? }

        io << "<div class=\"sublabel\">Headers</div>\n"
        io << "<table>\n<thead><tr><th>Header</th><th>Type</th>"
        io << "<th>Description</th>" if show_desc
        io << "</tr></thead>\n<tbody>\n"

        headers.each_with_index do |(name, hdr), idx|
          io << "<tr><td><code>" << esc(name) << "</code>"
          io << " <span class=\"req-flag\">*</span>" if hdr.required
          io << " <span class=\"deprecated-tag\">Deprecated</span>" if hdr.deprecated
          io << "</td><td><code>" << esc(hdr.schema.type_label) << "</code></td>"
          if show_desc
            cell = descriptions[idx]
            io << "<td>" << (cell.empty? ? "<span class=\"meta-note\">&mdash;</span>" : cell) << "</td>"
          end
          io << "</tr>\n"
        end
        io << "</tbody>\n</table>\n"
      end

      private def render_payload_details(io : String::Builder, schema : Schema, status : Int32?) : Nil
        example_json = ExampleGenerator.to_pretty_json(schema, @components, status: status)
        io << "<div class=\"payload-split\">\n"
        io << "<div class=\"payload-label\">Example Payload</div>\n"
        io << "<pre>" << esc(example_json) << "</pre>\n"
        io << "<details><summary>JSON Schema</summary><pre>" << render_schema_html(schema) << "</pre></details>\n"
        io << "</div>\n"
      end

      private def render_resources_section(io : String::Builder) : Nil
        return if @document.resources.empty?

        io << "<h3 class=\"section-heading\" id=\"resources\">Resources</h3>\n"
        @document.resources.each_value do |spec|
          render_resource_card(io, spec)
        end
      end

      private def render_resource_card(io : String::Builder, spec : ResourceSpec) : Nil
        io << "<article class=\"card\" id=\"res-" << esc(spec.type_name) << "\">\n"
        io << "<div class=\"card-head\"><code class=\"op-path\">" << esc(spec.type_name) << "</code>"
        io << "<span class=\"op-summary\">Schema: <code>" << esc(spec.schema_prefix) << "Resource</code></span></div>\n"
        io << "<div class=\"card-body\">\n"
        if desc = spec.description
          io << "<p class=\"card-desc\">" << render_inline_code(desc) << "</p>\n"
        end
        render_resource_attributes(io, spec.attributes)
        render_resource_relationships(io, spec.relationships)
        io << "</div>\n</article>\n"
      end

      private def render_resource_attributes(
        io : String::Builder,
        attrs : Hash(String, AttributeSpec),
      ) : Nil
        return if attrs.empty?

        attr_list = attrs.values
        details = attr_list.map { |attr| attribute_details_html(attr) }
        show_details = details.any? { |text| !text.empty? }

        io << "<div class=\"sublabel\">Attributes</div>\n"
        io << "<table>\n<thead><tr><th>Key</th><th>Type</th>"
        io << "<th>Details</th>" if show_details
        io << "</tr></thead>\n<tbody>\n"
        attr_list.each_with_index do |attr, idx|
          io << "<tr><td><code>" << esc(attr.key) << "</code>"
          io << " <span class=\"deprecated-tag\">Deprecated</span>" if attr.deprecated?
          io << "</td><td><code>" << esc(attr.schema.type_label) << "</code></td>"
          if show_details
            cell = details[idx]
            io << "<td>" << (cell.empty? ? "<span class=\"meta-note\">&mdash;</span>" : cell) << "</td>"
          end
          io << "</tr>\n"
        end
        io << "</tbody>\n</table>\n"
      end

      private def render_resource_relationships(
        io : String::Builder,
        rels : Hash(String, RelationshipSpec),
      ) : Nil
        return if rels.empty?

        rel_list = rels.values
        details = rel_list.map { |rel| relationship_details_html(rel) }
        show_details = details.any? { |text| !text.empty? }

        io << "<div class=\"sublabel\">Relationships</div>\n"
        io << "<table>\n<thead><tr><th>Key</th><th>Cardinality</th><th>Target Types</th>"
        io << "<th>Description</th>" if show_details
        io << "</tr></thead>\n<tbody>\n"
        rel_list.each_with_index do |rel, idx|
          io << "<tr><td><code>" << esc(rel.key) << "</code></td>"
          io << "<td>" << (rel.to_many? ? "to-many" : "to-one") << "</td>"
          io << "<td><code>" << render_relationship_targets(rel.target_types) << "</code></td>"
          if show_details
            cell = details[idx]
            io << "<td>" << (cell.empty? ? "<span class=\"meta-note\">&mdash;</span>" : cell) << "</td>"
          end
          io << "</tr>\n"
        end
        io << "</tbody>\n</table>\n"
      end

      private def render_relationship_targets(target_types : Array(String)) : String
        return "any" if target_types.empty?

        target_types.map do |target|
          if @document.resources.has_key?(target)
            %(<a class="ref-link" href="#res-#{esc(target)}">#{esc(target)}</a>)
          else
            esc(target)
          end
        end.join(", ")
      end

      private def render_schemas_section(io : String::Builder) : Nil
        return if @component_schema_names.empty?

        io << "<h3 class=\"section-heading\" id=\"schemas\">Component Schemas</h3>\n"
        @component_schema_names.each do |name|
          schema = @components[name]
          io << "<details class=\"schema-card\" id=\"schema-" << esc(name) << "\">"
          io << "<summary><code>" << esc(name) << "</code></summary>"
          io << "<pre>" << render_schema_html(schema) << "</pre>"
          io << "</details>\n"
        end
      end

      private def render_schema_html(schema : Schema) : String
        esc(pretty_schema(schema)).gsub(REF_PATTERN) do |match_str|
          name = $1
          if anchor = @ref_targets[name]?
            %(&quot;$ref&quot;: &quot;<a class="ref-link" href="##{esc(anchor)}">#/components/schemas/#{esc(name)}</a>&quot;)
          else
            match_str
          end
        end
      end

      private def attribute_details_html(attr : AttributeSpec) : String
        meta = attribute_metadata_parts(attr)
        join_description_and_meta(attr.description, meta)
      end

      private def attribute_metadata_parts(attr : AttributeSpec) : Array(String)
        parts = [] of String
        schema = attr.schema
        if fmt = schema.format
          parts << "format: <code>#{esc(fmt)}</code>"
        end
        if vals = schema.enum_values
          rendered = vals.map { |val| "<code>#{esc(val.to_s)}</code>" }.join(", ")
          parts << "enum: #{rendered}"
        end
        append_range_parts(schema, parts)
        if ex = attr.example || schema.example
          parts << "example: <code>#{esc(ex.to_s)}</code>"
        end
        parts
      end

      private def append_range_parts(schema : Schema, parts : Array(String)) : Nil
        if min = schema.minimum
          parts << "min: <code>#{min}</code>"
        end
        if max = schema.maximum
          parts << "max: <code>#{max}</code>"
        end
      end

      private def relationship_details_html(rel : RelationshipSpec) : String
        parts = [] of String
        parts << "nullable" if rel.nullable?
        parts << "includes links" if rel.include_links?
        join_description_and_meta(rel.description, parts)
      end

      private def join_description_and_meta(description : String?, meta : Array(String)) : String
        sections = [] of String
        if desc = description
          sections << render_inline_code(desc) unless desc.empty?
        end
        unless meta.empty?
          sections << "<span class=\"meta-note\">#{meta.join(" &middot; ")}</span>"
        end
        sections.join("<br>")
      end

      private def render_inline_code(text : String) : String
        esc(text).gsub(/`([^`]+)`/, "<code>\\1</code>")
      end

      private def slugify(text : String) : String
        slug = text.downcase.gsub(/[^a-z0-9]+/, "-").strip('-')
        slug.empty? ? "group" : slug
      end

      private def pretty_schema(schema : Schema) : String
        raw = String.build { |io| JSON.build(io) { |json| schema.to_json(json) } }
        JSON.parse(raw).to_pretty_json
      end

      private def esc(text : String) : String
        HTML.escape(text)
      end
    end
  end
end
