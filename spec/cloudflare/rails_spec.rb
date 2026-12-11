# frozen_string_literal: true

require 'spec_helper'

describe CloudflareRails do
  context(format('%s rack-attack %s', ENV['RACK_ATTACK'] ? 'with' : 'without', ENV.fetch('RACK_ATTACK', nil))) do
    it 'has a version number' do
      expect(CloudflareRails::VERSION).not_to be_nil
    end

    describe 'Railtie' do
      include_context 'with a rails app'

      if ENV['RACK_ATTACK']
        it 'monkey-patches rack-attack' do
          rails_app.initialize!
          expect(Rack::Attack::Request.included_modules).to include(CloudflareRails::CheckTrustedProxies)
        end
      end

      describe 'CloudflareRails::Importer' do
        subject { CloudflareRails::Importer.cloudflare_ips(refresh: true) }

        it 'works with valid responses' do
          expect_any_instance_of(Logger).not_to receive(:error)
          rails_app.initialize!
          expect(subject)
            .to eq((ips_v4_body + ips_v6_body).split("\n").map { |ip| IPAddr.new ip })
        end

        describe 'with unsuccessful responses' do
          let(:ips_v4_status) { 404 }
          let(:ips_v6_status) { 404 }

          it "doesn't break, logs the error, and returns the fallback values" do
            expect_any_instance_of(Logger).to receive(:error).once.and_call_original
            rails_app.initialize!
            expect(subject)
              .to eq(CloudflareRails::FallbackIps::IPS_V4 + CloudflareRails::FallbackIps::IPS_V6)
          end
        end

        describe 'with invalid bodies' do
          let(:ips_v4_body) { 'asdfasdfasdfasdfasdf' }
          let(:ips_v6_body) { "\r\n\r\n\r\n" }

          it "doesn't break but still logs the error" do
            expect_any_instance_of(Logger).to receive(:error).once.and_call_original
            rails_app.initialize!
            expect(subject)
              .to eq(CloudflareRails::FallbackIps::IPS_V4 + CloudflareRails::FallbackIps::IPS_V6)
          end
        end

        describe '.make_shareable!' do
          let(:ips) { CloudflareRails::Importer.cloudflare_ips }

          before do
            skip 'needs Ractor' unless defined?(Ractor)
            CloudflareRails::Importer.instance_variable_set(:@ips, nil)
            rails_app.initialize!
            CloudflareRails::Importer.make_shareable!
          end

          after { CloudflareRails::Importer.instance_variable_set(:@ips, nil) }

          it 'memoizes the fetched ips' do
            expect(ips).to eq((ips_v4_body + ips_v6_body).split("\n").map { |ip| IPAddr.new ip })
            expect(a_request(:get, 'https://www.cloudflare.com/ips-v4/')).to have_been_made.once
          end

          it 'makes the fetched ips shareable' do
            expect(Ractor.shareable?(ips)).to be(true)
          end

          describe 'with unsuccessful responses' do
            let(:ips_v4_status) { 404 }
            let(:ips_v6_status) { 404 }

            it 'memoizes the fallback values' do
              expect(ips).to eq(CloudflareRails::FallbackIps::IPS_V4 + CloudflareRails::FallbackIps::IPS_V6)
              expect(a_request(:get, 'https://www.cloudflare.com/ips-v4/')).to have_been_made.once
            end

            it 'makes the fallback values shareable' do
              expect(Ractor.shareable?(ips)).to be(true)
            end
          end
        end

        describe 'the before_ractorize hook' do
          let(:fetched_ips) { (ips_v4_body + ips_v6_body).split("\n").map { |ip| IPAddr.new ip } }
          let(:memoized_ips) { CloudflareRails::Importer.instance_variable_get(:@ips) }
          let(:load_hooks) { ActiveSupport.instance_variable_get(:@load_hooks) }

          before do
            skip 'needs Ractor' unless defined?(Ractor)
            CloudflareRails::Importer.instance_variable_set(:@ips, nil)
            rails_app.initialize!

            # Run only this gem's hook: on rails main the framework's own before_ractorize
            # hooks freeze configuration that every app in this suite shares.
            ours = load_hooks[:before_ractorize].select do |hook, _options|
              hook.source_location.first.end_with?('/cloudflare_rails/railtie.rb')
            end
            allow(load_hooks).to receive(:[]).and_call_original
            allow(load_hooks).to receive(:[]).with(:before_ractorize).and_return(ours)

            ActiveSupport.run_load_hooks(:before_ractorize, rails_app)
          end

          after do
            CloudflareRails::Importer.instance_variable_set(:@ips, nil)
            # run_load_hooks remembers the base, and on_load runs its block at once for a
            # remembered base, so later apps would resolve the list while they initialize.
            ActiveSupport.instance_variable_get(:@loaded).delete(:before_ractorize)
          end

          it 'memoizes a shareable list' do
            expect(memoized_ips).to eq(fetched_ips)
            expect(Ractor.shareable?(memoized_ips)).to be(true)
          end

          it 'can be read from a non-main Ractor' do
            ractor = Ractor.new { CloudflareRails::Importer.cloudflare_ips.size }
            size = ractor.respond_to?(:value) ? ractor.value : ractor.take
            expect(size).to eq(fetched_ips.size)
          end

          it 'keeps the list shareable after a refresh' do
            CloudflareRails::Importer.cloudflare_ips(refresh: true)
            expect(memoized_ips).to eq(fetched_ips)
            expect(Ractor.shareable?(memoized_ips)).to be(true)
          end
        end
      end

      describe 'Rack::Request' do
        before do
          rails_app.initialize!
        end

        describe '#cloudflare?' do
          it 'returns true if the request originated from CloudFlare directly' do
            expect(Rack::Request.new('REMOTE_ADDR' => '197.234.240.1')).to be_cloudflare
          end

          it 'returns true if the request originated from CloudFlare via one trusted proxy' do
            expect(Rack::Request.new('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => '197.234.240.1')).to be_cloudflare
          end

          it 'returns true if the request originated from CloudFlare via two trusted proxies' do
            expect(Rack::Request.new('REMOTE_ADDR' => '10.1.1.1',
                                     'HTTP_X_FORWARDED_FOR' => '10.2.2.2,197.234.240.1')).to be_cloudflare
          end

          it 'returns true if the right-most addresses in the forwarding chain are trusted proxies and include CloudFlare' do
            expect(Rack::Request.new('REMOTE_ADDR' => '10.1.1.1',
                                     'HTTP_X_FORWARDED_FOR' => '1.2.3.4,10.2.2.2,197.234.240.1')).to be_cloudflare
          end

          it 'returns false if the request went through an untrusted IP address after Cloudflare' do
            expect(Rack::Request.new('REMOTE_ADDR' => '10.1.1.1',
                                     'HTTP_X_FORWARDED_FOR' => '197.234.240.1,1.2.3.4')).not_to be_cloudflare
          end

          it 'returns false if the request did not originate from CloudFlare' do
            expect(Rack::Request.new('REMOTE_ADDR' => '1.2.3.4')).not_to be_cloudflare
          end

          it 'returns false if the request originated from CloudFlare via an untrusted REMOTE_ADDR' do
            expect(Rack::Request.new('REMOTE_ADDR' => '1.2.3.4',
                                     'HTTP_X_FORWARDED_FOR' => '197.234.240.1')).not_to be_cloudflare
          end

          it 'returns false if the request has a trusted REMOTE_ADDR but did not originate from CloudFlare' do
            expect(Rack::Request.new('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => '1.2.3.4')).not_to be_cloudflare
          end
        end

        describe '#cloudflare_ip?' do
          it 'is true for a CloudFlare address' do
            expect(Rack::Request.new({}).cloudflare_ip?('197.234.240.1')).to be(true)
          end

          it 'is false for any other address' do
            expect(Rack::Request.new({}).cloudflare_ip?('8.8.4.4')).to be(false)
          end
        end

        describe '#cloudflare_client_ip' do
          def client_ip(env)
            Rack::Request.new(env).cloudflare_client_ip
          end

          it 'is nil when the request did not come through CloudFlare' do
            expect(client_ip('REMOTE_ADDR' => '8.8.4.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4')).to be_nil
          end

          it 'is CF-Connecting-IP when that is an address' do
            expect(client_ip('REMOTE_ADDR' => '197.234.240.1', 'HTTP_X_FORWARDED_FOR' => '1.2.3.4',
                             'HTTP_CF_CONNECTING_IP' => '9.9.9.9')).to eq('9.9.9.9')
          end

          it 'is the entry before the edge when CF-Connecting-IP is missing' do
            expect(client_ip('REMOTE_ADDR' => '197.234.240.1', 'HTTP_X_FORWARDED_FOR' => '5.6.7.8, 1.2.3.4'))
              .to eq('1.2.3.4')
          end

          it 'is nil when CloudFlare supplied no usable address' do
            expect(client_ip('REMOTE_ADDR' => '197.234.240.1', 'HTTP_CF_CONNECTING_IP' => '10.0.0.0/8')).to be_nil
          end
        end

        describe 'cloudflare headers' do
          let(:headers) do
            {
              'HTTP_CF_RAY' => '8f1d2c3b4a5e6f70-SJC',
              'HTTP_CF_IPCOUNTRY' => 'US',
              'HTTP_CF_JA4' => ' t13d1516h2_8daaf6152771_02713d6af862 ',
              'HTTP_CF_JA3_HASH' => '773906b0efdefa24a7f2b8eb6985bf37',
              'HTTP_CF_BOT_SCORE' => '42',
              'HTTP_CF_VERIFIED_BOT' => 'true'
            }
          end

          context 'when the request came through CloudFlare' do
            subject(:request) { Rack::Request.new(headers.merge('REMOTE_ADDR' => '197.234.240.1')) }

            let(:expected) do
              {
                cloudflare_ray: '8f1d2c3b4a5e6f70-SJC',
                cloudflare_country: 'US',
                cloudflare_ja4: 't13d1516h2_8daaf6152771_02713d6af862',
                cloudflare_ja3_hash: '773906b0efdefa24a7f2b8eb6985bf37',
                cloudflare_bot_score: 42,
                cloudflare_verified_bot?: true
              }
            end

            it 'reads any header by name' do
              expect(request.cloudflare_header('cf-ray')).to eq('8f1d2c3b4a5e6f70-SJC')
            end

            it 'reads the named headers' do
              expect(request).to have_attributes(expected)
            end

            it 'is nil for a missing header' do
              expect(Rack::Request.new('REMOTE_ADDR' => '197.234.240.1').cloudflare_ja4).to be_nil
            end

            it 'is nil for a blank header' do
              expect(Rack::Request.new('REMOTE_ADDR' => '197.234.240.1', 'HTTP_CF_JA4' => ' ').cloudflare_ja4).to be_nil
            end

            it 'is nil for a bot score that is not a number' do
              expect(Rack::Request.new('REMOTE_ADDR' => '197.234.240.1', 'HTTP_CF_BOT_SCORE' => 'high')
                .cloudflare_bot_score).to be_nil
            end

            it 'is not a verified bot unless the header says so' do
              expect(Rack::Request.new('REMOTE_ADDR' => '197.234.240.1', 'HTTP_CF_VERIFIED_BOT' => 'false'))
                .not_to be_cloudflare_verified_bot
            end
          end

          context 'when the request did not come through CloudFlare' do
            subject(:request) { Rack::Request.new(headers.merge('REMOTE_ADDR' => '1.2.3.4')) }

            let(:expected) do
              {
                cloudflare_ray: nil,
                cloudflare_country: nil,
                cloudflare_ja4: nil,
                cloudflare_ja3_hash: nil,
                cloudflare_bot_score: nil,
                cloudflare_verified_bot?: false
              }
            end

            it 'ignores them' do
              expect(request).to have_attributes(expected)
            end
          end

          it 'ignores them when an untrusted hop sits between CloudFlare and the app' do
            request = Rack::Request.new(headers.merge('REMOTE_ADDR' => '10.1.1.1',
                                                      'HTTP_X_FORWARDED_FOR' => '197.234.240.1,1.2.3.4'))
            expect(request.cloudflare_ja4).to be_nil
          end

          it 'is available on ActionDispatch::Request' do
            request = ActionDispatch::Request.new(headers.merge('REMOTE_ADDR' => '197.234.240.1'))
            expect(request.cloudflare_ja4).to eq('t13d1516h2_8daaf6152771_02713d6af862')
          end
        end

        # CloudflareRails::GetIp reads these, and they are private to rails
        it 'patches a GetIp that still has the internals we rely on' do
          get_ip = ActionDispatch::RemoteIp::GetIp.new(Rack::Request.new({}), true, [])
          expect(get_ip.instance_variables).to include(:@req, :@proxies)
          expect(get_ip).to respond_to(:calculate_ip)
        end

        # web-console's GetSecureIp swaps @proxies for an object that only defines include?
        describe 'a GetIp subclass whose proxies only respond to include?' do
          let(:proxies) do
            Class.new do
              def include?(ip)
                IPAddr.new('127.0.0.0/8').include?(ip.to_s)
              end
            end.new
          end

          let(:get_ip_class) do
            Class.new(ActionDispatch::RemoteIp::GetIp) do
              def initialize(req, proxies)
                super(req, true, [])
                @proxies = proxies
              end

              def filter_proxies(ips)
                ips.reject { |ip| @proxies.include?(ip) }
              end

              def first_non_proxy(ips)
                filter_proxies(ips).first
              end
            end
          end

          def resolve(env)
            get_ip_class.new(ActionDispatch::Request.new(env), proxies).to_s
          end

          it 'resolves a request that came through CloudFlare' do
            expect(resolve('REMOTE_ADDR' => '197.234.240.1', 'HTTP_CF_CONNECTING_IP' => '9.9.9.9')).to eq('9.9.9.9')
          end

          it 'does not trust CF-Connecting-IP when an untrusted hop sits in front of CloudFlare' do
            expect(resolve('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => '197.234.240.1,1.2.3.4',
                           'HTTP_CF_CONNECTING_IP' => '9.9.9.9')).not_to eq('9.9.9.9')
          end

          it 'resolves a local request' do
            expect(resolve('REMOTE_ADDR' => '127.0.0.1')).to eq('127.0.0.1')
          end
        end

        it 'does not treat CloudFlare addresses as trusted proxies' do
          expect(Rack::Request.new({}).trusted_proxy?('197.234.240.1')).to be(false)
          expect(ActionDispatch::RemoteIp.new(->(_env) {}).proxies).to(be_none { |proxy| proxy.include?('197.234.240.1') })
        end
      end
    end
  end
end
