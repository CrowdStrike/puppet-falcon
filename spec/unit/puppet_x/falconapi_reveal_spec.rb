# frozen_string_literal: true

require 'spec_helper'
require 'puppet/puppet_x/falconapi'

describe FalconApi do # rubocop:disable RSpec/FilePath
  let(:bearer) { 'BEARER-SHOULD-NOT-LEAK' }
  let(:token) { 'TOKEN-SHOULD-NOT-LEAK' }
  let(:http) { instance_double(Net::HTTP) }
  let(:api) { described_class.new(falcon_cloud: 'api.crowdstrike.com', bearer_token: bearer) }
  let(:requests) { [] }

  def response(klass, code, message, body)
    klass.new('1.1', code, message).tap do |resp|
      allow(resp).to receive(:read_body).and_return(body)
      allow(resp).to receive(:body).and_return(body)
    end
  end

  def respond_with(resp)
    allow(http).to receive(:request) do |req|
      requests << req
      resp
    end
  end

  def reveal_error
    api.reveal_uninstall_token('73f084be408d47ea934e5477303d3c9c', 'puppet-falcon agent: Package[falcon]')
    nil
  rescue Puppet::Error => e
    e
  end

  before(:each) do
    allow(Net::HTTP).to receive(:new).with('api.crowdstrike.com', 443, nil, nil).and_return(http)
    allow(http).to receive(:use_ssl=)
  end

  describe '#reveal_uninstall_token' do
    let(:success_body) { { resources: [{ device_id: '73f084be408d47ea934e5477303d3c9c', uninstall_token: token, seed_id: 101 }] }.to_json }

    context 'when the API returns a token' do
      before(:each) do
        respond_with(response(Net::HTTPOK, '200', 'OK', success_body))
      end

      it 'returns the token as Sensitive' do
        result = api.reveal_uninstall_token('73f084be408d47ea934e5477303d3c9c', 'audit')

        expect(result).to be_a(Puppet::Pops::Types::PSensitiveType::Sensitive)
        expect(result.unwrap).to eq(token)
      end

      it 'posts to the reveal endpoint' do
        api.reveal_uninstall_token('MAINTENANCE', 'puppet-falcon agent: Package[falcon]')

        expect(requests.length).to eq(1)
        req = requests.first
        expect(req).to be_a(Net::HTTP::Post)
        expect(req.method).to eq('POST')
        expect(req.path).to eq('/policy/combined/reveal-uninstall-token/v1')
        expect(req['Content-Type']).to eq('application/json')
        expect(req['Authorization']).to eq("Bearer #{bearer}")
        expect(JSON.parse(req.body)).to eq('device_id' => 'MAINTENANCE', 'audit_message' => 'puppet-falcon agent: Package[falcon]')
      end

      it 'unwraps a Sensitive bearer token' do
        sensitive_api = described_class.new(falcon_cloud: 'api.crowdstrike.com', bearer_token: Puppet::Pops::Types::PSensitiveType::Sensitive.new(bearer))
        sensitive_api.reveal_uninstall_token('MAINTENANCE', 'audit')

        expect(requests.first['Authorization']).to eq("Bearer #{bearer}")
      end
    end

    it 'raises the 401 message' do
      respond_with(response(Net::HTTPUnauthorized, '401', 'Unauthorized', '{"errors":[{"code":401,"message":"access denied, invalid bearer token"}]}'))

      expect(reveal_error.message).to eq(
        'Falcon API rejected the bearer token (HTTP 401) while revealing the maintenance token. ' \
        'It may have expired because a cached catalog or a long run outlived it; run Puppet again to compile a fresh catalog.',
      )
    end

    it 'raises the 403 message' do
      respond_with(response(Net::HTTPForbidden, '403', 'Forbidden', '{"errors":[{"code":403,"message":"access denied, authorization failed"}]}'))

      expect(reveal_error.message).to eq("Falcon API client is missing the 'Sensor update policies: Write' scope required to reveal maintenance tokens (HTTP 403).")
    end

    it 'raises a sanitized error for other statuses' do
      respond_with(response(Net::HTTPInternalServerError, '500', 'Internal Server Error', '{"errors":[{"code":500,"message":"boom"}]}'))

      expect(reveal_error.message).to match(%r{Falcon API error when calling /policy/combined/reveal-uninstall-token/v1 - 500 Internal Server Error .*boom})
    end

    it 'raises when the response has no token' do
      respond_with(response(Net::HTTPOK, '200', 'OK', '{"resources":[{"device_id":"MAINTENANCE"}]}'))

      expect(reveal_error.message).to match(%r{Falcon API returned no maintenance token})
    end

    it 'raises when the response has no resources' do
      respond_with(response(Net::HTTPOK, '200', 'OK', '{"resources":[]}'))

      expect(reveal_error.message).to match(%r{Falcon API returned no maintenance token})
    end

    it 'raises when the response is not JSON' do
      respond_with(response(Net::HTTPOK, '200', 'OK', "not json #{token}"))

      expect(reveal_error.message).to match(%r{Falcon API returned no maintenance token})
    end

    describe 'errors never contain the bearer token or the token value' do
      {
        '401' => [Net::HTTPUnauthorized, 'Unauthorized'],
        '403' => [Net::HTTPForbidden, 'Forbidden'],
        '404' => [Net::HTTPNotFound, 'Not Found'],
        '500' => [Net::HTTPInternalServerError, 'Internal Server Error'],
      }.each do |code, (klass, message)|
        it "for HTTP #{code} with both values in the body" do
          body = { errors: [{ message: "bad #{bearer}" }], resources: [{ uninstall_token: token }] }.to_json
          respond_with(response(klass, code, message, body))

          error = reveal_error
          expect(error).to be_a(Puppet::Error)
          expect(error.message).not_to include(bearer)
          expect(error.message).not_to include(token)
        end
      end

      it 'for a non-JSON error body containing the bearer token' do
        respond_with(response(Net::HTTPBadGateway, '502', 'Bad Gateway', "<html>#{bearer}</html>"))

        error = reveal_error
        expect(error.message).to include('<REDACTED>')
        expect(error.message).not_to include(bearer)
      end

      it 'for a successful response without a token' do
        respond_with(response(Net::HTTPOK, '200', 'OK', { resources: [{ uninstall_token: '' }], errors: [{ message: bearer }] }.to_json))

        error = reveal_error
        expect(error.message).not_to include(bearer)
        expect(error.message).not_to include(token)
      end
    end
  end
end
