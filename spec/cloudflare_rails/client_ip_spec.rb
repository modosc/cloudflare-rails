# frozen_string_literal: true

require 'spec_helper'

describe CloudflareRails::ClientIp do
  let(:edge) { '197.234.240.1' }
  let(:own_proxy) { ->(ip) { ip.start_with?('10.') } }

  before do
    allow(CloudflareRails::Importer).to receive(:cloudflare_ips)
      .and_return([IPAddr.new('197.234.240.0/22'), IPAddr.new('2a06:98c0::/29')])
  end

  def request(env)
    Rack::Request.new(env)
  end

  describe '.cloudflare_ip?' do
    it 'is true for an IPv4 address inside a range' do
      expect(described_class.cloudflare_ip?(edge)).to be(true)
    end

    it 'is true for an IPv6 address inside a range' do
      expect(described_class.cloudflare_ip?('2a06:98c0:3600::103')).to be(true)
    end

    it 'is false for an address outside every range' do
      expect(described_class.cloudflare_ip?('8.8.4.4')).to be(false)
    end

    it 'is false for something that is not an address' do
      expect(described_class.cloudflare_ip?('not-an-ip')).to be(false)
    end
  end

  describe '.through_cloudflare?' do
    def through_cloudflare?(env)
      described_class.through_cloudflare?(request(env), own_proxy)
    end

    it 'is true when the peer is cloudflare' do
      expect(through_cloudflare?('REMOTE_ADDR' => edge)).to be(true)
    end

    it 'is true when cloudflare is behind our own proxies' do
      expect(through_cloudflare?('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => "#{edge}, 10.2.2.2")).to be(true)
    end

    it 'is false when the nearest untrusted hop is not cloudflare' do
      expect(through_cloudflare?('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => "#{edge}, 8.8.4.4")).to be(false)
    end

    it 'is false when every hop is our own proxy' do
      expect(through_cloudflare?('REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => '10.2.2.2')).to be(false)
    end

    it 'is false without any addresses' do
      expect(through_cloudflare?({})).to be(false)
    end
  end

  describe '.resolve' do
    def resolve(env)
      described_class.resolve(request(env), own_proxy)
    end

    it 'is nil when the nearest untrusted hop is not cloudflare' do
      expect(resolve('REMOTE_ADDR' => '8.8.4.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4')).to be_nil
    end

    it 'prefers CF-Connecting-IP over X-Forwarded-For' do
      env = { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => '9.9.9.9' }
      expect(resolve(env)).to eq('9.9.9.9')
    end

    it 'strips whitespace from CF-Connecting-IP' do
      expect(resolve('REMOTE_ADDR' => edge, 'HTTP_CF_CONNECTING_IP' => ' 9.9.9.9 ')).to eq('9.9.9.9')
    end

    it 'falls back to the entry just left of the edge' do
      expect(resolve('REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '5.6.7.8, 1.2.3.4')).to eq('1.2.3.4')
    end

    it 'falls back when CF-Connecting-IP is a range' do
      env = { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => '10.0.0.0/8' }
      expect(resolve(env)).to eq('1.2.3.4')
    end

    it 'falls back when CF-Connecting-IP is not an address' do
      env = { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => 'not-an-ip' }
      expect(resolve(env)).to eq('1.2.3.4')
    end

    it 'is nil when cloudflare supplied no usable address' do
      expect(resolve('REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => 'not-an-ip')).to be_nil
    end

    it 'skips the proxies own_proxy accepts' do
      env = { 'REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{edge}, 10.2.2.2" }
      expect(resolve(env)).to eq('1.2.3.4')
    end

    it 'does not skip a second cloudflare hop' do
      env = { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4, 2a06:98c0:3600::103' }
      expect(resolve(env)).to eq('2a06:98c0:3600::103')
    end

    it 'ignores a client-supplied Forwarded header' do
      env = { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '9.9.9.9', 'HTTP_FORWARDED' => 'for=1.2.3.4' }
      expect(resolve(env)).to eq('9.9.9.9')
    end

    it 'splits X-Forwarded-For on commas and whitespace' do
      expect(resolve('REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => "5.6.7.8,\t1.2.3.4 ")).to eq('1.2.3.4')
    end

    it 'ignores a port on an X-Forwarded-For entry' do
      env = { 'REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4:5555, #{edge}:443, 10.2.2.2:4711" }
      expect(resolve(env)).to eq('1.2.3.4')
    end

    it 'ignores brackets and a port on an IPv6 entry' do
      env = { 'REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => '[2001:db8::1], [2a06:98c0:3600::103]:443' }
      expect(resolve(env)).to eq('2001:db8::1')
    end

    it 'skips entries that are not addresses' do
      env = { 'REMOTE_ADDR' => '10.1.1.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, unknown, #{edge}, unknown" }
      expect(resolve(env)).to eq('1.2.3.4')
    end
  end
end
