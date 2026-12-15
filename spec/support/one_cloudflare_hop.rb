# frozen_string_literal: true

# Exactly one cloudflare hop is trusted: the edge. Everything left of it is client-controlled,
# except CF-Connecting-IP, which the edge sets.
RSpec.shared_examples 'one cloudflare hop' do |assertion, *args|
  let(:edge) { cf_ip }
  # a worker's egress address, itself inside a cloudflare range
  let(:worker) { '2a06:98c0:3600::103' }
  # a cloudflare address outside the first v4 range (the mocked bodies drop that one)
  let(:cf2) { '104.16.0.1' }

  context 'with a worker through the zone with CF-Connecting-IP' do
    let(:env) do
      { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{worker}", 'HTTP_CF_CONNECTING_IP' => worker }
    end
    let(:expected_ip) { worker }

    it_behaves_like assertion, *args
  end

  context 'with a worker through the zone without CF-Connecting-IP' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{worker}" } }
    let(:expected_ip) { worker }

    it_behaves_like assertion, *args
  end

  context 'with a worker through the zone behind a local proxy with CF-Connecting-IP' do
    let(:env) do
      { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{worker}, #{edge}",
        'HTTP_CF_CONNECTING_IP' => worker }
    end
    let(:expected_ip) { worker }

    it_behaves_like assertion, *args
  end

  context 'with a worker through the zone behind a local proxy without CF-Connecting-IP' do
    let(:env) { { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{worker}, #{edge}" } }
    let(:expected_ip) { worker }

    it_behaves_like assertion, *args
  end

  context 'with a visitor address inside a cloudflare range' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{cf2}" } }
    let(:expected_ip) { cf2 }

    it_behaves_like assertion, *args
  end

  context 'with CF-Connecting-IP and a different X-Forwarded-For behind a cloudflare hop' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => '9.9.9.9' } }
    let(:expected_ip) { '9.9.9.9' }

    it_behaves_like assertion, *args
  end

  context 'with CF-Connecting-IP without X-Forwarded-For' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_CF_CONNECTING_IP' => '9.9.9.9' } }
    let(:expected_ip) { '9.9.9.9' }

    it_behaves_like assertion, *args
  end

  # rack 3 prefers Forwarded, which cloudflare passes through untouched. newer rails
  # raises on a Forwarded / X-Forwarded-For mismatch, so the spoofing check is off here.
  context 'with a client-supplied Forwarded header behind a cloudflare hop', ip_spoofing_check: false do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '9.9.9.9', 'HTTP_FORWARDED' => 'for=1.2.3.4' } }
    let(:expected_ip) { '9.9.9.9' }

    it_behaves_like assertion, *args
  end

  # a load balancer appends the edge to X-Forwarded-For. newer rails compares that with
  # Forwarded, so a Forwarded header naming the visitor must not look like a mismatch.
  context 'with a Forwarded header naming the visitor behind a local proxy' do
    let(:env) do
      { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{edge}",
        'HTTP_FORWARDED' => 'for=1.2.3.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
    end
    let(:expected_ip) { '1.2.3.4' }

    it_behaves_like assertion, *args
  end

  context 'with a local proxy that writes the edge to Forwarded too' do
    let(:env) do
      { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{edge}",
        'HTTP_FORWARDED' => "for=#{edge}", 'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
    end
    let(:expected_ip) { '1.2.3.4' }

    it_behaves_like assertion, *args
  end

  context 'with a CF-Connecting-IP that is a range, not an address' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '9.9.9.9', 'HTTP_CF_CONNECTING_IP' => '10.0.0.0/8' } }
    let(:expected_ip) { '9.9.9.9' }

    it_behaves_like assertion, *args
  end

  context 'with an IPv6 cloudflare edge' do
    let(:env) { { 'REMOTE_ADDR' => '2a06:98c0:3600::1', 'HTTP_X_FORWARDED_FOR' => '1.2.3.4' } }
    let(:expected_ip) { '1.2.3.4' }

    it_behaves_like assertion, *args
  end

  context 'with only a cloudflare edge and no client headers' do
    let(:env) { { 'REMOTE_ADDR' => edge } }
    let(:expected_ip) { edge }

    it_behaves_like assertion, *args
  end

  # the rest already held before one-hop trust and must keep holding
  context 'with CF-Connecting-IP from a non-cloudflare peer' do
    let(:env) { { 'REMOTE_ADDR' => '8.8.4.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4' } }
    let(:expected_ip) { '8.8.4.4' }

    it_behaves_like assertion, *args
  end

  context 'with CF-Connecting-IP from a non-cloudflare peer behind a local proxy' do
    let(:env) do
      { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => '8.8.4.4', 'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
    end
    let(:expected_ip) { '8.8.4.4' }

    it_behaves_like assertion, *args
  end

  context 'with an untrusted hop between cloudflare and the app' do
    let(:env) do
      { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_FORWARDED_FOR' => "1.2.3.4, #{edge}, 8.8.4.4",
        'HTTP_CF_CONNECTING_IP' => '1.2.3.4' }
    end
    let(:expected_ip) { '8.8.4.4' }

    it_behaves_like assertion, *args
  end

  context 'with an invalid CF-Connecting-IP' do
    let(:env) { { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4', 'HTTP_CF_CONNECTING_IP' => 'not-an-ip' } }
    let(:expected_ip) { '1.2.3.4' }

    it_behaves_like assertion, *args
  end

  context 'with an IPv6 visitor' do
    let(:env) do
      { 'REMOTE_ADDR' => edge, 'HTTP_X_FORWARDED_FOR' => '1.2.3.4, 2001:db8::1', 'HTTP_CF_CONNECTING_IP' => '2001:db8::1' }
    end
    let(:expected_ip) { '2001:db8::1' }

    it_behaves_like assertion, *args
  end
end
