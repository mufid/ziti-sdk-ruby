require "test_helper"
require "ziti/puma"
require "stringio"

class PumaBindTest < Minitest::Test
  Bind = Ziti::Puma::Bind

  def test_reads_service_and_identity_from_the_url
    bind = Bind.parse("ziti://my-app?identity=/etc/ziti/app.json", env: {})

    assert_equal Bind.new(service: "my-app", identity: "/etc/ziti/app.json"), bind
  end

  def test_percent_decodes_the_service_and_the_identity_path
    bind = Bind.parse("ziti://my%20app%40prod?identity=%2Fhome%2Fme%2Fmy%20id.json", env: {})

    assert_equal "my app@prod", bind.service
    assert_equal "/home/me/my id.json", bind.identity
  end

  def test_keeps_the_case_of_the_service
    assert_equal "MyApp_v2.web", Bind.parse("ziti://MyApp_v2.web?identity=x", env: {}).service
  end

  def test_identity_falls_back_to_ziti_identity_holding_a_path
    bind = Bind.parse("ziti://my-app", env: {"ZITI_IDENTITY" => "/run/secrets/ziti.json"})

    assert_equal "/run/secrets/ziti.json", bind.identity
  end

  def test_identity_falls_back_to_ziti_identity_holding_the_json
    json = '{"ztAPI":"https://ctrl:1280","id":{"key":"pem:abc","cert":"pem:def"}}'

    assert_equal json, Bind.parse("ziti://my-app", env: {"ZITI_IDENTITY" => json}).identity
  end

  def test_the_url_identity_wins_over_ziti_identity
    bind = Bind.parse("ziti://my-app?identity=/a.json", env: {"ZITI_IDENTITY" => "/b.json"})

    assert_equal "/a.json", bind.identity
  end

  def test_without_any_identity_the_error_names_both_ways_to_give_one
    error = assert_raises(ArgumentError) { Bind.parse("ziti://my-app", env: {}) }

    assert_includes error.message, "?identity="
    assert_includes error.message, "ZITI_IDENTITY"
  end

  def test_an_empty_ziti_identity_counts_as_missing
    assert_raises(ArgumentError) { Bind.parse("ziti://my-app", env: {"ZITI_IDENTITY" => ""}) }
  end

  def test_a_url_without_a_service_is_rejected
    error = assert_raises(ArgumentError) { Bind.parse("ziti://?identity=/a.json", env: {}) }

    assert_includes error.message, "service"
  end

  def test_another_scheme_is_rejected
    assert_raises(ArgumentError) { Bind.parse("tcp://127.0.0.1:3000", env: {"ZITI_IDENTITY" => "/a.json"}) }
  end

  def test_a_bad_ziti_url_stops_the_boot_and_leaves_the_other_binds_alone
    log = Puma::LogWriter.new(StringIO.new, StringIO.new)
    binder = Puma::Binder.new(log, {max_threads: 1, workers: 0, rack_url_scheme: nil})

    with_env("ZITI_IDENTITY" => nil) do
      assert_raises(ArgumentError) { binder.parse(["tcp://127.0.0.1:0", "ziti://my-app"]) }
    end
    assert_equal 1, binder.ios.size
  ensure
    binder.close
  end
end
