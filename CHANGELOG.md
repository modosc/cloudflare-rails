# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

- Fix `IpSpoofAttackError` from `request.remote_ip` when a load balancer appends the Cloudflare edge to `X-Forwarded-For` and the request has a `Forwarded` header naming the visitor: Rails' spoofing check now skips that edge, as it did before 8.0.0

## [8.1.0]

- Fix `NoMethodError: undefined method 'any?'` on every request when `web-console` is installed: `CloudflareRails::GetIp` now falls back to `include?` when a `GetIp` subclass sets `@proxies` to an object that isn't enumerable (https://github.com/modosc/cloudflare-rails/issues/266)
- Add `Rack::Request#cloudflare_header` and helpers for `CF-Ray`, `CF-IPCountry`, `CF-JA4`, `CF-JA3-Hash`, `CF-Bot-Score` and `CF-Verified-Bot`, which return `nil` unless the request came through Cloudflare (https://github.com/modosc/cloudflare-rails/issues/244)
- Support Rails' `ractorize!`: the Cloudflare ip list is resolved on the main Ractor in a `before_ractorize` hook and always memoized as a shareable value, so requests served from other Ractors can read it (https://github.com/modosc/cloudflare-rails/pull/254)

## [8.0.0]

- **Breaking, security:** trust exactly one Cloudflare hop and take the visitor from `CF-Connecting-IP`, so a Cloudflare Worker or a client-supplied `Forwarded` header can no longer choose `request.ip` / `request.remote_ip` (https://github.com/modosc/cloudflare-rails/issues/257)
- Cloudflare ranges are no longer added to `trusted_proxy?` or `ActionDispatch::RemoteIp#proxies`; `CloudflareRails::RemoteIpProxies` is replaced by `CloudflareRails::GetIp`
- Add `Rack::Request#cloudflare_client_ip` and `CloudflareRails::ClientIp`
- Requests that don't arrive through Cloudflare get the unmodified `rack` / `rails` result, and Rails' IP spoofing check still applies to `request.remote_ip`

## [7.0.0]

- Add support for `rails` version `8.1` (https://github.com/modosc/cloudflare-rails/pull/227)
- Drop support for `rails` version `7.1` (https://github.com/modosc/cloudflare-rails/pull/224)
- Drop support for `ruby` version `3.1` (https://github.com/modosc/cloudflare-rails/pull/191)

## [6.2.0]

- Trust X-Forwarded-For from the right to the left (https://github.com/modosc/cloudflare-rails/pull/162)

## [6.1.0]

- Add cloudflare? method to determine if request passed through CF (https://github.com/modosc/cloudflare-rails/pull/149)

## [6.0.0] - 2024-06-12

- Drop support for `rails` version `6.1` and `7.0`, new minimum version is `7.1.0` (https://github.com/modosc/cloudflare-rails/pull/142)
- Bump minimum ruby version to `3.1.0` in preparation for `rails` version `7.2` (https://github.com/modosc/cloudflare-rails/pull/142)
- Relax `rails` dependencies to allow for `7.2` and `8.0` (https://github.com/modosc/cloudflare-rails/pull/142)
- Fix `Appraisals` branch for `rails` version `7.2` (https://github.com/modosc/cloudflare-rails/pull/142)
- add `rails` version `8.0` to `Appraisals` (https://github.com/modosc/cloudflare-rails/pull/142)

## [5.0.1] - 2023-12-16

- Fix `zeitwerk` loading issue (https://github.com/modosc/cloudflare-rails/pull/105)

## [5.0.0] - 2023-12-15

### Breaking Changes

- Change namespace from `Cloudflare::Rails` to `CloudflareRails`. This avoids issues with the [cloudflare](https://github.com/socketry/cloudflare) gem as well as the global `Rails` namespace.
- A static set of Cloudflare IP addresses will now be used as a fallback value in the case of Cloudflare API failures. These will not be stored in `Rails.cache` so each subsequent result will retry the Cloudflare calls. Once one suceeds the response will be cached and used.

### Added

- Use `zeitwerk` to manage file loading.

## [4.1.0] - 2023-10-06

- Add support for `rails` version `7.1.0`

## [4.0.0] - 2023-08-06

- Fix `appraisal` for ruby `3.x`
- properly scope railtie initializer (https://github.com/modosc/cloudflare-rails/pull/79)
- Drop support for unsupported `rails` version `6.0.x`

## [3.0.0] - 2023-01-30

- Drop support for unsupported `rails` version `5.2.x`
- Fetch and cache IPs lazily instead of upon initialization (https://github.com/modosc/cloudflare-rails/pull/52)

## [2.4.0] - 2022-02-22

- Add trailing slashes to reflect Cloudflare API URLs (https://github.com/modosc/cloudflare-rails/pull/53)

## [2.3.0] - 2021-10-22

- Better handling of malformed IP addresses (https://github.com/modosc/cloudflare-rails/pull/49)

## [2.2.0] - 2021-06-11

- Fix typo in `actionpack` dependency

## [2.1.0] - 2021-06-11

### Breaking Changes

- Drop support for unsupported `rails` versions (`5.0.x` and `5.1.x`)

### Added

- use Net::HTTP instead of httparty ([pr](https://github.com/modosc/cloudflare-rails/pull/44))
- Add `rails 7.0.0.alpha` support

## [2.0.0] - 2021-02-17

### Breaking Changes

- Removed broad dependency on `rails`, replaced with explicit dependencies for `railties`, `activesupport`, and `actionpack` ( [issue](https://github.com/modosc/cloudflare-rails/issues/34) and [pr](https://github.com/modosc/cloudflare-rails/pull/35))

## [1.0.0] - 2020-09-29

### Added

- Fix various [loading order issues](https://github.com/modosc/cloudflare-rails/pull/25).
