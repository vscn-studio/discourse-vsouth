# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module VSouthVintageStory
  class Client
    LOGIN_URL = URI("https://auth3.vintagestory.at/v2/gamelogin")
    VERSION_URL = URI("https://api.vintagestory.at/latestunstable.txt")
    MAX_RESPONSE_SIZE = 32_768

    class Unavailable < StandardError
    end

    def login(email:, password:, totpcode: "", prelogintoken: "")
      request = Net::HTTP::Post.new(LOGIN_URL)
      request.set_form_data(
        email: email,
        password: password,
        totpcode: totpcode,
        prelogintoken: prelogintoken,
        gameloginversion: game_version,
      )
      payload = JSON.parse(fetch(LOGIN_URL, request))
      raise Unavailable unless payload.is_a?(Hash)

      payload
    rescue JSON::ParserError
      raise Unavailable
    end

    private

    def game_version
      Discourse
        .cache
        .fetch("vsouth_vintage_story/game_version", expires_in: 1.hour) do
          version = fetch(VERSION_URL, Net::HTTP::Get.new(VERSION_URL)).strip
          raise Unavailable unless version.match?(/\A\d+\.\d+\.\d+(?:[-.][a-zA-Z0-9]+)*\z/)

          version
        end
    rescue Unavailable
      SiteSetting.vsouth_vintage_story_game_version
    end

    def fetch(uri, request)
      Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: true,
        open_timeout: 5,
        read_timeout: 10,
        write_timeout: 5,
        max_retries: 0,
      ) do |http|
        http.request(request) do |response|
          raise Unavailable unless response.is_a?(Net::HTTPSuccess)

          body = +""
          response.read_body do |chunk|
            body << chunk
            raise Unavailable if body.bytesize > MAX_RESPONSE_SIZE
          end
          return body
        end
      end
    rescue Timeout::Error,
           SocketError,
           IOError,
           SystemCallError,
           OpenSSL::SSL::SSLError,
           Net::HTTPBadResponse
      raise Unavailable
    end
  end
end
