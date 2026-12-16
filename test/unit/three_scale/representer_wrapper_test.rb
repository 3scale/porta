# frozen_string_literal: true

require 'test_helper'

class ThreeScale::RepresenterWrapperTest < ActiveSupport::TestCase
  class Record
    attr_reader :id, :name

    def initialize(id:, name:)
      @id = id
      @name = name
    end

    def to_param
      "record-#{id}"
    end

    private

    def private_name
      name
    end
  end

  class InlineRepresenter < ThreeScale::RepresenterWrapper
    wraps_representer(Module.new do
      include ThreeScale::JSONRepresenter

      wraps_resource

      property :id
      property :name
    end)
  end

  class InlineCollectionRepresenter < ThreeScale::CollectionRepresenter
    include ThreeScale::JSONRepresenter
    include Roar::JSON::Collection

    wraps_collection :records
    items extend: InlineRepresenter
  end

  class InlinePropertyRepresenter < ThreeScale::Representer
    include ThreeScale::JSONRepresenter

    wraps_resource :result
    property :record, decorator: InlineRepresenter, wrap: false
  end

  test 'prepares an inline representer wrapper without extending the record' do
    record = Record.new(id: 42, name: 'Example')

    representer = InlineRepresenter.prepare(record)

    assert_instance_of InlineRepresenter, representer
    assert_same record, representer.record
    assert_equal 'record-42', representer.to_param
    assert_equal 'Example', representer.name
    assert_equal '{"record":{"id":42,"name":"Example"}}', representer.to_json
    assert_equal Record.ancestors, record.singleton_class.ancestors.drop(1)
    assert_empty record.singleton_methods
  end

  test 'uses the wrapper from collection items' do
    records = [Record.new(id: 1, name: 'First'), Record.new(id: 2, name: 'Second')]
    collection = InlineCollectionRepresenter.new(records)

    assert_equal '{"records":[{"record":{"id":1,"name":"First"}},{"record":{"id":2,"name":"Second"}}]}', collection.to_json
    records.each do |record|
      assert_equal Record.ancestors, record.singleton_class.ancestors.drop(1)
      assert_empty record.singleton_methods
    end
  end

  test 'delegates public record methods and retains wrapper serialization' do
    record = Record.new(id: 42, name: 'Example')
    representer = InlineRepresenter.prepare(record)

    assert_respond_to representer, :name
    assert_equal record.name, representer.name
    assert_not_respond_to representer, :private_name
    assert_raises(NoMethodError) { representer.private_name }
    assert_equal({ 'record' => record.as_json }, representer.as_json)
  end

  test 'prepares the wrapper for a nested decorator property' do
    record = Record.new(id: 42, name: 'Example')
    result = Struct.new(:record).new(record)
    wrapper = InlineRepresenter.prepare(record)

    InlineRepresenter.expects(:prepare).with(record).returns(wrapper)

    representer = InlinePropertyRepresenter.prepare(result)
    assert_equal '{"result":{"record":{"id":42,"name":"Example"}}}', representer.to_json
  end
end
