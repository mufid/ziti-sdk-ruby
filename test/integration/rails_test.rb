require "integration_test"
require "puma_process"

class RailsTest < IntegrationTest
  RAILS_APP = <<~RUBY
    require "action_controller/railtie"

    class ZitiTestApp < Rails::Application
      config.root = __dir__
      config.eager_load = false
      config.secret_key_base = "test"
      config.hosts.clear
      config.logger = Logger.new(File::NULL)
      routes.append { root to: "greetings#show" }
    end

    class GreetingsController < ActionController::Base
      def show
        render plain: "Hello \#{request.env["puma.socket"].caller_id}, from Rails \#{Rails.version}"
      end
    end

    ZitiTestApp.initialize!
    run ZitiTestApp
  RUBY

  def teardown
    @puma&.cleanup
  end

  def test_a_rails_controller_action_answers_over_ziti
    @puma = PumaProcess.new(rackup: RAILS_APP, identity: server_identity, service: ZitiNetwork::SERVICE).start

    assert_equal [200, "Hello ruby-client, from Rails #{Gem.loaded_specs["rails"].version}"], http_get
  end
end
