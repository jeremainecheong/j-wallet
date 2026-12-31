# frozen_string_literal: true

require "net/http"

module Jwallet
  module Core
    # How busy this cell's database is, from 0 to 1: the processors it uses of
    # those it may use, on the busiest of its servers. CockroachDB says so on
    # its metrics page, and works it out anew every ten seconds.
    class DatabaseLoad
      METRIC = /^sys_cpu_combined_percent_normalized\{[^}]*\}\s+(\S+)/

      # urls: one metrics page for each server, separated by commas.
      def initialize(urls = ENV.fetch("CELL_METRICS_URL", "http://localhost:8080/_status/vars"))
        @urls = urls.split(",").map { URI(it) }
      end

      # nil when no server answers: then nobody knows, and nothing is decided.
      def call = @urls.filter_map { read(it) }.max

      private

      def read(uri)
        page = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 1, read_timeout: 2) { it.get(uri.path) }
        page.body[METRIC, 1]&.to_f if page.is_a?(Net::HTTPSuccess)
      rescue SystemCallError, Timeout::Error, IOError, OpenSSL::SSL::SSLError
        nil
      end
    end
  end
end
