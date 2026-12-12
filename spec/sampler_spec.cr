require "./spec_helper"

describe JSONAPI::Docs::Sampler do
  it "infers resources, nullable types, relationships, pagination, and examples from JSON:API payloads" do
    anime_payload = <<-JSON
      {
        "data": [
          {
            "id": "1",
            "type": "anime",
            "attributes": {
              "slug": "cowboy-bebop",
              "episodeCount": 26,
              "averageRating": 88.5,
              "nsfw": false,
              "createdAt": "2013-02-20T16:00:13.609Z",
              "posterUrl": "https://media.example.test/poster.jpg",
              "endDate": null
            },
            "relationships": {
              "categories": {
                "links": {"related": "https://kitsu.app/api/edge/anime/1/categories"},
                "data": [
                  {"type": "categories", "id": "10"}
                ]
              },
              "franchise": {
                "data": null
              }
            }
          },
          {
            "id": "2",
            "type": "anime",
            "attributes": {
              "slug": "trigun",
              "episodeCount": 26,
              "averageRating": 82.1,
              "nsfw": false,
              "createdAt": "2013-02-20T16:00:13.609Z",
              "posterUrl": "https://media.example.test/trigun.jpg",
              "endDate": "1998-09-30T00:00:00Z"
            },
            "relationships": {
              "categories": {
                "data": [
                  {"type": "categories", "id": "10"}
                ]
              },
              "franchise": {
                "data": {"type": "franchises", "id": "5"}
              }
            }
          }
        ],
        "included": [
          {
            "id": "10",
            "type": "categories",
            "attributes": {
              "title": "Action"
            }
          }
        ],
        "links": {
          "first": "https://kitsu.app/api/edge/anime?page[limit]=2&page[offset]=0",
          "next": "https://kitsu.app/api/edge/anime?page[limit]=2&page[offset]=2"
        }
      }
      JSON

    doc = JSONAPI::Docs::Sampler.from_responses(
      title: "Kitsu Sampled API",
      base_url: "https://kitsu.app/api/edge",
      samples: [
        {JSONAPI::Docs::SampleEndpoint.new(path: "/anime", summary: "List anime", tag: "Catalog"), anime_payload},
      ],
    )

    doc.title.should eq("Kitsu Sampled API")
    doc.resources.keys.should eq(["anime", "categories"])

    anime = doc.resources["anime"]
    anime.attributes["slug"].example.should eq(JSON::Any.new("cowboy-bebop"))
    anime.attributes["createdAt"].schema.format.should eq("date-time")
    anime.attributes["posterUrl"].schema.format.should eq("uri")
    anime.attributes["endDate"].schema.type.should eq(["string", "null"])
    anime.attributes["episodeCount"].schema.type.should eq("integer")
    anime.attributes["averageRating"].schema.type.should eq("number")
    anime.attributes["nsfw"].schema.type.should eq("boolean")

    anime.relationships["categories"].to_many?.should be_true
    anime.relationships["categories"].target_types.should eq(["categories"])
    anime.relationships["categories"].include_links?.should be_true
    anime.relationships["franchise"].nullable?.should be_true
    anime.relationships["franchise"].target_types.should eq(["franchises"])

    doc.operations.map(&.path).should eq(["/anime", "/anime/{id}"])
    list_params = doc.operations.first.parameters.map(&.name)
    list_params.should contain("include")
    list_params.should contain("page[offset]")
    list_params.should contain("page[limit]")

    parsed = JSON.parse(doc.to_openapi_json)
    parsed["openapi"].should eq("3.1.0")
    html = doc.to_html(spec_url: "openapi.json")
    html.should contain("cowboy-bebop")
    html.should contain("Action")
  end

  it "redacts personal data from sampled examples by default" do
    payload = <<-JSON
      {
        "data": [
          {
            "type": "users",
            "id": "1",
            "attributes": {"displayName": "Jane Smith", "joinedAt": "2024-01-02T03:04:05Z", "postCount": 12}
          },
          {
            "type": "events",
            "id": "2",
            "attributes": {
              "title": "Harbor cleanup",
              "contact_email": "jane@city.gov",
              "summary": "Call 617-555-1234 or write jane@city.gov",
              "venue": {"street": "1 City Hall Sq", "city": "Boston"}
            }
          }
        ]
      }
      JSON
    endpoint = JSONAPI::Docs::SampleEndpoint.new(path: "/mixed")

    doc = JSONAPI::Docs::Sampler.from_responses(title: "Mixed", base_url: "https://x.test", samples: [{endpoint, payload}])

    users = doc.resources["users"]
    users.attributes["displayName"].example.should eq(JSON::Any.new("[redacted]"))
    users.attributes["joinedAt"].example.should eq(JSON::Any.new("2024-01-02T03:04:05Z"))
    users.attributes["postCount"].example.should eq(JSON::Any.new(12_i64))

    events = doc.resources["events"]
    events.attributes["title"].example.should eq(JSON::Any.new("Harbor cleanup"))
    events.attributes["contact_email"].example.should eq(JSON::Any.new("[redacted]"))
    events.attributes["summary"].example.should eq(JSON::Any.new("Call 555-555-0100 or write user@example.com"))
    venue_props = events.attributes["venue"].schema.properties || fail("venue schema missing properties")
    venue_props["street"].example.should eq(JSON::Any.new("[redacted]"))
    venue_props["city"].example.should eq(JSON::Any.new("Boston"))

    html = doc.to_html
    html.should_not contain("Jane Smith")
    html.should_not contain("jane@city.gov")
    html.should_not contain("617-555-1234")

    raw = JSONAPI::Docs::Sampler.from_responses(
      title: "Raw", base_url: "https://x.test", samples: [{endpoint, payload}], redact_personal_data: false,
    )
    raw.resources["users"].attributes["displayName"].example.should eq(JSON::Any.new("Jane Smith"))
  end
end
