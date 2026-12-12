require "spec"
require "jsonapi"
require "uuid"
require "uri"
require "../src/jsonapi_docs"

module Fixtures
  enum PostStatus
    Draft
    InReview
    Published
  end

  @[Flags]
  enum AccessFlags
    Read
    Write
  end

  struct NestedMeta
    include JSON::Serializable
    getter source : String
    getter score : Float64?
  end

  struct CreateArticleInput
    include JSON::Serializable

    getter title : String
    getter body : String
    getter status : PostStatus = PostStatus::Draft

    @[JSON::Field(key: "published_at")]
    getter published_at : Time?

    @[JSON::Field(ignore: true)]
    getter internal_token : String = ""

    @[JSON::Field(ignore_deserialize: true)]
    getter computed_slug : String?
  end

  class TagResource
    include JSONAPI::Resource

    jsonapi_type "tags"
    jsonapi_attributes :name

    getter id : Int32
    getter name : String

    def initialize(@id : Int32, @name : String)
    end
  end

  class AuthorResource
    include JSONAPI::Resource

    jsonapi_type "people"
    jsonapi_attributes :name, :twitter

    getter id : Int32
    getter name : String
    getter twitter : String?

    def initialize(@id : Int32, @name : String, @twitter : String? = nil)
    end
  end

  class CommentResource
    include JSONAPI::Resource

    jsonapi_type "comments"
    jsonapi_attributes :body, :created_at
    jsonapi_has_one :author

    getter id : Int32
    getter body : String
    getter created_at : Time
    getter author : AuthorResource

    def initialize(@id : Int32, @body : String, @created_at : Time, @author : AuthorResource)
    end
  end

  class ArticleResource
    include JSONAPI::Resource

    jsonapi_type "articles"
    jsonapi_attributes :title, :status, :view_count
    jsonapi_attribute :word_count do
      42
    end
    jsonapi_has_one :author
    jsonapi_has_many :comments

    getter id : UUID
    getter title : String
    getter status : PostStatus
    getter view_count : Int64
    getter author : AuthorResource | JSONAPI::ResourceRef
    getter comments : Array(CommentResource)

    def initialize(
      @id : UUID,
      @title : String,
      @status : PostStatus,
      @view_count : Int64,
      @author : AuthorResource | JSONAPI::ResourceRef,
      @comments : Array(CommentResource) = [] of CommentResource,
    )
    end

    def jsonapi_lid : String?
      nil
    end
  end
end

def schema_json(schema : JSONAPI::Docs::Schema) : JSON::Any
  JSON.parse(String.build { |io| JSON.build(io) { |json| schema.to_json(json) } })
end
