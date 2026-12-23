require "./spec_helper"

describe "default browser logger parity" do
  it "renders Go DefaultLogger log.LstdFlags lines with the [rod] prefix" do
    io = IO::Memory.new
    backend = Rod::Util::Defaults::LoggerBackend.new(io)
    timestamp = Time.local(2026, 11, 23, 4, 34, 41)
    entry = Log::Entry.new(
      "rod",
      Log::Severity::Info,
      "[wait] load <Page>",
      Log::Metadata.empty,
      nil,
      timestamp: timestamp
    )

    backend.write(entry)

    io.to_s.should eq("2026/11/23 04:34:41 [rod] [wait] load <Page>\n")
  end

  it "uses the Go-style backend for the default browser logger" do
    logger = Rod::Util::Defaults.logger

    logger.source.should eq("rod")
    logger.backend.should be_a(Rod::Util::Defaults::LoggerBackend)
  end
end
