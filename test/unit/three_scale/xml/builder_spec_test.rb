require 'minitest_spec_helper'

describe ThreeScale::XML::Builder do
  include TestHelpers::XmlAssertions

  let(:builder) { ThreeScale::XML::Builder.new }

  it "works with hash" do
    object = { :key => 'value' }
    options = {:root => 'hash', :builder => builder }

    assert_equal_xml "<hash><key>value</key></hash>",
                     object.to_xml(options)
  end

  it "yields initial block" do
    builder = ThreeScale::XML::Builder.new do |xml|
      xml.root do
        xml.element
      end
    end

    assert_equal_xml "<root><element/></root>",
      builder.to_xml
  end

  it "builds element even is symbol is passed" do
    builder.root do |xml|
      xml.period :week
    end

    assert_equal_xml "<root><period>week</period></root>",
      builder.to_xml
  end

  it "builds xml" do
    builder.root do
      builder.element 'value'
    end

    assert_equal_xml "<root><element>value</element></root>",
                     builder.to_xml

  end

  it "escapes text and attributes while preserving symbol values and tag names" do
    builder.root do |xml|
      xml.id_ 42
      xml.tag!(:custom_field, :week, description: 'A & "B" < C')
      xml.message 'A & B < C > D'
    end

    xml_output = builder.to_xml

    assert_includes xml_output, 'description="A &amp; &quot;B&quot; &lt; C"'
    assert_includes xml_output, '<message>A &amp; B &lt; C &gt; D</message>'

    document = Nokogiri::XML(xml_output)

    assert_equal '42', document.at_xpath('/root/id').text
    assert_equal 'week', document.at_xpath('/root/custom_field').text
    assert_equal 'A & "B" < C', document.at_xpath('/root/custom_field')['description']
    assert_equal 'A & B < C > D', document.at_xpath('/root/message').text
    assert_empty document.errors
  end

  it "has << method" do
    builder.root do |xml|
      xml << "<element/>"
    end

    assert_equal_xml "<root><element/></root>",
      builder.to_xml
  end

  it "has tag! method" do
    builder.root do
      builder.tag!('what-ever', attr: 'value') do
        builder.nested
      end
    end

    assert_equal_xml "<root><what-ever attr='value'><nested/></what-ever></root>",
      builder.to_xml
  end

  it "writes tags without caching their names as Builder methods" do
    Builder::XmlBase.stubs(:cache_method_calls).returns(true)
    markup_class = builder.instance_eval do
      class << @builder
        self
      end
    end

    builder.dynamic_tag

    assert_empty markup_class.instance_methods(false).grep(:dynamic_tag)
  end

  describe "xml object" do
    let(:xml) { builder.to_xml }
    let(:builder) do
      ThreeScale::XML::Builder.new do |xml|
        xml.root do |xml|
          xml.attribute "value"
        end
      end
    end

    it "delegates useful methods" do
      builder.to_s.must_equal(xml)
      builder.to_str.must_equal(xml)
      builder.as_json.must_equal(xml)
    end
  end
end
