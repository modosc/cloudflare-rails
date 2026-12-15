# frozen_string_literal: true

require 'spec_helper'

describe CloudflareRails do
  context(format('%s rack-attack %s', ENV['RACK_ATTACK'] ? 'with' : 'without', ENV.fetch('RACK_ATTACK', nil))) do
    describe 'Railtie' do
      include_context 'with a rails app'

      describe 'middleware', type: :request do
        include_context 'with ip resolution helpers'

        # rack keeps its own proxy list, so only remote_ip sees these
        describe 'request.remote_ip with custom config.action_dispatch.trusted_proxies' do
          let(:proxy_env) do
            { 'REMOTE_ADDR' => '203.0.113.10', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{cf_ip}",
              'HTTP_CF_CONNECTING_IP' => '9.9.9.9' }
          end

          { 'an IPAddr' => IPAddr.new('203.0.113.0/24'),
            'a string' => '203.0.113.10',
            'a regexp' => /\A203\.0\.113\./ }.each do |kind, proxy|
            context "with #{kind}", trusted_proxies: [proxy] do
              it 'skips the proxy and trusts the cloudflare hop behind it' do
                expect(remote_ip(proxy_env)[0]).to eq('9.9.9.9')
              end
            end
          end

          context 'with a malformed address behind the proxy', trusted_proxies: [IPAddr.new('203.0.113.0/24')] do
            it 'falls back to rails without raising' do
              env = { 'REMOTE_ADDR' => '203.0.113.10', 'HTTP_X_FORWARDED_FOR' => '1.2.3.4, not-an-ip' }
              expect(remote_ip(env)[0]).to eq('1.2.3.4')
            end
          end
        end

        describe 'request.ip with a custom Rack::Request.ip_filter' do
          around do |example|
            original = Rack::Request.ip_filter
            Rack::Request.ip_filter = ->(ip) { ip == '203.0.113.10' || original.call(ip) }
            example.run
          ensure
            Rack::Request.ip_filter = original
          end

          it 'skips the proxy and trusts the cloudflare hop behind it' do
            env = { 'REMOTE_ADDR' => '203.0.113.10', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{cf_ip}",
                    'HTTP_CF_CONNECTING_IP' => '9.9.9.9' }
            expect(ip(env)[0]).to eq('9.9.9.9')
          end
        end

        describe 'request.remote_ip with a Client-Ip that disagrees with X-Forwarded-For' do
          let(:spoofed_env) do
            { 'REMOTE_ADDR' => cf_ip, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4',
              'HTTP_CLIENT_IP' => '6.6.6.6' }
          end

          it 'still raises through a cloudflare hop' do
            expect { remote_ip(spoofed_env) }.to raise_error(ActionDispatch::RemoteIp::IpSpoofAttackError)
          end

          it 'resolves the visitor when ip_spoofing_check is off', ip_spoofing_check: false do
            expect(remote_ip(spoofed_env)[0]).to eq('1.2.3.4')
          end
        end

        describe 'request.remote_ip with a Forwarded header that disagrees with X-Forwarded-For' do
          # rails 8.1.4.1 added this comparison (GHSA-2gff-2mmg-m73p)
          before { skip 'this rails has no such comparison' if Rails.gem_version < Gem::Version.new('8.1.4.1') }

          it 'still raises without a local proxy' do
            env = { 'REMOTE_ADDR' => cf_ip, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_FORWARDED' => 'for=6.6.6.6',
                    'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
            expect { remote_ip(env) }.to raise_error(ActionDispatch::RemoteIp::IpSpoofAttackError)
          end

          it 'still raises behind a local proxy' do
            env = { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{cf_ip}",
                    'HTTP_FORWARDED' => 'for=6.6.6.6', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
            expect { remote_ip(env) }.to raise_error(ActionDispatch::RemoteIp::IpSpoofAttackError)
          end
        end

        # test two different ways:
        #
        # 1) using the ip/remote_ip methods from above
        # 2) using a functional test with the ip/remote_ip embedded in the response
        #    payload - this probably isn't necessary but i don't 100% understand
        #    what the copied remote_ip code from the rails tests is actually doing.

        %i[ip remote_ip].each do |m|
          describe "request.#{m}" do
            subject { send(m, env) }

            context 'with a cloudflare ip' do
              let(:env) { cf_env }
              let(:expected_ip) { base_ip }

              it_behaves_like 'it gets the correct ip address from rack'
            end

            context 'with a non-cloudflare ip' do
              let(:env) { non_cf_env }
              let(:expected_ip) { non_cf_ip }

              it_behaves_like 'it gets the correct ip address from rack'
            end

            context 'with a cloudflare ip and a local proxy' do
              let(:env) { cf_proxy_env }
              let(:expected_ip) { base_ip }

              it_behaves_like 'it gets the correct ip address from rack'
            end

            context 'with a non-cloudflare ip and a local proxy' do
              let(:env) { non_cf_proxy_env }
              let(:expected_ip) { non_cf_ip }

              it_behaves_like 'it gets the correct ip address from rack'
            end

            context 'with an invalid ip' do
              let(:base_ip) { 'not-an-ip.test,122.175.218.25' }
              let(:env) { cf_env }
              let(:expected_ip) { '122.175.218.25' }

              it_behaves_like 'it gets the correct ip address from rack'
            end

            it_behaves_like 'one cloudflare hop', 'it gets the correct ip address from rack'
          end

          describe "##{m}", type: :controller do
            controller do
              def index
                render status: :ok, json: { ip: request.ip, remote_ip: request.remote_ip }
              end
            end

            context 'with a cloudflare ip' do
              let(:env) { cf_env }
              let(:expected_ip) { base_ip }

              it_behaves_like 'it gets the correct ip address from rails', m
            end

            context 'with a non-cloudflare ip' do
              let(:env) { non_cf_env }
              let(:expected_ip) { non_cf_ip }

              it_behaves_like 'it gets the correct ip address from rails', m
            end

            context 'with a cloudflare ip and a local proxy' do
              let(:env) { cf_proxy_env }
              let(:expected_ip) { base_ip }

              it_behaves_like 'it gets the correct ip address from rails', m
            end

            context 'with a non-cloudflare ip and a local proxy' do
              let(:env) { non_cf_proxy_env }
              let(:expected_ip) { non_cf_ip }

              it_behaves_like 'it gets the correct ip address from rails', m
            end

            context 'with an invalid ip' do
              let(:base_ip) { 'not-an-ip.test,122.175.218.25' }
              let(:env) { cf_env }
              let(:expected_ip) { '122.175.218.25' }

              it_behaves_like 'it gets the correct ip address from rails', m
            end

            it_behaves_like 'one cloudflare hop', 'it gets the correct ip address from rails', m
          end
        end
      end
    end
  end
end
