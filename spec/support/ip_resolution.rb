# frozen_string_literal: true

RSpec.shared_context 'with ip resolution helpers' do
  let(:base_ip) { '1.2.3.4' }
  let(:non_cf_ip) { '8.8.4.4' }
  let(:cf_ip) { '197.234.240.1' }
  let(:cf_env) do
    {
      # the edge doesn't list itself in X-Forwarded-For
      'HTTP_X_FORWARDED_FOR' => base_ip,
      'REMOTE_ADDR' => cf_ip
    }
  end
  let(:non_cf_env) do
    {
      'HTTP_X_FORWARDED_FOR' => "#{base_ip}, #{non_cf_ip}",
      'REMOTE_ADDR' => non_cf_ip
    }
  end
  let(:cf_proxy_env) do
    {
      'HTTP_X_FORWARDED_FOR' => "#{base_ip}, #{cf_ip}, 127.0.0.1",
      'REMOTE_ADDR' => '127.0.0.1'
    }
  end
  let(:non_cf_proxy_env) do
    {
      'HTTP_X_FORWARDED_FOR' => "#{base_ip}, #{non_cf_ip}, 127.0.0.1",
      'REMOTE_ADDR' => '127.0.0.1'
    }
  end

  before do
    class FooController < ActionController::Base
      def index
        render status: :ok, json: { ip: request.ip, remote_ip: request.remote_ip }
      end
    end

    rails_app.initialize!
    rails_app.routes.draw do
      root to: 'foo#index', format: 'json'
    end
  end

  # based on code from https://github.com/rails/rails/blob/7f18ea14c893cb5c9f04d4fda9661126758332b5/railties/test/application/middleware/remote_ip_test.rb
  def remote_ip(env = {})
    remote_ip = nil
    env = Rack::MockRequest.env_for('/').merge(env).merge!(
      'action_dispatch.show_exceptions' => false,
      'action_dispatch.key_generator' => ActiveSupport::KeyGenerator.new('b3c631c314c0bbca50c1b2843150fe33')
    )

    endpoint = proc do |e|
      remote_ip = ActionDispatch::Request.new(e).remote_ip
      [200, {}, [remote_ip]]
    end

    rails_app.middleware.build(endpoint).call(env)
    # return our ip _and_ our env hash
    [remote_ip, env]
  end

  def ip(env = {})
    ip = nil
    env = Rack::MockRequest.env_for('/').merge(env).merge!(
      'action_dispatch.show_exceptions' => false,
      'action_dispatch.key_generator' => ActiveSupport::KeyGenerator.new('b3c631c314c0bbca50c1b2843150fe33')
    )

    endpoint = proc do |e|
      ip = ActionDispatch::Request.new(e).ip
      [200, {}, [ip]]
    end

    rails_app.middleware.build(endpoint).call(env)
    # return our ip _and_ our env hash
    [ip, env]
  end
end

RSpec.shared_examples 'it gets the correct ip address from rack' do
  it 'resolves the expected ip' do
    expect(subject[0]).to eq(expected_ip)
    if ENV['RACK_ATTACK']
      expect(subject.dig(1, 'rack.attack.throttle_data', 'requests per ip',
                         :discriminator)).to eq(expected_ip)
    end
  end
end

RSpec.shared_examples 'it gets the correct ip address from rails' do |m|
  it 'resolves the expected ip' do
    request.env.merge! env
    get :index
    expect(response).to have_http_status(:ok)
    expect(JSON[response.body][m.to_s]).to eq(expected_ip)
  end
end
