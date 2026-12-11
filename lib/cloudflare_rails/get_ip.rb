# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      # super first, so rails' ip spoofing check still runs
      rails_ip = super

      # proxies may be IPAddrs, strings or regexps, as in rails' own filter. subclasses
      # like web-console's can swap in an object that only answers include?
      own_proxy = if @proxies.respond_to?(:any?)
                    ->(ip) { @proxies.any? { |proxy| proxy === ip } }
                  else
                    ->(ip) { @proxies.include?(ip) }
                  end

      ClientIp.resolve(@req, own_proxy) || rails_ip
    end
  end
end
