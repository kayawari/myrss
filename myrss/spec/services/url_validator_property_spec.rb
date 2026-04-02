require "rails_helper"
require "rantly/rspec_extensions"

# Feature: rss-reader, Property 5: プライベートIPアドレスへのリクエスト拒否（SSRF防止）
# プライベートIPアドレスに解決されるURLに対して UrlValidator がエラーを返すことを検証
# Validates: Requirements 2.6
RSpec.describe UrlValidator, "Property 5: reject private IP addresses (SSRF prevention)" do
  # Generate a random private IPv4/IPv6 address from the blocked ranges
  def random_private_ip
    case rand(7)
    when 0 # 127.0.0.0/8 (loopback)
      "127.#{rand(256)}.#{rand(256)}.#{rand(256)}"
    when 1 # 10.0.0.0/8
      "10.#{rand(256)}.#{rand(256)}.#{rand(256)}"
    when 2 # 172.16.0.0/12
      "172.#{rand(16) + 16}.#{rand(256)}.#{rand(256)}"
    when 3 # 192.168.0.0/16
      "192.168.#{rand(256)}.#{rand(256)}"
    when 4 # 169.254.0.0/16 (link-local)
      "169.254.#{rand(256)}.#{rand(256)}"
    when 5 # ::1 (IPv6 loopback)
      "::1"
    when 6 # fc00::/7 (IPv6 unique local)
      prefix = rand(2).zero? ? "fc" : "fd"
      "#{prefix}#{format('%02x', rand(256))}:#{format('%x', rand(65536))}::1"
    end
  end

  it "raises PrivateAddressError for URLs resolving to private IP addresses" do
    property_of {
      # Use Rantly to generate random hostnames
      host = string(:alpha).strip
      host = "example" if host.empty?
      host = host[0..10] + ".com"
      guard host.match?(/\A[a-zA-Z][a-zA-Z.]*\z/)
      host
    }.check(10) { |host|
      url = "https://#{host}/feed"
      private_ip = random_private_ip

      allow(Resolv).to receive(:getaddresses).with(host).and_return([private_ip])

      expect {
        UrlValidator.validate!(url)
      }.to raise_error(UrlValidator::PrivateAddressError)
    }
  end
end
