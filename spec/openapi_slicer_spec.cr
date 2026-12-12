require "./spec_helper"

describe JSONAPI::Docs::OpenAPISlicer do
  it "keeps only operations for the chosen tags and prunes unreferenced components" do
    raw = <<-JSON
      {
        "openapi": "3.0.3",
        "info": {"title": "Big API", "version": "1"},
        "tags": [{"name": "Profiles"}, {"name": "Billing"}],
        "paths": {
          "/profiles": {
            "parameters": [{"$ref": "#/components/parameters/PageSize"}],
            "get": {
              "tags": ["Profiles"],
              "responses": {"200": {"content": {"application/vnd.api+json": {"schema": {"$ref": "#/components/schemas/ProfileList"}}}}}
            }
          },
          "/invoices": {
            "get": {
              "tags": ["Billing"],
              "responses": {"200": {"content": {"application/vnd.api+json": {"schema": {"$ref": "#/components/schemas/Invoice"}}}}}
            }
          }
        },
        "components": {
          "parameters": {
            "PageSize": {"name": "page[size]", "in": "query", "schema": {"type": "integer"}},
            "Unused": {"name": "x", "in": "query", "schema": {"type": "string"}}
          },
          "schemas": {
            "ProfileList": {"type": "object", "properties": {"data": {"type": "array", "items": {"$ref": "#/components/schemas/Profile"}}}},
            "Profile": {"type": "object", "properties": {"type": {"type": "string"}}},
            "Invoice": {"type": "object"}
          },
          "securitySchemes": {"key": {"type": "apiKey", "in": "header", "name": "Authorization"}}
        }
      }
      JSON

    sliced = JSON.parse(JSONAPI::Docs::OpenAPISlicer.slice(raw, tags: ["Profiles"], title_suffix: "Audience"))

    sliced["info"]["title"].should eq("Big API: Audience")
    sliced["paths"].as_h.keys.should eq(["/profiles"])
    sliced["paths"]["/profiles"]["parameters"].as_a.size.should eq(1)
    sliced["tags"].as_a.map(&.["name"].as_s).should eq(["Profiles"])
    sliced["components"]["schemas"].as_h.keys.sort!.should eq(["Profile", "ProfileList"])
    sliced["components"]["parameters"].as_h.keys.should eq(["PageSize"])
    sliced["components"]["securitySchemes"].as_h.keys.should eq(["key"])

    doc = JSONAPI::Docs::OpenAPILoader.from_json(sliced.to_json)
    doc.operations.map(&.path).should eq(["/profiles"])
  end
end
