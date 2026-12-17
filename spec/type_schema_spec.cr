require "./spec_helper"

describe JSONAPI::Docs::TypeSchema do
  it "maps Crystal primitives and standard value types to OpenAPI 3.1 schemas" do
    schema_json(JSONAPI::Docs::TypeSchema.for(String))["type"].should eq("string")
    schema_json(JSONAPI::Docs::TypeSchema.for(Bool))["type"].should eq("boolean")

    int32 = schema_json(JSONAPI::Docs::TypeSchema.for(Int32))
    int32["type"].should eq("integer")
    int32["format"].should eq("int32")

    uint32 = schema_json(JSONAPI::Docs::TypeSchema.for(UInt32))
    uint32["type"].should eq("integer")
    uint32["minimum"].should eq(0)

    int64 = schema_json(JSONAPI::Docs::TypeSchema.for(Int64))
    int64["format"].should eq("int64")

    f64 = schema_json(JSONAPI::Docs::TypeSchema.for(Float64))
    f64["type"].should eq("number")
    f64["format"].should eq("double")

    schema_json(JSONAPI::Docs::TypeSchema.for(Time))["format"].should eq("date-time")
    schema_json(JSONAPI::Docs::TypeSchema.for(UUID))["format"].should eq("uuid")
    schema_json(JSONAPI::Docs::TypeSchema.for(URI))["format"].should eq("uri")
  end

  it "uses OpenAPI 3.1 type arrays and anyOf for nilable and union types (never nullable: true)" do
    nilable = schema_json(JSONAPI::Docs::TypeSchema.for(String?))
    nilable["type"].as_a.map(&.as_s).should eq(["string", "null"])
    nilable["nullable"]?.should be_nil

    multi = schema_json(JSONAPI::Docs::TypeSchema.for(Int32 | String | Nil))
    branches = multi["anyOf"].as_a
    branches.size.should eq(3)
    branches.map(&.["type"].as_s).should contain("null")
  end

  it "maps Crystal enums using underscore names matching Enum#to_json and flags as integers" do
    status = schema_json(JSONAPI::Docs::TypeSchema.for(Fixtures::PostStatus))
    status["type"].should eq("string")
    status["enum"].as_a.map(&.as_s).should eq(["draft", "in_review", "published"])

    flags = schema_json(JSONAPI::Docs::TypeSchema.for(Fixtures::AccessFlags))
    flags["type"].should eq("integer")
  end

  it "maps Array, Set, Hash, and JSON::Serializable input structs respecting JSON::Field" do
    arr = schema_json(JSONAPI::Docs::TypeSchema.for(Array(Int32)))
    arr["type"].should eq("array")
    arr["items"]["type"].should eq("integer")

    map = schema_json(JSONAPI::Docs::TypeSchema.for(Hash(String, Float64)))
    map["type"].should eq("object")
    map["additionalProperties"]["type"].should eq("number")

    input = schema_json(JSONAPI::Docs::TypeSchema.for_input(Fixtures::CreateArticleInput))
    props = input["properties"].as_h
    props.has_key?("title").should be_true
    props.has_key?("body").should be_true
    props.has_key?("status").should be_true
    props.has_key?("published_at").should be_true
    props.has_key?("internal_token").should be_false
    props.has_key?("computed_slug").should be_false

    required = input["required"].as_a.map(&.as_s)
    required.should eq(["title", "body"])
  end

  it "reads JSONAPI::Docs::Field annotations on JSON::Serializable structs including falsy values" do
    schema = schema_json(JSONAPI::Docs::TypeSchema.for_input(Fixtures::AnnotatedCalcInput))
    props = schema["properties"].as_h

    zip = props["zip_code"]
    zip["description"].should eq("ZIP code for location lookup")
    zip["example"].should eq("94107")
    zip["pattern"].should eq("^[0-9]{5}$")
    zip["minLength"].should eq(5)
    zip["maxLength"].should eq(5)

    kwh = props["monthly_kwh"]
    kwh["description"].should eq("Monthly kWh usage")
    kwh["example"].should eq(500)
    kwh["default"].should eq(0)
    kwh["minimum"].should eq(0)
    kwh["maximum"].should eq(100000)
    kwh["deprecated"].should be_false
    kwh["readOnly"].should be_false
    kwh["writeOnly"].should be_true
    kwh["format"].should eq("double")

    tier = props["tier"]
    tier["enum"].as_a.map(&.as_s).should eq(["residential", "commercial"])
    tier["deprecated"].should be_true
  end

  it "supports customizing input schemas via InputSchemaBuilder block" do
    customized = JSONAPI::Docs::TypeSchema.for_input(Fixtures::AnnotatedCalcInput) do |input|
      input.field(:zip_code, description: "Overridden ZIP", required: true)
      input.attribute(:tier, example: "residential", required: false)
    end

    json = schema_json(customized)
    json["properties"]["zip_code"]["description"].should eq("Overridden ZIP")
    json["properties"]["tier"]["example"].should eq("residential")
    json["required"].as_a.map(&.as_s).should eq(["zip_code"])
  end
end
