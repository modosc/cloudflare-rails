# frozen_string_literal: true

module CloudflareRails
  # patch rack::request::helpers so request.ip trusts exactly one cloudflare hop.
  # cloudflare's ranges also hold other customers' workers, so only the edge
  # nearest to us can be believed.
  module CheckTrustedProxies
    def cloudflare_ip?(ip)
      Importer.cloudflare_ips.any? do |proxy|
        proxy === ip
      rescue IPAddr::InvalidAddressError
      end
    end

    def cloudflare?(&)
      !cloudflare_edge_index(cloudflare_forwarding_chain, &).nil?
    end

    def ip
      cloudflare_client_ip || super
    end

    # the visitor's address if the nearest untrusted hop is cloudflare, otherwise
    # nil. the block overrides which addresses count as our own proxies.
    def cloudflare_client_ip(&)
      chain = cloudflare_forwarding_chain
      edge = cloudflare_edge_index(chain, &)
      return unless edge

      # CF-Connecting-IP is set by the edge; anything further left in
      # X-Forwarded-For than the next entry is client-supplied.
      [get_header('HTTP_CF_CONNECTING_IP')&.strip, chain[edge + 1]].find { |ip| cloudflare_valid_ip?(ip) }
    end

    private

    # nearest hop first. only X-Forwarded-For, since cloudflare doesn't maintain Forwarded.
    def cloudflare_forwarding_chain
      split_header(get_header('REMOTE_ADDR')) + split_header(get_header('HTTP_X_FORWARDED_FOR')).reverse
    end

    def cloudflare_edge_index(chain)
      edge = chain.index { |ip| block_given? ? !yield(ip) : !trusted_proxy?(ip) }
      edge if edge && cloudflare_ip?(chain[edge])
    end

    def cloudflare_valid_ip?(ip)
      ip.present? && IPAddr.new(ip) && true
    rescue IPAddr::Error
      false
    end
  end
end
