# frozen_string_literal: true

# Copyright 2025-2026 Fulfillment WMS
# Licensed under the Apache License, Version 2.0: http://www.apache.org/licenses/LICENSE-2.0
#
# A small client for the INSPIRE public REST API, using only Ruby's standard library (net/http and json).
#
# 1. The API key. An INSPIRE administrator makes it in Admin > Security > Users > (a user) > API keys. It is one value,
#    "INSPIRE-...": base64url of four lines - the API's address, the token address, the client id and the secret.
#    Keep it like a password (an environment variable, never in code).
# 2. An access token. POST <token address> with grant_type=client_credentials, the client id and the secret answers an
#    access token good for expires_in seconds (15 minutes). This client asks for a new one a minute before it runs out,
#    and once more if a call says the token is no longer good (401).
# 3. Calls. "Authorization: Bearer <token>" on every call. The program acts as the key's user: it sees only that user's
#    accounts and warehouses and needs the same permissions the user's screens need.
#
# Every refusal is JSON {"code": "...", "message": "..."}; this client raises it as InspireApiError. A call over the
# license's rate limit answers 429 with a Retry-After header: this client waits that long and tries again (up to 3 times).

require "json"
require "net/http"
require "uri"

# What a refused call said: its HTTP status, INSPIRE's code (NoPermission, NotFound, RateLimited...) and message.
class InspireApiError < StandardError
  attr_reader :status, :code

  def initialize(status, code, message)
    super("#{status} #{code}: #{message}")
    @status = status
    @code = code
  end
end

class InspireClient
  MAX_RATE_RETRIES = 3

  attr_reader :api_base, :rate_limit_remaining

  # A client from the API key (the INSPIRE-... value shown once when the key was made).
  def self.from_api_key(api_key)
    raise ArgumentError, "An INSPIRE API key starts with INSPIRE-" unless api_key&.strip&.start_with?("INSPIRE-")

    raw = api_key.strip.delete_prefix("INSPIRE-")
    # base64url without padding: back to plain base64, then String#unpack1("m") (core Ruby, no gem)
    plain = raw.tr("-_", "+/") + ("=" * ((4 - raw.length % 4) % 4))
    lines = plain.unpack1("m").force_encoding("UTF-8").split("\n")
    raise ArgumentError, "The API key isn't complete: copy it again from INSPIRE." unless lines.length == 4

    new(*lines)
  rescue ArgumentError => e
    raise e if e.message.start_with?("An INSPIRE") || e.message.start_with?("The API key")

    raise ArgumentError, "The API key isn't complete: copy it again from INSPIRE."
  end

  def initialize(api_base, token_url, client_id, secret)
    @api_base = api_base.sub(%r{/+\z}, "")
    @token_url = token_url
    @client_id = client_id
    @secret = secret
    @token = nil
    @renew_at = Time.at(0)
    @rate_limit_remaining = nil
  end

  # GET a path under the API (e.g. "v1/api/pub/lists/facilities/query") with optional query parameters.
  def get(path, query = nil)
    path += "?" + URI.encode_www_form(query.compact) if query && !query.empty?
    send_request(Net::HTTP::Get, path, nil)
  end

  # POST a JSON body (a Hash) to a path under the API.
  def post(path, body)
    send_request(Net::HTTP::Post, path, JSON.generate(body))
  end

  private

  def send_request(kind, path, json)
    renewed = false
    attempt = 0
    loop do
      uri = URI("#{@api_base}/#{path.sub(%r{\A/+}, '')}")
      req = kind.new(uri)
      req["Authorization"] = "Bearer #{token}"
      req["Accept"] = "application/json"
      if json
        req["Content-Type"] = "application/json"
        req.body = json
      end
      r = http(uri).request(req)
      @rate_limit_remaining = r["RateLimit-Remaining"] || @rate_limit_remaining
      status = r.code.to_i
      if status == 401 && !renewed
        # the token ended early (the key's session was ended, or it expired in between): one new token, then again
        renewed = true
        @renew_at = Time.at(0)
        next
      end
      if status == 429 && attempt < MAX_RATE_RETRIES
        wait = (r["Retry-After"] || "5").to_i
        warn "  (rate limit reached: waiting #{wait} s as INSPIRE asks)"
        sleep [1, wait].max
        attempt += 1
        next
      end
      raise refusal(status, r.body) unless status.between?(200, 299)

      return r.body.to_s.strip.empty? ? nil : JSON.parse(r.body)
    end
  end

  # A token good for at least another minute: asked for at the first call and a minute before each one runs out.
  def token
    return @token if @token && Time.now < @renew_at

    uri = URI(@token_url)
    req = Net::HTTP::Post.new(uri)
    req["Accept"] = "application/json"
    req.set_form_data("grant_type" => "client_credentials", "client_id" => @client_id, "client_secret" => @secret)
    r = http(uri).request(req)
    unless r.code.to_i == 200
      # OAuth answers {"error": "...", "error_description": "..."}
      e = safe_json(r.body)
      raise InspireApiError.new(r.code.to_i, e["error"] || "token_refused",
                                e["error_description"] || "The API key was refused. Check it is still turned on in INSPIRE.")
    end
    t = JSON.parse(r.body)
    @token = t.fetch("access_token")
    @renew_at = Time.now + [30, (t["expires_in"] || 900).to_i - 60].max
    @token
  end

  def http(uri)
    h = Net::HTTP.new(uri.host, uri.port)
    h.use_ssl = uri.scheme == "https"
    h.open_timeout = 15
    h.read_timeout = 60
    h
  end

  def refusal(status, body)
    e = safe_json(body)
    InspireApiError.new(status, e["code"] || e["error"] || "Http#{status}", e["message"] || e["error_description"] || body.to_s)
  end

  def safe_json(body)
    v = body.to_s.strip.empty? ? {} : JSON.parse(body)
    v.is_a?(Hash) ? v : {}
  rescue JSON::ParserError
    {}
  end
end
