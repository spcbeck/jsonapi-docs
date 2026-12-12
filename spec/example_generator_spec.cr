require "./spec_helper"

describe JSONAPI::Docs::ExampleGenerator do
  it "synthesizes realistic JSON:API compound documents, errors, and recursive links safely" do
    doc = JSONAPI::Docs.build(title: "Blog API", version: "1.0.0") do |api|
      api.resource(Fixtures::AuthorResource) do |res|
        res.attribute(:name, example: "Ada Lovelace")
      end
      api.resource(Fixtures::CommentResource) do |res|
        res.attribute(:body, example: "Great post!")
      end
      api.resource(Fixtures::ArticleResource) do |res|
        res.attribute(:title, example: "Hello JSON:API")
        res.attribute(:word_count, schema: JSONAPI::Docs::Schema.integer(minimum: 100_i64))
      end

      api.get(
        "/articles",
        collection: Fixtures::ArticleResource,
        includes: ["author", "comments.author"],
        pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
        errors: [422],
      )
    end

    components = doc.component_schemas
    op = doc.operations.first

    ok_schema = op.responses[0].schema || raise "Expected 200 schema"
    ok_example = JSONAPI::Docs::ExampleGenerator.generate(ok_schema, components, status: 200)
    ok_example["jsonapi"]["version"].should eq("1.1")
    ok_example["links"]["next"].as_s.should contain("page[number]=2")

    first_item = ok_example["data"][0]
    first_item["type"].should eq("articles")
    first_item["attributes"]["title"].should eq("Hello JSON:API")
    first_item["attributes"]["status"].should eq("draft")
    first_item["attributes"]["word_count"].should eq(100)

    included_types = ok_example["included"].as_a.map(&.["type"].as_s)
    included_types.should eq(["people", "comments"])

    err_schema = op.responses[1].schema || raise "Expected 422 schema"
    err_example = JSONAPI::Docs::ExampleGenerator.generate(err_schema, components, status: 422)
    err_example["errors"][0]["status"].should eq("422")
    err_example["errors"][0]["source"]["pointer"].should eq("/data/attributes/name")

    link_ref_example = JSONAPI::Docs::ExampleGenerator.generate(
      JSONAPI::Docs::Schema.component_ref("LinkObject"),
      components,
    )
    link_ref_example["href"].should eq("https://example.com/api/resource")

    link_direct_example = JSONAPI::Docs::ExampleGenerator.generate(components["LinkObject"], components)
    link_direct_example["href"].should eq("/api/resource")
  end
end
