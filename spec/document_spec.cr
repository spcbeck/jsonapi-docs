require "file_utils"
require "./spec_helper"

describe JSONAPI::Docs::Document do
  it "generates a complete OpenAPI 3.1 specification with JSON:API v1.1 envelopes and compound includes" do
    articles_query = JSONAPI::Docs::QueryPolicy.new(
      includes: ["author", "comments.author"],
      sorts: ["title", "view_count"],
      filters: {"status" => "Publication state"},
      fields: {"articles" => ["title", "status"], "people" => ["name"]},
      pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
    )

    doc = JSONAPI::Docs.build(
      title: "Editorial API",
      version: "1.2.0",
      description: "Blog backend powered by jsonapi-crystal",
      servers: ["https://api.example.com"],
    ) do |api|
      api.security_scheme("bearerAuth", JSONAPI::Docs::SecurityScheme.bearer)
      api.resource(Fixtures::AuthorResource)
      api.resource(Fixtures::CommentResource)
      api.resource(Fixtures::ArticleResource, description: "Published or draft article") do |res|
        res.attribute(:word_count, schema: JSONAPI::Docs::Schema.integer(minimum: 0_i64))
      end

      api.get("/api/articles",
        summary: "List articles",
        collection: Fixtures::ArticleResource,
        query: articles_query,
        tags: ["Articles"],
        errors: [400, 406],
      )

      api.get("/api/articles/{id}",
        summary: "Get article",
        resource: Fixtures::ArticleResource,
        includes: ["author"],
        tags: ["Articles"],
        errors: [404],
      )

      api.post("/api/articles",
        summary: "Create article",
        request_resource: Fixtures::ArticleResource,
        request_attributes: Fixtures::CreateArticleInput,
        resource: Fixtures::ArticleResource,
        security: ["bearerAuth"],
        errors: [400, 415, 422],
      )

      api.patch("/api/articles/{id}/relationships/tags",
        summary: "Replace article tags",
        linkage: Fixtures::TagResource,
        many: true,
        errors: [400, 404],
      )

      api.delete("/api/articles/{id}/relationships/tags",
        summary: "Remove article tags",
        linkage: Fixtures::TagResource,
        many: true,
        errors: [400, 404],
      )

      api.delete("/api/articles/{id}",
        summary: "Delete article",
        errors: [404],
      )

      api.post("/api/articles/{id}/publish",
        summary: "Publish article",
        meta_only: JSONAPI::Docs::Schema.object(
          properties: {"published" => JSONAPI::Docs::Schema.boolean},
          required: ["published"],
        ),
      )
    end

    parsed = JSON.parse(doc.to_openapi_json)
    parsed["openapi"].should eq("3.1.0")
    parsed["info"]["title"].should eq("Editorial API")
    parsed["info"]["version"].should eq("1.2.0")
    parsed["servers"][0]["url"].should eq("https://api.example.com")

    schemas = parsed["components"]["schemas"].as_h
    schemas.has_key?("ErrorDocument").should be_true
    schemas.has_key?("PaginationLinks").should be_true
    schemas.has_key?("ArticleResource").should be_true
    schemas.has_key?("ArticleAttributes").should be_true
    schemas.has_key?("ArticleRelationships").should be_true
    parsed["components"]["securitySchemes"]["bearerAuth"]["scheme"].should eq("bearer")

    list_op = parsed["paths"]["/api/articles"]["get"]
    list_resp_schema = list_op["responses"]["200"]["content"]["application/vnd.api+json"]["schema"]
    list_resp_schema["properties"]["links"]["$ref"].should eq("#/components/schemas/PaginationLinks")
    included_refs = list_resp_schema["properties"]["included"]["items"]["oneOf"].as_a.map(&.["$ref"].as_s)
    included_refs.should eq(["#/components/schemas/AuthorResource", "#/components/schemas/CommentResource"])

    get_op = parsed["paths"]["/api/articles/{id}"]["get"]
    get_op["parameters"][0]["name"].should eq("id")
    get_op["parameters"][0]["in"].should eq("path")
    get_op["parameters"][0]["required"].should be_true
    get_resp_schema = get_op["responses"]["200"]["content"]["application/vnd.api+json"]["schema"]
    get_resp_schema["properties"]["included"]["items"]["$ref"].should eq("#/components/schemas/AuthorResource")

    post_op = parsed["paths"]["/api/articles"]["post"]
    post_body = post_op["requestBody"]["content"]["application/vnd.api+json"]["schema"]
    post_data = post_body["properties"]["data"]
    post_data["properties"]["type"]["const"].should eq("articles")
    post_data["properties"]["id"]?.should be_nil
    post_data["properties"]["attributes"]["required"].as_a.map(&.as_s).should eq(["title", "body"])
    post_op["responses"]["201"]["description"].should eq("Created")
    post_op["responses"]["422"]["content"]["application/vnd.api+json"]["schema"]["$ref"].should eq(
      "#/components/schemas/ErrorDocument"
    )

    linkage_op = parsed["paths"]["/api/articles/{id}/relationships/tags"]["patch"]
    linkage_data = linkage_op["requestBody"]["content"]["application/vnd.api+json"]["schema"]["properties"]["data"]
    linkage_data["type"].should eq("array")
    linkage_data["items"]["properties"]["type"]["const"].should eq("tags")

    del_linkage_op = parsed["paths"]["/api/articles/{id}/relationships/tags"]["delete"]
    del_linkage_data = del_linkage_op["requestBody"]["content"]["application/vnd.api+json"]["schema"]["properties"]["data"]
    del_linkage_data["type"].should eq("array")
    del_linkage_data["items"]["properties"]["type"]["const"].should eq("tags")

    delete_op = parsed["paths"]["/api/articles/{id}"]["delete"]
    delete_op["responses"]["204"]["description"].should eq("No Content")

    publish_op = parsed["paths"]["/api/articles/{id}/publish"]["post"]
    publish_schema = publish_op["responses"]["200"]["content"]["application/vnd.api+json"]["schema"]
    publish_schema["required"].as_a.map(&.as_s).should eq(["meta"])
  end

  it "exports openapi.json and index.html statically to disk" do
    doc = JSONAPI::Docs.build(title: "Static Export API", version: "0.1.0") do |api|
      api.resource(Fixtures::AuthorResource)
      api.get("/authors", collection: Fixtures::AuthorResource)
    end

    tmp_dir = File.tempname("jsonapi-docs-export")
    begin
      doc.export(tmp_dir)
      openapi_file = File.join(tmp_dir, "openapi.json")
      html_file = File.join(tmp_dir, "index.html")

      File.exists?(openapi_file).should be_true
      File.exists?(html_file).should be_true
      JSON.parse(File.read(openapi_file))["openapi"].should eq("3.1.0")
      File.read(html_file).should contain(%(href="openapi.json"))
    ensure
      FileUtils.rm_rf(tmp_dir)
    end
  end
end
