# CloudflareRails [![Gem Version](https://badge.fury.io/rb/cloudflare-rails.svg)](https://badge.fury.io/rb/cloudflare-rails)

This gem correctly configures Rails for [CloudFlare](https://www.cloudflare.com) so that `request.remote_ip` / `request.ip` both work correctly. It also adds `#cloudflare?` and `#cloudflare_client_ip` to `Rack::Request`.

## Rails Compatibility

This gem requires `railties`, `activesupport`, and `actionpack` >= `7.2`. For older `rails` versions see the chart below:

| `rails` version | `cloudflare-rails` version |
| --------------- | -------------------------- |
| 7.1             | 6.2.0                      |
| 7.0             | 5.0.1                      |
| 6.1             | 5.0.1                      |
| 6.0             | 3.0.0                      |
| 5.2             | 2.4.0                      |
| 5.1             | 2.0.0                      |
| 5.0             | 2.0.0                      |
| 4.2             | 0.1.0                      |

## Installation

Add this line to your application's `Gemfile`:

```ruby
group :production do
  # or :staging or :beta or whatever environments you are using cloudflare in.
  # you probably don't want this for :test or :development
  gem 'cloudflare-rails'
end
```

And then execute:

    $ bundle

### If you're using Kamal

If you're using Kamal 2 for deployments, `kamal-proxy` [won't forward headers to your Rails app while using SSL](<[url](https://kamal-deploy.org/docs/configuration/proxy/#forward-headers)>), unless you explicitly tell it to. Without this, `cloudflare-rails` won't work in a Kamal-deployed Rails app using SSL.

You need to add `forward_headers: true` to your `proxy` section, like this:

```yaml
proxy:
  ssl: true
  host: example.com
  forward_headers: true
```

## Problem

Using Cloudflare means it's hard to identify the IP address of incoming requests since all requests are proxied through Cloudflare's infrastructure. Cloudflare provides a [CF-Connecting-IP](https://support.cloudflare.com/hc/en-us/articles/200170986-How-does-Cloudflare-handle-HTTP-Request-headers-) header which can be used to identify the originating IP address of a request. However, this header alone doesn't verify a request is legitimate. If an attacker has found the actual IP address of your server they could spoof this header and masquerade as legitimate traffic.

`cloudflare-rails` mitigates this attack by checking that the incoming connection is from one of Cloudflare's ip address ranges. If so, the visitor's address is taken from `CF-Connecting-IP` and provided to `rack` and `rails` (via `request.ip` and `request.remote_ip`). If the incoming connection does not originate from a Cloudflare server then `CF-Connecting-IP` is ignored and the usual `rack` / `rails` behavior applies.

## How it works

This code fetches and caches CloudFlare's current [IPv4](https://www.cloudflare.com/ips-v4) and [IPv6](https://www.cloudflare.com/ips-v6) lists. It then patches `Rack::Request::Helpers#ip` and `ActionDispatch::RemoteIp::GetIp#calculate_ip` to trust exactly one Cloudflare hop:

1. Walk back from `REMOTE_ADDR` through `X-Forwarded-For`, skipping your own trusted proxies (private ranges, `config.action_dispatch.trusted_proxies`).
2. If the next address is Cloudflare's, the visitor is `CF-Connecting-IP`, or failing that the `X-Forwarded-For` entry just before it.
3. Nothing further left is skipped, even if it is also a Cloudflare address.

If the nearest untrusted address is not Cloudflare's, the stock `rack` / `rails` result is returned unchanged. As in `rack` and `rails`, ports and IPv6 brackets on `X-Forwarded-For` entries are ignored and entries that aren't addresses are skipped. Rails' [IP spoofing check](https://guides.rubyonrails.org/configuring.html#config-action-dispatch-ip-spoofing-check) still applies to `request.remote_ip`, with one adjustment described [below](#rails-ip-spoofing-check).

`request.cloudflare_client_ip` returns the address from step 2, or `nil` when the request didn't come through Cloudflare.

"Your own trusted proxies" are separate lists in `rack` and `rails`: `request.ip` uses `Rack::Request.ip_filter`, and `request.remote_ip` uses `config.action_dispatch.trusted_proxies`. A proxy outside the private ranges has to be added to both for the two methods to agree.

Only one hop is trusted because Cloudflare's ranges are shared: a Cloudflare Worker in anyone's account connects from them too, and everything it puts in `X-Forwarded-For` is its own choice.

### Rails' IP spoofing check

This gem doesn't read or change `config.action_dispatch.ip_spoofing_check`. Rails still runs the check when it's on (the default) and skips it when it's `false`.

When the check is on, this gem does change one input to it: for a request that came through Cloudflare, that request's edge also counts as a trusted proxy. Otherwise, behind a load balancer that adds the edge to `X-Forwarded-For`, Rails would take the edge for the client and raise `IpSpoofAttackError` when a `Forwarded` header names the real visitor. Your `config.action_dispatch.trusted_proxies` setting isn't modified.

On Rails 8.1.4.1 and later a `Forwarded` header that names anyone else still raises, even though this gem never uses that header to find the visitor. If that affects real visitors, either have your proxy remove `Forwarded`, or tell Rack to ignore it in an initializer (this also applies to the request's host, scheme and port):

```ruby
Rack::Request.forwarded_priority = [:x_forwarded]
```

### Why not use `config.action_dispatch.trusted_proxies` or `Rack::Request.ip_filter`?

By default Rails includes the [ActionDispatch::RemoteIp](https://api.rubyonrails.org/classes/ActionDispatch/RemoteIp.html) middleware. This middleware uses a default list of [trusted proxies](https://github.com/rails/rails/blob/6b93fff8af32ef5e91f4ec3cfffb081d0553faf0/actionpack/lib/action_dispatch/middleware/remote_ip.rb#L36C5-L42). Any values from `config.action_dispatch.trusted_proxies` are appended to this list. If you were to set `config.action_dispatch.trusted_proxies` to the current list of Cloudflare IP addresses `request.remote_ip` would work correctly.

Unfortunately this does not fix `request.ip`. This method comes from the [Rack::Request](https://github.com/rack/rack/blob/main/lib/rack/request.rb) middleware. It has a separate implementation of [trusted proxies](https://github.com/rack/rack/blob/main/lib/rack/request.rb#L48-L56) and [ip filtering](https://github.com/rack/rack/blob/main/lib/rack/request.rb#L58C1-L59C1). The only way to use a different implementation is to set `Rack::Request.ip_filter` which expects a callable value. Providing a new one will override the old one so you'd lose the default values (all of which should be there). Those values aren't exported anywhere so your callable would now have to maintain _that_ list on top of the Cloudflare IPs.

Both settings also trust addresses one at a time, so they would skip every Cloudflare address in the chain rather than just the edge.

These issues are why this gem patches both `Rack::Request::Helpers` and `ActionDispatch::RemoteIp::GetIp` rather than using the built-in configuration methods.

## Securing your origin

Cloudflare's addresses [are shared across customers](https://developers.cloudflare.com/fundamentals/security/protect-your-origin-server/), so a connection from one doesn't prove it came through _your_ zone. A Worker that connects straight to your origin can set `CF-Connecting-IP` (and the `X-Forwarded-For` entry used when it is missing) to anything, and no library can detect that. If you rely on `request.ip` / `request.remote_ip` for rate limiting or access control, also authenticate the origin connection with [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/), zone-level [Authenticated Origin Pulls](https://developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/) using your own certificate, or a secret header added by a Transform Rule.

## Prerequisites

You must have a [`cache_store`](https://guides.rubyonrails.org/caching_with_rails.html#configuration) configured in your `rails` application.

## Usage

You can configure the HTTP `timeout` and `expires_in` cache parameters inside of your `rails` config:

```ruby
config.cloudflare.expires_in = 12.hours # default value
config.cloudflare.timeout = 5.seconds # default value
```

## Cloudflare headers

These return a header Cloudflare adds, or `nil` when the request didn't come through Cloudflare (`request.cloudflare?` is false):

| Method | Header | Availability |
| --- | --- | --- |
| `request.cloudflare_header(name)` | any, e.g. `'CF-Worker'` | |
| `request.cloudflare_ray` | `CF-Ray` | all plans |
| `request.cloudflare_country` | `CF-IPCountry` | [IP geolocation](https://developers.cloudflare.com/network/ip-geolocation/) enabled |
| `request.cloudflare_ja4` | `CF-JA4` | Enterprise Bot Management with the [Add bot protection headers](https://developers.cloudflare.com/rules/transform/managed-transforms/reference/) Managed Transform |
| `request.cloudflare_ja3_hash` | `CF-JA3-Hash` | same as `CF-JA4` |
| `request.cloudflare_bot_score` | `CF-Bot-Score`, as an `Integer` | same as `CF-JA4` |
| `request.cloudflare_verified_bot?` | `CF-Verified-Bot`, `true` only when it is `"true"` | same as `CF-JA4` |

They are only as trustworthy as `request.cloudflare?`, which checks where the connection came from, not who set the header:

- Only read headers your zone actually adds. If a feature isn't enabled, it isn't documented whether Cloudflare removes a copy the client sent, so a visitor may be able to supply `CF-JA4` or `CF-Bot-Score` themselves.
- A Cloudflare Worker in someone else's account can connect to your origin from Cloudflare's addresses and set any of these headers. See [Securing your origin](#securing-your-origin).

## Blocking non-Cloudflare traffic

You can use the `#cloudflare?` method from this gem to block all non-Cloudflare traffic to your application. Here's an example of doing this with [`Rack::Attack`](https://github.com/rack/rack-attack):

```ruby
  Rack::Attack.blocklist('CloudFlare WAF bypass') do |req|
    !req.cloudflare?
  end
```

Note that the request may optionally pass through additional trusted proxies, so it will return `true` for any of these scenarios:

- `REMOTE_ADDR: CloudFlare`
- `REMOTE_ADDR: trusted_proxy`, `HTTP_X_FORWARDED_FOR: CloudFlare`
- `REMOTE_ADDR: trusted_proxy`, `HTTP_X_FORWARDED_FOR: CloudFlare,trusted_proxy2`
- `REMOTE_ADDR: trusted_proxy`, `HTTP_X_FORWARDED_FOR: untrusted,CloudFlare`

but it will return `false` if CloudFlare comes to the left of an untrusted IP in `X-Forwarded-For`.

This does not block other Cloudflare customers' Workers, which also connect from Cloudflare addresses. See [Securing your origin](#securing-your-origin).

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests. You can also run `bin/console` for an interactive prompt that will allow you to experiment.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for the version, push git commits and tags, and push the `.gem` file to [rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/modosc/cloudflare-rails.
