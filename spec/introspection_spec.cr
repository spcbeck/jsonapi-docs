require "./spec_helper"

describe JSONAPI::Docs::Introspection do
  it "extracts resource type, attributes, relationships, and lid support from JSONAPI::Resource" do
    spec = JSONAPI::Docs::Introspection.extract_resource(Fixtures::ArticleResource)

    spec.type_name.should eq("articles")
    spec.schema_prefix.should eq("Article")
    spec.supports_lid?.should be_true

    spec.attributes.keys.should eq(["title", "status", "view_count", "word_count"])
    spec.attributes["title"].schema.type.should eq("string")
    spec.attributes["status"].schema.enum_values.try(&.map(&.as_s)).should eq(["draft", "in_review", "published"])
    spec.attributes["view_count"].schema.format.should eq("int64")
    spec.attributes["word_count"].schema.type.should be_nil

    author_rel = spec.relationships["author"]
    author_rel.to_one?.should be_true
    author_rel.target_types.should eq(["people"])
    author_rel.nullable?.should be_false

    comments_rel = spec.relationships["comments"]
    comments_rel.to_many?.should be_true
    comments_rel.target_types.should eq(["comments"])
  end

  it "supports customizing block attributes and relationships via ResourceSpec DSL" do
    spec = JSONAPI::Docs::Introspection.extract_resource(Fixtures::ArticleResource, description: "Blog posts")
    spec.attribute(
      :word_count,
      schema: JSONAPI::Docs::Schema.integer(minimum: 0_i64),
      description: "Computed word count",
      example: 420,
    )
    spec.relationship(:author, target: Fixtures::AuthorResource, include_links: true, description: "Primary author")

    word_attr = spec.attributes["word_count"]
    word_attr.schema.type.should eq("integer")
    word_attr.schema.minimum.should eq(0_i64)
    word_attr.description.should eq("Computed word count")
    word_attr.example.should eq(JSON::Any.new(420_i64))

    author_rel = spec.relationships["author"]
    author_rel.include_links?.should be_true
    author_rel.description.should eq("Primary author")
  end
end
