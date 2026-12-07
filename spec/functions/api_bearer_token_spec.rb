# frozen_string_literal: true

require 'spec_helper'
require 'puppet/puppet_x/falconapi'

describe 'falcon::api_bearer_token' do
  let(:client_id) { sensitive('CLIENT-ID') }
  let(:client_secret) { sensitive('CLIENT-SECRET') }
  let(:api) { instance_double(FalconApi, bearer_token: sensitive('BEARER')) }

  it 'returns the bearer token as Sensitive' do
    expect(FalconApi).to receive(:new)
      .with(falcon_cloud: 'api.crowdstrike.com', client_id: client_id, client_secret: client_secret, proxy_host: nil, proxy_port: nil)
      .and_return(api)

    is_expected.to run.with_params(client_id, client_secret, 'api.crowdstrike.com', nil, nil).and_return(sensitive('BEARER'))
  end

  it 'passes the proxy settings' do
    expect(FalconApi).to receive(:new)
      .with(falcon_cloud: 'api.us-2.crowdstrike.com', client_id: client_id, client_secret: client_secret, proxy_host: 'proxy.example.com', proxy_port: 8080)
      .and_return(api)

    is_expected.to run.with_params(client_id, client_secret, 'api.us-2.crowdstrike.com', 'proxy.example.com', 8080).and_return(sensitive('BEARER'))
  end

  it 'accepts omitted proxy settings' do
    allow(FalconApi).to receive(:new).and_return(api)

    is_expected.to run.with_params(client_id, client_secret, 'api.crowdstrike.com').and_return(sensitive('BEARER'))
  end

  it { is_expected.to run.with_params('CLIENT-ID', client_secret, 'api.crowdstrike.com', nil, nil).and_raise_error(ArgumentError) }
  it { is_expected.to run.with_params(client_id, client_secret, 'api.crowdstrike.com', nil, '8080').and_raise_error(ArgumentError) }
end
