# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      # proxies may be IPAddrs, strings or regexps, as in rails' own filter. subclasses
      # like web-console's can swap in an object that only answers include?
      own_proxy = if @proxies.respond_to?(:any?)
                    ->(ip) { @proxies.any? { |proxy| proxy === ip } }
                  else
                    ->(ip) { @proxies.include?(ip) }
                  end

      # skip the edge only if Forwarded doesn't name it. a proxy that writes the edge to
      # Forwarded too already matches X-Forwarded-For, so rails' check passes as it is.
      edge = ClientIp.edge(@req, own_proxy)
      @cloudflare_edge = edge unless Array(@req.forwarded_for).include?(edge)

      # super next, so rails' ip spoofing check still runs
      rails_ip = super

      ClientIp.resolve(@req, own_proxy) || rails_ip
    end

    private

    # rails' spoofing check compares Forwarded with X-Forwarded-For past its own proxies.
    # behind a load balancer the edge is in X-Forwarded-For, so skip it there too.
    def filter_proxies(ips)
      return super unless @cloudflare_edge

      super.reject { |ip| ip == @cloudflare_edge }
    end
  end
end
