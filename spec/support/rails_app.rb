# frozen_string_literal: true

RSpec.shared_context 'with a rails app' do
  let(:rails_app) do
    ActiveSupport::Dependencies.autoload_once_paths = []
    ActiveSupport::Dependencies.autoload_paths = []
    proxies = RSpec.current_example.metadata[:trusted_proxies]
    spoofing_check = RSpec.current_example.metadata.fetch(:ip_spoofing_check, true)
    Class.new(Rails::Application) do
      # railtie config is shared between app classes, so always reset it
      config.action_dispatch.trusted_proxies = proxies
      config.action_dispatch.ip_spoofing_check = spoofing_check
      config.load_defaults Rails.gem_version.version.to_f
      config.eager_load = false
      config.active_support.deprecation = :stderr

      if Rails.gem_version >= Gem::Version.new('8.2.0.alpha')
        # inflections are frozen on application boot:
        # https://github.com/rails/rails/pull/57922
        # so re-running initialize! causes a frozen error. since we don't really care about inflections
        # in these tests we can just erase the content of the initializer
        config.before_configuration do
          target = Rails.application.initializers.find { |init| init.name == 'active_support.freeze_inflections' }
          target&.instance_variable_set(:@block, ->(_app) {})
        end
      end

      config.middleware.use Rack::Attack if ENV['RACK_ATTACK']
    end
  end

  # these are the same bodies as our fallbacks _except_ we remove one entry from each.
  # this way we can tell when we use the fallback values and when we're using the (mocked)
  # return values from our http calls
  let(:ips_v4_body) do
    ips_v4 = CloudflareRails::FallbackIps::IPS_V4_BODY.dup.split("\n")
    ips_v4.shift
    "#{ips_v4.join("\n")}\n"
  end

  let(:ips_v6_body) do
    ips_v6 = CloudflareRails::FallbackIps::IPS_V6_BODY.dup.split("\n")
    ips_v6.shift
    "#{ips_v6.join("\n")}\n"
  end

  let(:ips_v4_status) { 200 }
  let(:ips_v6_status) { 200 }

  before do
    rails_app

    if ENV['RACK_ATTACK']
      Rack::Attack.throttle('requests per ip', limit: 300, period: 5.minutes) do |request|
        # the request object is a Rack::Request
        # https://www.rubydoc.info/gems/rack/Rack/Request
        request.ip unless request.path.start_with? '/assets/'
      end
    end

    stub_request(:get, 'https://www.cloudflare.com/ips-v4/')
      .to_return(status: ips_v4_status, body: ips_v4_body)

    stub_request(:get, 'https://www.cloudflare.com/ips-v6/')
      .to_return(status: ips_v6_status, body: ips_v6_body)
  end

  after do
    # clear our cache just in case (and if possible)
    Rails.cache&.clear
  end
end
