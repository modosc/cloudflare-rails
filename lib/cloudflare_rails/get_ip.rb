# frozen_string_literal: true

module CloudflareRails
  # patch ActionDispatch::RemoteIp::GetIp so request.remote_ip trusts exactly one
  # cloudflare hop, using rails' own trusted proxy list for everything nearer.
  module GetIp
    def calculate_ip
      proxies = @proxies
      own_proxy = proxy_matcher(proxies)

      # rails' spoofing check compares Forwarded with X-Forwarded-For past its trusted
      # proxies, so trust this request's edge too, unless Forwarded also names it.
      edge = ClientIp.edge(@req, own_proxy) if proxies.respond_to?(:any?)
      @proxies = [*proxies, IPAddr.new(edge)] if edge && Array(@req.forwarded_for).exclude?(edge)

      # always call super, so rails' ip spoofing check still runs
      rails_ip = super

      ClientIp.resolve(@req, own_proxy) || rails_ip
    ensure
      @proxies = proxies
    end

    private

    # proxies may be IPAddrs, strings or regexps, as in rails' own filter. subclasses
    # like web-console's can swap in an object that only answers include?
    def proxy_matcher(proxies)
      if proxies.respond_to?(:any?)
        ->(ip) { proxies.any? { |proxy| proxy === ip } }
      else
        ->(ip) { proxies.include?(ip) }
      end
    end
  end
end
