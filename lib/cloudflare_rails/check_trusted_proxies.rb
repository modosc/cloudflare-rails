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

    # a header cloudflare sets, or nil if the request didn't come through cloudflare.
    # only as trustworthy as cloudflare?, see "Cloudflare headers" in the readme.
    def cloudflare_header(name)
      return unless cloudflare?

      value = get_header("HTTP_#{name.to_s.upcase.tr('-', '_')}")&.strip
      value.presence
    end

    def cloudflare_ray = cloudflare_header('CF-Ray')

    def cloudflare_country = cloudflare_header('CF-IPCountry')

    def cloudflare_ja4 = cloudflare_header('CF-JA4')

    def cloudflare_ja3_hash = cloudflare_header('CF-JA3-Hash')

    def cloudflare_bot_score
      score = cloudflare_header('CF-Bot-Score')
      Integer(score, 10, exception: false) if score
    end

    def cloudflare_verified_bot?
      cloudflare_header('CF-Verified-Bot') == 'true'
    end
  end
end
