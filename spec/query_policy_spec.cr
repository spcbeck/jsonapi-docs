require "./spec_helper"

describe JSONAPI::Docs::QueryPolicy do
  it "generates OpenAPI parameters for include, sort, fields, filter, and page styles" do
    policy = JSONAPI::Docs::QueryPolicy.new(
      includes: ["author", "comments.author"],
      sorts: ["title", "created_at"],
      filters: {"status" => "Filter by status"},
      fields: {"articles" => ["title", "status"]},
      pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
    )

    params = policy.to_parameters
    names = params.map(&.name)

    names.should eq(["include", "sort", "fields[articles]", "filter[status]", "page[number]", "page[size]"])
    params.all? { |param| param.location == "query" }.should be_true
  end

  it "supports cursor and offset pagination styles" do
    cursor_names = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::Cursor,
    ).to_parameters.map(&.name)
    cursor_names.should eq(["page[cursor]", "page[size]"])

    offset_names = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::Offset,
    ).to_parameters.map(&.name)
    offset_names.should eq(["page[offset]", "page[limit]"])
  end

  it "shares allowlists with JSONAPI::QueryParams#validate!" do
    policy = JSONAPI::Docs::QueryPolicy.new(
      includes: ["author"],
      sorts: ["created_at"],
      filters: ["status"],
      fields: {"articles" => ["title", "status"]},
      strict_params: true,
    )

    valid = JSONAPI.parse_query("include=author&sort=-created_at&filter[status]=published&fields[articles]=title")
    policy.validate!(valid).include?("author").should be_true

    invalid_include = JSONAPI.parse_query("include=secret")
    expect_raises(JSONAPI::QueryParamError) do
      policy.validate!(invalid_include)
    end

    invalid_reserved = JSONAPI.parse_query("foo=bar")
    expect_raises(JSONAPI::QueryParamError) do
      policy.validate!(invalid_reserved)
    end
  end

  it "rejects include, sort, filter, and fields when allowlists are empty" do
    empty_policy = JSONAPI::Docs::QueryPolicy.new

    %w[
      include=author
      sort=-created_at
      filter[status]=active
      fields[articles]=title
    ].each do |query_string|
      expect_raises(JSONAPI::QueryParamError) do
        empty_policy.validate!(JSONAPI.parse_query(query_string))
      end
    end
  end

  it "validates page[...] parameters against PaginationStyle and max_page_size" do
    none_policy = JSONAPI::Docs::QueryPolicy.new
    expect_raises(JSONAPI::QueryParamError) do
      none_policy.validate!(JSONAPI.parse_query("page[number]=1"))
    end

    page_num_policy = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
      default_page_size: 25,
      max_page_size: 100,
    )
    page_num_policy.validate!(JSONAPI.parse_query("page[number]=2&page[size]=50"))

    %w[
      page[cursor]=abc
      page[offset]=0
      page[limit]=10
      page[number]=0
      page[number]=abc
      page[size]=0
      page[size]=101
      page[size]=
    ].each do |query_string|
      expect_raises(JSONAPI::QueryParamError) do
        page_num_policy.validate!(JSONAPI.parse_query(query_string))
      end
    end

    cursor_policy = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::Cursor,
      max_page_size: 50,
    )
    cursor_policy.validate!(JSONAPI.parse_query("page[cursor]=opaque&page[size]=50"))
    %w[page[number]=1 page[offset]=0 page[size]=51].each do |query_string|
      expect_raises(JSONAPI::QueryParamError) do
        cursor_policy.validate!(JSONAPI.parse_query(query_string))
      end
    end

    offset_policy = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::Offset,
      max_page_size: 40,
    )
    offset_policy.validate!(JSONAPI.parse_query("page[offset]=0&page[limit]=40"))
    %w[page[offset]=-1 page[number]=1 page[size]=10 page[limit]=0 page[limit]=41].each do |query_string|
      expect_raises(JSONAPI::QueryParamError) do
        offset_policy.validate!(JSONAPI.parse_query(query_string))
      end
    end
  end

  it "merges QueryParams allowlist errors and pagination errors into one QueryParamError" do
    policy = JSONAPI::Docs::QueryPolicy.new(
      sorts: ["title"],
      pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
      max_page_size: 25,
    )

    ex = expect_raises(JSONAPI::QueryParamError) do
      policy.validate!(JSONAPI.parse_query("sort=secret&page[size]=100"))
    end
    ex.errors.map(&.code).should eq(["invalid_sort", "invalid_page"])
  end

  it "emits default_page_size and max_page_size in OpenAPI and rejects invalid bounds" do
    policy = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
      default_page_size: 25,
      max_page_size: 100,
    )
    size_param = policy.to_parameters.find! { |param| param.name == "page[size]" }
    size_json = schema_json(size_param.schema)
    size_json["minimum"].should eq(1)
    size_json["maximum"].should eq(100)
    size_json["default"].should eq(25)
    size_json["example"].should eq(25)

    capped_only = JSONAPI::Docs::QueryPolicy.new(
      pagination: JSONAPI::Docs::PaginationStyle::Offset,
      max_page_size: 10,
    )
    limit_param = capped_only.to_parameters.find! { |param| param.name == "page[limit]" }
    limit_json = schema_json(limit_param.schema)
    limit_json["maximum"].should eq(10)
    limit_json["example"].should eq(10)
    limit_json["default"]?.should be_nil

    expect_raises(ArgumentError) do
      JSONAPI::Docs::QueryPolicy.new(pagination: JSONAPI::Docs::PaginationStyle::PageNumber, default_page_size: 0)
    end
    expect_raises(ArgumentError) do
      JSONAPI::Docs::QueryPolicy.new(pagination: JSONAPI::Docs::PaginationStyle::PageNumber, max_page_size: -5)
    end
    expect_raises(ArgumentError) do
      JSONAPI::Docs::QueryPolicy.new(
        pagination: JSONAPI::Docs::PaginationStyle::PageNumber,
        default_page_size: 50,
        max_page_size: 25,
      )
    end
  end

  it "derives sparse fieldsets from resource classes via fields_for and fields:" do
    derived = JSONAPI::Docs::QueryPolicy.fields_for(Fixtures::AuthorResource, Fixtures::ArticleResource)
    derived["people"].should eq(["name", "twitter"])
    derived["articles"].should eq(["title", "status", "view_count", "word_count", "author", "comments"])

    attrs_only = JSONAPI::Docs::QueryPolicy.fields_for(Fixtures::ArticleResource, include_relationships: false)
    attrs_only["articles"].should eq(["title", "status", "view_count", "word_count"])

    single = JSONAPI::Docs::QueryPolicy.new(fields: Fixtures::AuthorResource)
    single.fields.should eq({"people" => ["name", "twitter"]})

    tuple_policy = JSONAPI::Docs::QueryPolicy.new(fields: {Fixtures::AuthorResource, Fixtures::TagResource})
    tuple_policy.fields.should eq({"people" => ["name", "twitter"], "tags" => ["name"]})

    array_policy = JSONAPI::Docs::QueryPolicy.new(
      fields: [Fixtures::AuthorResource, Fixtures::TagResource],
      include_relationship_fields: false,
    )
    array_policy.fields.should eq({"people" => ["name", "twitter"], "tags" => ["name"]})
  end

  it "accepts mixed Hash(String, String | FilterSpec) for filters" do
    policy = JSONAPI::Docs::QueryPolicy.new(
      filters: {
        "q"      => "Search query",
        "status" => JSONAPI::Docs::FilterSpec.new(
          description: "Publication state",
          schema: JSONAPI::Docs::Schema.string(enum_values: [JSON::Any.new("draft"), JSON::Any.new("published")]),
          example: "published",
        ),
      },
    )

    policy.filter_names.should eq(["q", "status"])
    params = policy.to_parameters
    status_param = params.find! { |param| param.name == "filter[status]" }
    status_json = schema_json(status_param.schema)
    status_json["enum"].as_a.map(&.as_s).should eq(["draft", "published"])
    status_json["example"].should eq("published")
  end
end
