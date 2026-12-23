require "./spec_helper"

private class MustPageJoinPage < Rod::Page
  def initialize(browser : Rod::Browser)
    super(browser, Rod::TargetID.new("join-target"))
  end
end

private class MustPageJoinBrowser < Rod::Browser
  getter requested_urls = [] of String

  def page(url : String = "about:blank") : Rod::Page
    @requested_urls << url
    MustPageJoinPage.new(self)
  end
end

describe "must_page variadic URL join parity" do
  it "joins url parts with / like go Browser.MustPage(url ...string)" do
    browser = MustPageJoinBrowser.new
    browser.must_page("https://example.test", "path", "to", "page")

    browser.requested_urls.should eq(["https://example.test/path/to/page"])
  end

  it "keeps single-argument and empty-argument calls working" do
    browser = MustPageJoinBrowser.new
    browser.must_page("https://example.test/path")
    browser.must_page

    # go: strings.Join(nil, "/") is ""; Browser.Page treats an empty URL as
    # about:blank without a navigation request.
    browser.requested_urls.should eq(["https://example.test/path", ""])
  end

  it "forwards variadic arguments through the page! bang alias" do
    browser = MustPageJoinBrowser.new
    browser.page!("https://example.test", "a", "b")
    browser.page!

    browser.requested_urls.should eq(["https://example.test/a/b", ""])
  end
end
