# frozen_string_literal: true

module CloudflareRails
  # finds the visitor's address by trusting exactly one cloudflare hop. cloudflare's
  # ranges also hold other customers' workers, so only the edge nearest to us can
  # be believed. own_proxy decides which addresses are our own proxies, since
  # rack and rails configure that list separately.
  module ClientIp
    class << self
      def cloudflare_ip?(ip)
        # parse once rather than once per range
        ip = IPAddr.new(ip) unless ip.is_a?(IPAddr)
        Importer.cloudflare_ips.any? { |range| range.include?(ip) }
      rescue IPAddr::Error
        false
      end

      def through_cloudflare?(request, own_proxy)
        !edge_index(forwarding_chain(request), own_proxy).nil?
      end

      # the cloudflare edge the request came through, or nil if it didn't
      def edge(request, own_proxy)
        chain = forwarding_chain(request)
        index = edge_index(chain, own_proxy)
        chain[index] if index
      end

      # the visitor's address if the nearest untrusted hop is cloudflare, otherwise nil
      def resolve(request, own_proxy)
        chain = forwarding_chain(request)
        edge = edge_index(chain, own_proxy)
        return unless edge

        # CF-Connecting-IP is set by the edge; anything further left in
        # X-Forwarded-For than the next entry is client-supplied.
        [request.get_header('HTTP_CF_CONNECTING_IP')&.strip, chain[edge + 1]].find { |ip| host_address?(ip) }
      end

      private

      # nearest hop first. only X-Forwarded-For, since cloudflare doesn't maintain Forwarded.
      def forwarding_chain(request)
        hops = split(request.get_header('REMOTE_ADDR')) + split(request.get_header('HTTP_X_FORWARDED_FOR')).reverse
        hops.filter_map { |hop| address(hop) }
      end

      def split(header)
        header.to_s.strip.split(/[,\s]+/)
      end

      # like rack and rails: drop ports and brackets, and skip anything that isn't an address
      def address(hop)
        ip = hop[/\A\[(.+)\]/, 1] || hop.sub(/\A([^:]+):\d+\z/, '\1')
        ip if host_address?(ip)
      end

      def edge_index(chain, own_proxy)
        edge = chain.index { |ip| !own_proxy.call(ip) }
        edge if edge && cloudflare_ip?(chain[edge])
      end

      # IPAddr also parses ranges like 10.0.0.0/8, which are not a visitor
      def host_address?(ip)
        return false if ip.blank? || ip.include?('/')

        IPAddr.new(ip)
        true
      rescue IPAddr::Error
        false
      end
    end
  end
end
