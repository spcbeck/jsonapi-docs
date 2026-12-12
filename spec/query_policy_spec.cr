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
end
