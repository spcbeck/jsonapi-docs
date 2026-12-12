require "./spec_helper"

describe JSONAPI::Docs::ComplianceAuditor do
  it "classifies strict JSON:API v1.1 responses accurately" do
    body = %({"jsonapi":{"version":"1.1"},"data":[{"type":"articles","id":"1","attributes":{"title":"Hi"}}]})
    info = JSONAPI::Docs::ComplianceAuditor.audit(
      content_type: "application/vnd.api+json",
      raw_bodies: [body],
      queries: ["page[limit]=3&include=author"],
    )

    info.level.should eq(JSONAPI::Docs::ComplianceLevel::Strict)
    info.spec_version.should eq("1.1")
    info.notes.first.should contain("Passes")
  end

  it "flags charset parameters on application/vnd.api+json as MinorQuirk" do
    body = %({"data":[{"type":"books","id":"1","attributes":{"title":"Book"}}]})
    info = JSONAPI::Docs::ComplianceAuditor.audit(
      content_type: "application/vnd.api+json; charset=utf-8",
      raw_bodies: [body],
    )

    info.level.should eq(JSONAPI::Docs::ComplianceLevel::MinorQuirk)
    info.notes.first.should contain("charset=utf-8")
  end

  it "flags wrong Content-Type, rejected Accept, reserved attribute names, and bare params as Partial" do
    body = %({"data":[{"type":"routes","id":"Red","attributes":{"type":1,"name":"Red"},"relationships":{"name":{"data":null}}}]})
    info = JSONAPI::Docs::ComplianceAuditor.audit(
      content_type: "application/json",
      raw_bodies: [body],
      queries: ["page=1&page_size=3"],
      rejected_jsonapi_accept: true,
    )

    info.level.should eq(JSONAPI::Docs::ComplianceLevel::Partial)
    joined = info.notes.join("\n")
    joined.should contain("406 Not Acceptable")
    joined.should contain("application/json")
    joined.should contain("reserved attribute name")
    joined.should contain("Shares field names")
    joined.should contain("page_size")
  end

  it "audits OpenAPI-loaded Document media types and resource schemas statically" do
    strict_doc = JSONAPI::Docs.build(title: "Strict OpenAPI", version: "1.0.0") do |api|
      api.resource(Fixtures::AuthorResource)
      api.get("/authors", collection: Fixtures::AuthorResource)
    end
    strict_audit = JSONAPI::Docs::ComplianceAuditor.audit_document(strict_doc)
    strict_audit.level.should eq(JSONAPI::Docs::ComplianceLevel::Strict)

    partial_doc = JSONAPI::Docs.build(title: "Partial OpenAPI", version: "1.0.0") do |api|
      api.add_operation(JSONAPI::Docs::OperationSpec.new(
        method: "get",
        path: "/facilities",
        responses: [JSONAPI::Docs::ResponseSpec.new(
          status: 200,
          description: "OK",
          schema: JSONAPI::Docs::Schema.object,
          media_type: "application/json",
        )],
      ))
    end
    partial_audit = JSONAPI::Docs::ComplianceAuditor.audit_document(partial_doc)
    partial_audit.level.should eq(JSONAPI::Docs::ComplianceLevel::Partial)
    partial_audit.notes.first.should contain("application/json")
  end
end
