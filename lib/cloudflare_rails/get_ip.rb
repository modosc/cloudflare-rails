# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      # super first, so rails' ip spoofing check still runs
      rails_ip = super

      # proxies may be IPAddrs, strings or regexps, as in rails' own filter
      own_proxy = ->(ip) { @proxies.any? { |proxy| proxy === ip } }

      ClientIp.resolve(@req, own_proxy) || rails_ip
    end
  end
end
