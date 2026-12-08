# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      cloudflare_client_ip || super
    end

    private

    def cloudflare_client_ip
      @req.cloudflare_client_ip do |ip|
        # proxies may be IPAddrs, strings or regexps, as in rails' own filter
        @proxies.any? { |proxy| proxy === ip } # rubocop:disable Style/CaseEquality
      rescue IPAddr::InvalidAddressError
        false
      end
    end
  end
end
