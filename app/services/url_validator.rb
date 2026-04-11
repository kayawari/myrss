# frozen_string_literal: true

require "uri"
require "resolv"
require "ipaddr"

class UrlValidator
  class InvalidSchemeError < StandardError; end
  class PrivateAddressError < StandardError; end

  PRIVATE_RANGES = [
    IPAddr.new("127.0.0.0/8"),
    IPAddr.new("10.0.0.0/8"),
    IPAddr.new("172.16.0.0/12"),
    IPAddr.new("192.168.0.0/16"),
    IPAddr.new("169.254.0.0/16"),
    IPAddr.new("::1/128"),
    IPAddr.new("fc00::/7")
  ].freeze

  # @param url [String] URL to validate
  # @return [String] safe resolved IP address (for DNS Rebinding prevention)
  # @raise [UrlValidator::InvalidSchemeError] non http/https scheme
  # @raise [UrlValidator::PrivateAddressError] resolves to private IP address
  def self.validate!(url)
    uri = parse_url(url)
    validate_scheme!(uri)
    hostname = uri.hostname || uri.host
    resolve_and_validate_ip!(hostname)
  end

  class << self
    private

    def parse_url(url)
      uri = URI.parse(url)
      raise URI::InvalidURIError, "missing host" if uri.host.nil? || uri.host.empty?
      uri
    rescue URI::InvalidURIError => e
      raise InvalidSchemeError, "Invalid URL: #{e.message}"
    end

    def validate_scheme!(uri)
      return if %w[http https].include?(uri.scheme&.downcase)

      raise InvalidSchemeError, "Scheme must be http or https, got: #{uri.scheme.inspect}"
    end

    def resolve_and_validate_ip!(hostname)
      # If hostname is already an IP literal, validate it directly
      if ip_literal?(hostname)
        ip = IPAddr.new(hostname)
        if private_ip?(ip)
          raise PrivateAddressError, "URL resolves to private IP address: #{hostname}"
        end
        return hostname
      end

      addresses = Resolv.getaddresses(hostname)
      raise PrivateAddressError, "Could not resolve hostname: #{hostname}" if addresses.empty?

      addresses.each do |addr|
        ip = IPAddr.new(addr)
        if private_ip?(ip)
          raise PrivateAddressError, "URL resolves to private IP address: #{addr}"
        end
      end

      addresses.first
    end

    def ip_literal?(hostname)
      IPAddr.new(hostname)
      true
    rescue IPAddr::InvalidAddressError
      false
    end

    def private_ip?(ip)
      PRIVATE_RANGES.any? { |range| range.include?(ip) }
    end
  end
end
