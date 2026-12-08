# frozen_string_literal: true

module CloudflareRails
  # patch rack::request::helpers so request.ip trusts exactly one cloudflare hop,
  # using rack's own trusted proxy list for everything nearer. the name predates
  # one-hop trust and is kept for compatibility.
  module CheckTrustedProxies
    delegate :cloudflare_ip?, to: 'CloudflareRails::ClientIp'

    def cloudflare?
      ClientIp.through_cloudflare?(self, method(:trusted_proxy?))
    end

    def ip
      cloudflare_client_ip || super
    end

    # the visitor's address if the nearest untrusted hop is cloudflare, otherwise nil
    def cloudflare_client_ip
      ClientIp.resolve(self, method(:trusted_proxy?))
    end
  end
end
