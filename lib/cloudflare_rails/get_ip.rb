# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      own_proxy = lambda do |ip|
        # proxies may be IPAddrs, strings or regexps, as in rails' own filter
        @proxies.any? { |proxy| proxy === ip } # rubocop:disable Style/CaseEquality
      rescue IPAddr::InvalidAddressError
        false
      end

      @req.cloudflare_client_ip(own_proxy) || super
    end
  end
end
