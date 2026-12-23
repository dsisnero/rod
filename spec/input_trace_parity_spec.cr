require "./spec_helper"

private class InputTracePage < Rod::Page
  getter calls = [] of String
  getter overlays = [] of String

  def initialize(browser : Rod::Browser = Rod::Browser.new)
    super(browser, Rod::TargetID.new("input-trace-target"))
  end

  def call(context : HTTP::Client::Context?, session_id : String?, method : String, params : JSON::Any) : Bytes
    @calls << method
    %({}).to_slice
  end

  def overlay(left : Float64, top : Float64, width : Float64, height : Float64, msg : String) : Proc(Nil)
    @overlays << msg
    -> { }
  end
end

private class InputTraceElement < Rod::Element
  getter events = [] of String
  getter overlay_messages = [] of String
  property fail_hover = false
  property fail_interactable = false
  property fail_writable = false
  property fail_focus = false

  def initialize(page : InputTracePage)
    object = ::Cdp::Runtime::RemoteObject.from_json(%({"type":"object","objectId":"input-trace-obj","description":"div"}))
    super(object, page)
  end

  def overlay(msg : String) : Proc(Nil)
    @overlay_messages << msg
    -> { }
  end

  def focus : Nil
    @events << "focus"
    raise "focus failed" if @fail_focus
  end

  def hover : Nil
    @events << "hover"
    raise "hover failed" if @fail_hover
  end

  def wait_enabled : Nil
    @events << "wait_enabled"
  end

  def wait_writable : Nil
    @events << "wait_writable"
    raise "writable failed" if @fail_writable
  end

  def wait_interactable : Rod::Point
    @events << "wait_interactable"
    raise "not interactable" if @fail_interactable
    Rod::Point.new(1.0, 2.0)
  end

  def scroll_into_view : Nil
    @events << "scroll_into_view"
  end

  def evaluate(js : String, *params) : ::Cdp::Runtime::RemoteObject
    @events << "evaluate:js"
    ::Cdp::Runtime::RemoteObject.from_json(%({"type":"boolean","value":true}))
  end

  def evaluate(opts : Rod::EvalOptions) : ::Cdp::Runtime::RemoteObject
    @events << "evaluate:opts"
    ::Cdp::Runtime::RemoteObject.from_json(%({"type":"boolean","value":true}))
  end
end

private def capture_input_traces(browser : Rod::Browser, events : Array(String)) : Nil
  browser.logger(Rod::Util::Utils.log { |list| events << "trace:#{list.join(" ")}" })
  browser.trace(true)
end

describe "input trace ordering and formatting parity" do
  it "does not trace Element#click when hover or enabled checks fail like go" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)
    element.fail_hover = true

    expect_raises(Exception, "hover failed") { element.click }

    events.should be_empty
  end

  it "does not trace Element#tap when interactable checks fail like go" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)
    element.fail_interactable = true

    expect_raises(Exception, "not interactable") { element.tap }

    events.should be_empty
  end

  it "traces select_text only after focus like go" do
    browser = Rod::Browser.new
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)
    events = element.events
    capture_input_traces(browser, events)

    element.select_text("foo")

    events.size.should eq(3)
    events[0].should eq("focus")
    events[1].should start_with("trace:[input] select text: foo")
    events[2].should eq("evaluate:opts")
    element.overlay_messages.size.should eq(1)
  end

  it "does not trace select helpers when focus fails like go" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)
    element.fail_focus = true

    expect_raises(Exception, "focus failed") { element.select_text("foo") }
    expect_raises(Exception, "focus failed") { element.select_all_text }

    events.should be_empty
  end

  it "does not trace input_time/input_color before wait checks like go" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)
    element.fail_writable = true

    expect_raises(Exception, "writable failed") { element.input_time(Time.utc(2026, 11, 21, 8, 45)) }
    expect_raises(Exception, "writable failed") { element.input_color("#ff0000") }

    events.should be_empty
  end

  it "formats set_files with go's slice formatting" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)
    element = InputTraceElement.new(page)

    element.set_files(["/tmp/rod-a", "/tmp/rod-b"])

    events.size.should eq(1)
    events.first.should contain("set files: [/tmp/rod-a /tmp/rod-b]")
  end

  it "formats mouse scroll coordinates with two decimal places like go" do
    browser = Rod::Browser.new
    events = [] of String
    capture_input_traces(browser, events)
    page = InputTracePage.new(browser)

    page.mouse.scroll(10.0, 20.0, 0)

    events.size.should eq(1)
    events.first.should contain("scroll (10.00, 20.00)")
  end
end
